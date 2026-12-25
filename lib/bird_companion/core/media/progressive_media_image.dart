import 'dart:async';

import 'package:aves/bird_companion/core/media/media_asset_coordinator.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/media_asset_service.dart';
import 'package:aves/bird_companion/core/network/event_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show MatrixUtils, RenderAbstractViewport;

typedef MediaPlaceholderBuilder = Widget Function(BuildContext context);
typedef MediaFailureBuilder =
    Widget Function(
      BuildContext context,
      Object error,
      VoidCallback retry,
    );

/// Displays one media resource while delegating all retry timers and event
/// routing to the shared [MediaAssetCoordinator].
class ProgressiveMediaImage extends StatefulWidget {
  const ProgressiveMediaImage({
    super.key,
    required this.descriptor,
    required this.loader,
    required this.coordinator,
    required this.placeholderBuilder,
    required this.failureBuilder,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.cacheWidth,
    this.cacheHeight,
    this.preserveDecodeAspectRatio = false,
    this.allowNetworkFallback = true,
    this.onPresented,
    this.onVisibleImage,
    this.onFirstFrame,
    this.onDecodedFrame,
  });

  final MediaAssetDescriptor descriptor;
  final MediaAssetLoader loader;
  final MediaAssetCoordinator coordinator;
  final MediaPlaceholderBuilder placeholderBuilder;
  final MediaFailureBuilder failureBuilder;
  final BoxFit fit;
  final Alignment alignment;
  final int? cacheWidth;
  final int? cacheHeight;
  final bool preserveDecodeAspectRatio;
  final bool allowNetworkFallback;
  final ValueChanged<bool>? onPresented;
  final ValueChanged<ImageProvider>? onVisibleImage;
  final VoidCallback? onFirstFrame;
  final VoidCallback? onDecodedFrame;

  @override
  State<ProgressiveMediaImage> createState() => _ProgressiveMediaImageState();
}

class _ProgressiveMediaImageState extends State<ProgressiveMediaImage> {
  StreamSubscription<MediaAssetUpdate>? _assetSubscription;
  StreamSubscription<EventConnectionState>? _connectionSubscription;
  MediaAssetLoadResult? _loaded;
  Object? _terminalError;
  CancelToken? _cancelToken;
  var _loadGeneration = 0;
  var _resourceGeneration = 0;
  var _hasFrame = false;
  var _loading = false;
  var _fallbackActivated = false;
  var _retryAfterCurrentLoad = false;

  @override
  void initState() {
    super.initState();
    _subscribe();
    widget.coordinator.track(widget.descriptor);
    unawaited(_activateForStatus());
  }

  @override
  void didUpdateWidget(ProgressiveMediaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final resourceChanged = !oldWidget.descriptor.sameResource(widget.descriptor) || oldWidget.loader != widget.loader || oldWidget.coordinator != widget.coordinator;
    if (resourceChanged) {
      _cancelCurrentLoad();
      unawaited(_assetSubscription?.cancel());
      unawaited(_connectionSubscription?.cancel());
      _loaded = null;
      _resourceGeneration++;
      _hasFrame = false;
      _terminalError = null;
      _fallbackActivated = false;
      _retryAfterCurrentLoad = false;
      _subscribe();
    } else if (oldWidget.descriptor.status != widget.descriptor.status) {
      _terminalError = null;
      _fallbackActivated = false;
    }
    widget.coordinator.track(widget.descriptor);
    final renewed = oldWidget.descriptor.uri != widget.descriptor.uri;
    if (resourceChanged || _loaded == null && (renewed && !_loading || oldWidget.descriptor.status != widget.descriptor.status || (!oldWidget.allowNetworkFallback && widget.allowNetworkFallback))) {
      unawaited(_activateForStatus());
    }
  }

  void _subscribe() {
    _assetSubscription = widget.coordinator.watch(widget.descriptor.key).listen(_onAssetUpdate);
    _connectionSubscription = widget.coordinator.eventConnectionStates.listen(
      _onConnectionState,
    );
  }

  Future<void> _activateForStatus() async {
    final descriptor = widget.coordinator.snapshot(widget.descriptor.key)?.descriptor ?? widget.descriptor;
    final status = descriptor.status;
    if (status == MediaAssetStatus.failed) {
      if (mounted) {
        setState(() {
          _terminalError = const MediaAssetFailure(
            kind: MediaAssetFailureKind.assetFailed,
            statusCode: 409,
            errorCode: 'asset_failed',
          );
        });
      }
      return;
    }
    if (status.canRequest) {
      await _load(descriptor: descriptor);
      return;
    }
    if (widget.allowNetworkFallback && widget.coordinator.eventConnectionState != EventConnectionState.connected) {
      _fallbackActivated = true;
      await _load(forceRefresh: true);
    }
  }

  void _onConnectionState(EventConnectionState state) {
    if (state == EventConnectionState.connected || !widget.allowNetworkFallback || _fallbackActivated || !widget.descriptor.status.isWaiting) {
      return;
    }
    _fallbackActivated = true;
    unawaited(_load(forceRefresh: true));
  }

