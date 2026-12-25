import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:aves/bird_companion/core/media/media_asset_cache.dart';
import 'package:aves/bird_companion/core/media/media_asset_coordinator.dart';
import 'package:aves/bird_companion/core/media/media_asset_http_client.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:dio/dio.dart';

class MediaAssetLoadResult {
  const MediaAssetLoadResult({
    required this.file,
    required this.fromCache,
    this.etag,
  });

  final File file;
  final bool fromCache;
  final String? etag;
}

abstract interface class MediaAssetLoader {
  Future<MediaAssetLoadResult> load(
    MediaAssetDescriptor descriptor, {
    bool forceRefresh = false,
    CancelToken? cancelToken,
  });
}

class MediaAssetService implements MediaAssetLoader {
  MediaAssetService({
    required MediaAssetHttpClient httpClient,
    required MediaAssetCache cache,
    required MediaAssetCoordinator coordinator,
    Future<Uri?> Function(MediaAssetKey)? renewUri,
  }) : this._(httpClient, cache, coordinator, renewUri);

  MediaAssetService._(
    this._httpClient,
    this._cache,
    this._coordinator,
    this._renewUri,
  );

  final Future<Uri?> Function(MediaAssetKey)? _renewUri;
  final _waiting = Queue<Completer<void>>();
  int _renewing = 0;
  int _connectionGeneration = 0;
  static const _maxRenewals = 4;

  final MediaAssetHttpClient _httpClient;
  final MediaAssetCache _cache;
  final MediaAssetCoordinator _coordinator;
  final Map<String, Future<MediaAssetLoadResult>> _inFlight = {};
  final Map<MediaAssetKey, String> _latestIdentity = {};

  @override
  Future<MediaAssetLoadResult> load(
    MediaAssetDescriptor descriptor, {
    bool forceRefresh = false,
    CancelToken? cancelToken,
    bool renewAddress = false,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw _cancelledFailure(cancelToken!.cancelError);
    }
    final tracked = _coordinator.track(descriptor);
    final status = tracked.descriptor.status;
    if (status == MediaAssetStatus.failed || (!status.canRequest && !forceRefresh)) {
      throw MediaAssetStateException(status);
    }
    final uri = tracked.descriptor.uri;
    if (uri == null) {
      throw ArgumentError.value(
        descriptor,
        'descriptor',
        'Media URI is required before loading.',
      );
    }
    final identity = _cache.keyFor(tracked.descriptor);
    _latestIdentity[descriptor.key] = identity;
    final existing = _inFlight[identity];
    if (existing != null) {
      return _waitForSubscriber(existing, cancelToken);
    }
    final shared = _startTransfer(
      tracked.descriptor,
      identity: identity,
      forceRefresh: forceRefresh,
      renewAddress: renewAddress,
    );
    return _waitForSubscriber(shared, cancelToken);
  }

  Future<MediaAssetLoadResult> _startTransfer(
    MediaAssetDescriptor descriptor, {
    required String identity,
    required bool forceRefresh,
    required bool renewAddress,
  }) {
    late final Future<MediaAssetLoadResult> shared;
    shared =
        _loadShared(
          descriptor,
          identity: identity,
          forceRefresh: forceRefresh,
          renewAddress: renewAddress,
        ).whenComplete(() {
          if (identical(_inFlight[identity], shared)) {
            _inFlight.remove(identity);
          }
        });
    _inFlight[identity] = shared;
    return shared;
  }

