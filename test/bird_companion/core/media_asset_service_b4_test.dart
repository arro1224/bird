import 'dart:async';
import 'dart:typed_data';

import 'package:aves/bird_companion/core/media/media_asset_cache.dart';
import 'package:aves/bird_companion/core/media/media_asset_coordinator.dart';
import 'package:aves/bird_companion/core/media/media_asset_http_client.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/media_asset_service.dart';
import 'package:aves/bird_companion/core/media/progressive_media_image.dart';
import 'package:aves/bird_companion/core/network/event_client.dart';
import 'package:dio/dio.dart';
// flutter_cache_manager exposes package:file objects in its public contract.
// ignore: depend_on_referenced_packages
import 'package:file/file.dart' as file_api;
// ignore: depend_on_referenced_packages
import 'package:file/memory.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late EventClient eventClient;
  late _MemoryCacheManager manager;
  late _MemoryEtagStore etagStore;
  late MediaAssetCache cache;
  late MediaAssetCoordinator coordinator;
  late _PendingHttpClient httpClient;
  late MediaAssetService service;
  Future<Uri?> Function(MediaAssetKey)? renew;
  const expired = MediaAssetFailure(kind: MediaAssetFailureKind.unauthorized, statusCode: 401, errorCode: 'signed_url_expired');
  Uri renewed() => _descriptor(signature: 'fresh').uri!;

  setUp(() {
    eventClient = EventClient();
    manager = _MemoryCacheManager();
    etagStore = _MemoryEtagStore();
    cache = MediaAssetCache(manager: manager, etagStore: etagStore);
    coordinator = MediaAssetCoordinator(
      eventClient: eventClient,
      activeDeviceId: () => 'box-1',
      cacheInvalidator: cache,
    );
    httpClient = _PendingHttpClient();
    renew = null;
    service = MediaAssetService(
      renewUri: (key) => renew!(key),
      httpClient: httpClient,
      cache: cache,
      coordinator: coordinator,
    );
  });

  tearDown(() async {
    service.dispose();
    await coordinator.dispose();
    await eventClient.dispose();
  });

  test('expired media renews once and concurrent subscribers share the result', () async {
    var renewals = 0;
    renew = (key) async {
      expect(key.fileId, 'photo-1');
      renewals++;
      return renewed();
    };
    final descriptor = _descriptor(kind: MediaAssetKind.thumbnail);
    final first = service.load(descriptor);
    final second = service.load(descriptor);
    await _waitForCalls(httpClient, 1);
    httpClient.fail(0, expired);
    await _waitForCalls(httpClient, 2);
    expect(httpClient.calls.last.uri, renewed());
    httpClient.complete(1, _response(bytes: [10], etag: 'new'));
    expect((await first).etag, 'new');
    expect((await second).etag, 'new');
    expect((await service.load(descriptor)).fromCache, isTrue);
    expect(renewals, 1);
    expect(httpClient.calls.length, 2);
  });

  test('manual retry skips the old URL, and another expiry stops the retry', () async {
    var renewals = 0;
    renew = (_) async {
      renewals++;
      return renewed();
    };
    final result = service.load(_descriptor(), forceRefresh: true, renewAddress: true);
    await _waitForCalls(httpClient, 1);
    expect(httpClient.calls.single.uri, renewed());
    final checked = expectLater(result, throwsA(expired));
    httpClient.fail(0, expired);
    await checked;
    expect(renewals, 1);
    expect(httpClient.calls.length, 1);
  });

  for (final kind in MediaAssetKind.values) {
    testWidgets('retry starts with a fresh signed address for $kind', (tester) async {
      final descriptor = _descriptor(kind: kind);
      renew = (key) async {
        expect(key, descriptor.key);
        return renewed();
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProgressiveMediaImage(
              descriptor: descriptor,
              loader: service,
              coordinator: coordinator,
              placeholderBuilder: (_) => const SizedBox.shrink(),
              failureBuilder: (_, error, retry) => TextButton(onPressed: retry, child: const Text('重试')),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(httpClient.calls.single.uri, descriptor.uri);
      const failure = MediaAssetFailure(kind: MediaAssetFailureKind.transient);
      httpClient.fail(0, failure);
      await tester.pumpAndSettle();
      expect(find.text('重试'), findsOneWidget);
      if (kind == MediaAssetKind.thumbnail) {
        await tester.tap(find.text('重试'));
      } else {
        // DetailSession also requests a reload when a missing preview becomes available.
        coordinator.refreshDetail(descriptor.key);
      }
      await tester.pumpAndSettle();
      expect(httpClient.calls.map((call) => call.uri), [descriptor.uri, renewed()]);
      httpClient.fail(1, expired);
      await tester.pumpAndSettle();
      expect(httpClient.calls, hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('automatic renewal also stops after one replacement address', () async {
    renew = (_) async => renewed();
    final result = service.load(_descriptor());
    final checked = expectLater(result, throwsA(expired));
    await _waitForCalls(httpClient, 1);
    httpClient.fail(0, expired);
    await _waitForCalls(httpClient, 2);
    httpClient.fail(1, expired);
    await checked;
    expect(httpClient.calls.length, 2);
  });

  test('ordinary authorization failures do not trigger a URL renewal', () async {
    var calls = 0;
    renew = (_) async {
      calls++;
      return renewed();
    };
    const denied = MediaAssetFailure(kind: MediaAssetFailureKind.unauthorized, statusCode: 403, errorCode: 'authorization_expired');
    final checked = expectLater(service.load(_descriptor()), throwsA(denied));
    await _waitForCalls(httpClient, 1);
    httpClient.fail(0, denied);
    await checked;
    expect(calls, 0);
  });

  test('renewals stay bounded and a session reset discards obsolete results', () async {
    final waiting = Completer<Uri?>();
    var calls = 0;
    renew = (_) {
      calls++;
      return waiting.future;
    };
    final pending = [
      for (var i = 0; i < 9; i++)
        expectLater(
          service.load(_descriptor(fileId: 'photo-$i', path: 'image-$i.jpg'), renewAddress: true),
          throwsA(isA<MediaAssetFailure>().having((e) => e.kind, 'failure', MediaAssetFailureKind.cancelled)),
        ),
    ];
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(calls, 4);
    service.resetNetworkConnections();
    waiting.complete(renewed());
    await Future.wait(pending);
    expect(calls, 4);
    expect(httpClient.calls, isEmpty);
  });

  test('a new content version cannot be written to an older cache entry', () async {
    renew = (_) async => _descriptor(path: 'preview-v2.jpg').uri;
    await expectLater(service.load(_descriptor(), renewAddress: true), throwsA(isA<MediaAssetFailure>()));
    expect(httpClient.calls, isEmpty);
    expect(await cache.read(_descriptor()), isNull);
  });

  test('temporarily offline thumbnails fall back to the same cached file', () async {
    final descriptor = _descriptor(kind: MediaAssetKind.thumbnail);
    final file = await cache.write(descriptor, Uint8List.fromList([8]), maxAge: Duration.zero);
    final result = service.load(descriptor, forceRefresh: true);
    await _waitForCalls(httpClient, 1);
    httpClient.fail(0, const MediaAssetFailure(kind: MediaAssetFailureKind.transient));
    expect((await result).file.path, file.path);
    expect((await result).fromCache, true);
  });

  test(
    'same stable resource shares one transfer and subscriber cancellation is isolated',
    () async {
      final firstToken = CancelToken();
      final first = service.load(_descriptor(), cancelToken: firstToken);
      final second = service.load(
        _descriptor(signature: 'rotated'),
        forceRefresh: true,
      );

      await _waitForCalls(httpClient, 1);
      expect(httpClient.calls, hasLength(1));
      expect(httpClient.calls.single.cancelToken, isNull);

      firstToken.cancel('tile disposed');
      await expectLater(
        first,
        throwsA(
          isA<MediaAssetFailure>().having(
            (failure) => failure.kind,
            'kind',
            MediaAssetFailureKind.cancelled,
          ),
        ),
      );

      httpClient.complete(
        0,
        _response(bytes: [1, 2, 3], etag: '"etag-v1"'),
      );
      final sharedResult = await second;

      expect(sharedResult.etag, '"etag-v1"');
      expect(httpClient.calls, hasLength(1));

      final refreshed = service.load(
        _descriptor(signature: 'third'),
        forceRefresh: true,
      );
      await _waitForCalls(httpClient, 2);
      expect(httpClient.calls[1].ifNoneMatch, '"etag-v1"');
      httpClient.complete(
        1,
        const MediaAssetHttpResponse(
          notModified: true,
          bytes: null,
          etag: '"etag-v1"',
        ),
      );

      expect((await refreshed).fromCache, isTrue);
    },
  );

  test('new stable URI starts a new transfer and stale completion is ignored', () async {
    final versionOne = service.load(_descriptor(path: 'preview-v1.jpg'));
    await _waitForCalls(httpClient, 1);

    final versionTwo = service.load(_descriptor(path: 'preview-v2.jpg'));
    await _waitForCalls(httpClient, 2);

    httpClient.complete(
      1,
      _response(bytes: [2], etag: '"etag-v2"'),
    );
    expect((await versionTwo).etag, '"etag-v2"');

    httpClient.complete(
      0,
      _response(bytes: [1], etag: '"etag-v1"'),
    );
    expect((await versionOne).etag, '"etag-v1"');
    expect(coordinator.snapshot(_descriptor().key)?.etag, '"etag-v2"');
  });

  test('device and media kind remain separate in-flight identities', () async {
    final preview = service.load(_descriptor());
    final thumbnail = service.load(
      _descriptor(kind: MediaAssetKind.thumbnail),
    );
    final otherDevice = service.load(_descriptor(deviceId: 'box-2'));

    await _waitForCalls(httpClient, 3);
    for (var index = 0; index < 3; index++) {
      httpClient.complete(
        index,
        _response(bytes: [index], etag: '"etag-$index"'),
      );
    }

    await Future.wait([preview, thumbnail, otherDevice]);
    expect(httpClient.calls, hasLength(3));
  });

  test('persisted ETag is restored after cache object recreation', () async {
    await cache.write(
      _descriptor(),
      Uint8List.fromList([8, 9]),
      etag: '"persisted-etag"',
    );
    final restartedCache = MediaAssetCache(
      manager: manager,
      etagStore: etagStore,
    );
    final restartedService = MediaAssetService(
      httpClient: httpClient,
      cache: restartedCache,
      coordinator: coordinator,
    );

    final load = restartedService.load(_descriptor(), forceRefresh: true);
    await _waitForCalls(httpClient, 1);

    expect(httpClient.calls.single.ifNoneMatch, '"persisted-etag"');
    httpClient.complete(
      0,
      const MediaAssetHttpResponse(
        notModified: true,
        bytes: null,
        etag: '"persisted-etag"',
      ),
    );
    expect((await load).fromCache, isTrue);
    restartedService.dispose();
  });
}

MediaAssetDescriptor _descriptor({
  String fileId = 'photo-1',
  String path = 'preview.jpg',
  String signature = 'initial',
  String deviceId = 'box-1',
  MediaAssetKind kind = MediaAssetKind.preview,
}) => MediaAssetDescriptor(
  key: MediaAssetKey(
    deviceId: deviceId,
    fileId: fileId,
    kind: kind,
  ),
  uri: Uri.parse('http://box.local/media/$path?signature=$signature'),
  status: MediaAssetStatus.ready,
);

MediaAssetHttpResponse _response({
  required List<int> bytes,
  required String etag,
}) => MediaAssetHttpResponse(
  notModified: false,
  bytes: Uint8List.fromList(bytes),
  etag: etag,
  contentType: 'image/jpeg',
);

Future<void> _waitForCalls(_PendingHttpClient client, int count) async {
  for (var attempt = 0; attempt < 20 && client.calls.length < count; attempt++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(client.calls, hasLength(count));
}

class _HttpCall {
  const _HttpCall({
    required this.uri,
    required this.ifNoneMatch,
    required this.cancelToken,
  });

  final Uri uri;
  final String? ifNoneMatch;
  final CancelToken? cancelToken;
}

class _PendingHttpClient extends MediaAssetHttpClient {
  _PendingHttpClient() : super(dio: Dio());

  final List<_HttpCall> calls = [];
  final List<Completer<MediaAssetHttpResponse>> _responses = [];

  @override
  Future<MediaAssetHttpResponse> fetch(
    Uri uri, {
    String? ifNoneMatch,
    CancelToken? cancelToken,
  }) {
    calls.add(
      _HttpCall(
        uri: uri,
        ifNoneMatch: ifNoneMatch,
        cancelToken: cancelToken,
      ),
    );
    final response = Completer<MediaAssetHttpResponse>();
    _responses.add(response);
    return response.future;
  }

  void fail(int index, MediaAssetFailure failure) {
    _responses[index].completeError(failure);
  }

  void complete(int index, MediaAssetHttpResponse response) {
    _responses[index].complete(response);
  }

  @override
  void dispose() {}
}

class _MemoryEtagStore implements MediaAssetEtagStore {
  final Map<String, String> values = {};

  @override
  String? read(String cacheKey) => values[cacheKey];

  @override
  Future<void> remove(String cacheKey) async {
    values.remove(cacheKey);
  }

  @override
  Future<void> write(String cacheKey, String etag) async {
    values[cacheKey] = etag;
  }
}

class _MemoryCacheManager implements BaseCacheManager {
  final MemoryFileSystem _fileSystem = MemoryFileSystem();
  final Map<String, FileInfo> _entries = {};
  var _fileIndex = 0;

  @override
  Future<FileInfo?> getFileFromCache(
    String key, {
    bool ignoreMemCache = false,
  }) async => _entries[key];

  @override
  Future<file_api.File> putFile(
    String url,
    Uint8List fileBytes, {
    String? key,
    String? eTag,
    Duration maxAge = const Duration(days: 30),
    String fileExtension = 'file',
  }) async {
    final file = _fileSystem.file('/cache/${_fileIndex++}.$fileExtension');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(fileBytes);
    _entries[key ?? url] = FileInfo(
      file,
      FileSource.Cache,
      DateTime.now().add(maxAge),
      url,
    );
    return file;
  }

  @override
  Future<void> removeFile(String key) async {
    final info = _entries.remove(key);
    if (info != null && await info.file.exists()) {
      await info.file.delete();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