  void _onAssetUpdate(MediaAssetUpdate update) {
    switch (update.reason) {
      case MediaAssetUpdateReason.assetReadyEvent:
      case MediaAssetUpdateReason.detailRefresh:
        _fallbackActivated = false;
        _cancelCurrentLoad();
        unawaited(
          _load(
            forceRefresh: true,
            supersede: true,
            renewAddress: update.reason == MediaAssetUpdateReason.detailRefresh,
            descriptor: update.snapshot.descriptor,
          ),
        );
      case MediaAssetUpdateReason.retryDue:
        if (_loading) {
          _retryAfterCurrentLoad = true;
        } else {
          unawaited(_load(forceRefresh: true));
        }
      case MediaAssetUpdateReason.terminalFailure:
        final failure = update.snapshot.lastFailure;
        if (failure != null && mounted) {
          setState(() => _terminalError = failure);
        }
      case MediaAssetUpdateReason.tracked:
      case MediaAssetUpdateReason.statusChanged:
      case MediaAssetUpdateReason.retryScheduled:
      case MediaAssetUpdateReason.loaded:
        break;
    }
  }

  Future<void> _load({
    bool forceRefresh = false,
    bool supersede = false,
    bool renewAddress = false,
    MediaAssetDescriptor? descriptor,
  }) async {
    if (_loading && !supersede) return;
    if (supersede) _cancelCurrentLoad();
    final generation = ++_loadGeneration;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    _loading = true;
    try {
      final loader = widget.loader;
      final target = descriptor ?? widget.descriptor;
      final result = renewAddress && loader is MediaAssetService
          ? await loader.load(target, forceRefresh: true, renewAddress: true, cancelToken: cancelToken)
          : await loader.load(target, forceRefresh: forceRefresh, cancelToken: cancelToken);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loaded = result;
        _terminalError = null;
      });
    } on MediaAssetFailure catch (failure) {
      if (!mounted || generation != _loadGeneration || failure.kind == MediaAssetFailureKind.cancelled) {
        return;
      }
      if (!failure.retryable) {
        setState(() => _terminalError = failure);
      }
    } on MediaAssetStateException catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _terminalError = error);
      }
    } catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _terminalError = error);
      }
    } finally {
      if (generation == _loadGeneration) {
        _loading = false;
        if (identical(_cancelToken, cancelToken)) _cancelToken = null;
        if (_retryAfterCurrentLoad && mounted) {
          _retryAfterCurrentLoad = false;
          unawaited(_load(forceRefresh: true));
        }
      }
    }
  }

  void _manualRetry() {
    if (!mounted) return;
    setState(() => _terminalError = null);
    final retryDescriptor = widget.descriptor.copyWith(
      status: MediaAssetStatus.legacy,
    );
    widget.coordinator.resetForManualRetry(retryDescriptor);
    unawaited(
      _load(
        forceRefresh: true,
        supersede: true,
        renewAddress: true,
        descriptor: retryDescriptor,
      ),
    );
  }

  void _cancelCurrentLoad() {
    _loadGeneration++;
    _loading = false;
    _retryAfterCurrentLoad = false;
    _cancelToken?.cancel('Media resource changed.');
    _cancelToken = null;
  }

  @override
  void dispose() {
    _cancelCurrentLoad();
    unawaited(_assetSubscription?.cancel());
    unawaited(_connectionSubscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loaded = _loaded;
    if (loaded != null) {
      final provider = FileImage(loaded.file);
      final image = widget.preserveDecodeAspectRatio && (widget.cacheWidth != null || widget.cacheHeight != null)
          ? ResizeImage(provider, width: widget.cacheWidth, height: widget.cacheHeight, policy: ResizeImagePolicy.fit)
          : ResizeImage.resizeIfNeeded(widget.cacheWidth, widget.cacheHeight, provider);
      final imageProvider = image;
      return Image(
        image: image,
        key: ValueKey(
          'media-image-${widget.descriptor.key.fileId}-'
          '${widget.descriptor.key.kind.wireValue}-$_resourceGeneration',
        ),
        fit: widget.fit,
        alignment: widget.alignment,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (!wasSynchronouslyLoaded && frame == null) {
            // Image keeps its previous decoded frame during a same-resource reload.
            return _hasFrame ? child : widget.placeholderBuilder(context);
          }
          _hasFrame = true;
          final onFirstFrame = widget.onFirstFrame;
          final onDecodedFrame = widget.onDecodedFrame;
          if (widget.onPresented != null || onFirstFrame != null || onDecodedFrame != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;
              final image = context.findRenderObject();
              if (image == null || !image.attached) return;
              if (widget.onDecodedFrame == onDecodedFrame) onDecodedFrame?.call();
              if (!mounted || _loaded != loaded || ModalRoute.isCurrentOf(context) == false) return;
              final viewport = RenderAbstractViewport.maybeOf(image);
              if (viewport != null) {
                final bounds = MatrixUtils.transformRect(image.getTransformTo(viewport), image.paintBounds);
                if (!bounds.overlaps(viewport.paintBounds)) return;
              }
              widget.onVisibleImage?.call(imageProvider);
              widget.onPresented?.call(loaded.fromCache);
              if (widget.onFirstFrame == onFirstFrame) onFirstFrame?.call();
            });
          }
          return child;
        },
        errorBuilder: (context, error, _) => widget.failureBuilder(context, error, _manualRetry),
      );
    }
    final error = _terminalError;
    return error == null ? widget.placeholderBuilder(context) : widget.failureBuilder(context, error, _manualRetry);
  }
}