  Future<MediaAssetLoadResult> _loadShared(
    MediaAssetDescriptor descriptor, {
    required String identity,
    required bool forceRefresh,
    required bool renewAddress,
  }) async {
    final generation = _connectionGeneration;
    final cached = await _cache.read(descriptor);
    if (cached != null && !cached.isStale && !forceRefresh && !renewAddress) {
      _recordLoadedIfCurrent(descriptor.key, identity, cached.etag);
      return MediaAssetLoadResult(
        file: cached.file,
        fromCache: true,
        etag: cached.etag,
      );
    }
    try {
      // The stable cache identity also owns this renewal. Never recurse into
      // load(): a signed URL for the same photo would join its own transfer.
      Future<MediaAssetHttpResponse> fetch(Uri uri) async {
        final response = await _httpClient.fetch(uri, ifNoneMatch: cached?.etag);
        if (response.notModified && cached == null) return _httpClient.fetch(uri);
        return response;
      }

      final uri = descriptor.uri!;
      final signed = uri.queryParameters.keys.any(const {'signature', 'sig', 'expires', 'exp'}.contains);
      final manual = renewAddress && signed && _renewUri != null;
      late final MediaAssetHttpResponse response;
      if (manual) {
        response = await fetch(await _renew(descriptor, identity, generation));
      } else {
        try {
          response = await fetch(uri);
        } on MediaAssetFailure catch (error) {
          if (_renewUri == null || error.errorCode?.toLowerCase() != 'signed_url_expired') rethrow;
          response = await fetch(await _renew(descriptor, identity, generation));
        }
      }
      if (generation != _connectionGeneration) throw _cancelledFailure(null);
      if (response.notModified) {
        final refreshed = await _cache.write(
          descriptor,
          await cached!.file.readAsBytes(),
          etag: response.etag ?? cached.etag,
          maxAge: response.maxAge,
        );
        _recordLoadedIfCurrent(
          descriptor.key,
          identity,
          response.etag ?? cached.etag,
        );
        return MediaAssetLoadResult(
          file: refreshed,
          fromCache: true,
          etag: response.etag ?? cached.etag,
        );
      }
      final file = await _cache.write(
        descriptor,
        response.bytes!,
        etag: response.etag,
        contentType: response.contentType,
        maxAge: response.maxAge,
      );
      _recordLoadedIfCurrent(descriptor.key, identity, response.etag);
      return MediaAssetLoadResult(
        file: file,
        fromCache: false,
        etag: response.etag,
      );
    } on MediaAssetFailure catch (failure) {
      if (failure.kind == MediaAssetFailureKind.cancelled || generation != _connectionGeneration) rethrow;
      if (cached != null && descriptor.key.kind == MediaAssetKind.thumbnail && failure.kind == MediaAssetFailureKind.transient) {
        return MediaAssetLoadResult(file: cached.file, fromCache: true, etag: cached.etag);
      }
      if (_latestIdentity[descriptor.key] == identity) {
        _coordinator.recordFailure(descriptor.key, failure);
      }
      rethrow;
    }
  }

  Future<Uri> _renew(MediaAssetDescriptor descriptor, String identity, int generation) async {
    if (_renewing >= _maxRenewals) {
      final slot = Completer<void>();
      _waiting.addLast(slot);
      await slot.future;
    } else {
      _renewing++;
    }
    void checkCurrent() {
      if (generation != _connectionGeneration || _latestIdentity[descriptor.key] != identity) throw _cancelledFailure(null);
    }

    try {
      checkCurrent();
      final uri = await _renewUri!(descriptor.key);
      checkCurrent();
      if (uri == null || !uri.hasAuthority || !const {'http', 'https'}.contains(uri.scheme)) {
        throw const MediaAssetFailure(kind: MediaAssetFailureKind.transient);
      }
      final fresh = descriptor.copyWith(uri: uri);
      // Never write a different file, variant or content version into the old cache entry.
      if (_cache.keyFor(fresh) != identity) throw const MediaAssetFailure(kind: MediaAssetFailureKind.other);
      _coordinator.track(fresh);
      return uri;
    } on MediaAssetFailure {
      rethrow;
    } catch (error) {
      checkCurrent();
      throw MediaAssetFailure(kind: MediaAssetFailureKind.other, cause: error);
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeFirst().complete();
      } else {
        _renewing--;
      }
    }
  }

  void _recordLoadedIfCurrent(
    MediaAssetKey key,
    String identity,
    String? etag,
  ) {
    if (_latestIdentity[key] == identity) {
      _coordinator.recordLoaded(key, etag: etag);
    }
  }

  Future<MediaAssetLoadResult> _waitForSubscriber(
    Future<MediaAssetLoadResult> shared,
    CancelToken? cancelToken,
  ) {
    if (cancelToken == null) return shared;
    if (cancelToken.isCancelled) {
      return Future.error(_cancelledFailure(cancelToken.cancelError));
    }
    return Future.any([
      shared,
      cancelToken.whenCancel.then<MediaAssetLoadResult>(
        (error) => throw _cancelledFailure(error),
      ),
    ]);
  }

  MediaAssetFailure _cancelledFailure(Object? cause) => MediaAssetFailure(
    kind: MediaAssetFailureKind.cancelled,
    message: 'Media request subscription was cancelled.',
    cause: cause,
  );

  Future<void> evict(MediaAssetDescriptor descriptor) => _cache.remove(descriptor);

  void dispose() {
    _connectionGeneration++;
    _httpClient.dispose();
  }

  void resetNetworkConnections() {
    _connectionGeneration++;
    _inFlight.clear();
    _latestIdentity.clear();
    _httpClient.resetNetworkConnections();
  }
}
