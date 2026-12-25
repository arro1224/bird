import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/files/media_cache_identity.dart';
import 'package:aves/bird_companion/core/media/media_asset_coordinator.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/media_asset_service.dart';
import 'package:aves/bird_companion/core/media/progressive_media_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/analysis_placeholder.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'multi_bird_tile_summary.dart';

class PhotoTile extends StatelessWidget {
  const PhotoTile({
    super.key,
    required this.photo,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.compact = false,
    this.album = false,
    this.cover = false,
    this.selecting = false,
    this.ordinal,
    this.search,

    this.operationFailed = false,
    this.deviceNamespace,
    this.showRatingOverlay = true,
    this.mediaAssetLoader,
    this.mediaAssetCoordinator,
    this.allowNetworkFallback = true,
    this.onFirstThumbnail,
    this.birdSummary,
    this.birdSummaryFromCache = false,
  });

  final PhotoSummary photo;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool compact;
  final bool album, cover, selecting;
  final int? ordinal;
  final String? search;
  final bool operationFailed;
  final String? deviceNamespace;
  final bool showRatingOverlay;
  final MediaAssetLoader? mediaAssetLoader;
  final MediaAssetCoordinator? mediaAssetCoordinator;
  final bool allowNetworkFallback;
  final VoidCallback? onFirstThumbnail;
  final MultiBirdSummary? birdSummary;
  final bool birdSummaryFromCache;

  @override
  Widget build(BuildContext context) {
    final image = photo.preview.thumbnailUri;
    // A wide cover cuts off the head in most portrait photographs if centered.
    final portrait = (photo.preview.height ?? 0) > (photo.preview.width ?? 0);
    final alignment = cover && portrait ? const Alignment(0, -.25) : Alignment.center;
    final needsReview = photo.needsRecognitionReview;
    final summary = birdSummary?.fileId == photo.id && (birdSummary?.availability == MultiBirdSummaryAvailability.notFound || photo.version != null && birdSummary?.photoVersion == photo.version) ? birdSummary : null;
    final hasSpecies = summary?.availability == MultiBirdSummaryAvailability.ready && summary!.candidateCount! > 0;
    final summaryTextHeight = MediaQuery.textScalerOf(context).scale(10);
    final scoreBottom = hasSpecies ? 16 + summaryTextHeight : 7.0;
    final statusBottom = summary == null ? 7.0 : scoreBottom + MediaQuery.textScalerOf(context).scale(compact ? 16 : 18) + 5;

    final name = [summary?.primaryDisplaySpecies, photo.displaySpecies, photo.recognition?.top1Class].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).firstOrNull ?? photo.filename;
    final state = KeepStateWireValue.fromWire(photo.keepState);
    final count = summary?.candidateCount ?? 0;
    final query = search?.trim().toLowerCase() ?? '';
    final hint = query.isEmpty || name.toLowerCase().contains(query)
        ? null
        : photo.userTags.any((t) => t.toLowerCase().contains(query))
        ? '标签匹配'
        : photo.filename.toLowerCase().contains(query)
        ? '文件名匹配'
        : '其他识别结果';
    final time = photo.capturedAt?.toLocal();
    final clock = time == null ? '' : '  ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final label = switch (state) {
      KeepState.keep => '已保留',
      KeepState.featured => '精选',
      KeepState.discard => '不选',
      _ => '',
    };
    final stamp = operationFailed
        ? '操作失败'
        : count > 1
        ? '$count 只'
        : photo.analysisState == AnalysisState.failed
        ? '识别失败'
        : needsReview
        ? '待核对'
        : null;
    final tile = LayoutBuilder(
      builder: (context, constraints) {
        final pixelRatio = MediaQuery.devicePixelRatioOf(context);
        final cacheWidth = (constraints.maxWidth * pixelRatio).ceil().clamp(64, 1024);
        final cacheHeight = (constraints.maxHeight * pixelRatio).ceil().clamp(64, 1024);
        return RepaintBoundary(
          child: Material(
            color: AppColors.mist,
            borderRadius: BorderRadius.circular(
              cover
                  ? 20
                  : album
                  ? 14
                  : compact
                  ? compactRadius
                  : 14,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (image != null && image.toString().isNotEmpty)
                    if (mediaAssetLoader != null && mediaAssetCoordinator != null)
                      ProgressiveMediaImage(
                        descriptor: MediaAssetDescriptor(
                          key: MediaAssetKey(
                            deviceId: _deviceIdFor(image),
                            fileId: photo.id,
                            kind: MediaAssetKind.thumbnail,
                          ),
                          uri: image,
                          status: photo.preview.thumbnailStatus,
                        ),
                        loader: mediaAssetLoader!,
                        coordinator: mediaAssetCoordinator!,
                        fit: BoxFit.cover,
                        alignment: alignment,
                        cacheWidth: cacheWidth,
                        cacheHeight: cover ? null : cacheHeight,
                        preserveDecodeAspectRatio: album,
                        allowNetworkFallback: allowNetworkFallback,
                        onFirstFrame: onFirstThumbnail,
                        placeholderBuilder: (_) => KeyedSubtree(
                          key: ValueKey('media-asset-pending-${photo.id}'),
                          child: AnalysisPlaceholder(
                            state: photo.analysisState,
                          ),
                        ),
                        failureBuilder: (_, error, retry) => _ThumbnailFailure(
                          key: ValueKey(
                            'media-asset-failed-${photo.id}',
                          ),
                          error: error,
                          compact: compact,
                          onRetry: retry,
                          photoId: photo.id,
                        ),
                      )
                    else
                      CachedNetworkImage(
                        imageUrl: image.toString(),
                        fit: BoxFit.cover,
                        alignment: alignment,
                        cacheKey: mediaCacheIdentity(
                          uri: image,
                          mediaId: photo.id,
                          variant: 'thumbnail',
                          deviceNamespace: deviceNamespace,
                        ),
                        memCacheWidth: cacheWidth,
                        memCacheHeight: album ? null : cacheHeight,
                        maxWidthDiskCache: cacheWidth * 2,
                        maxHeightDiskCache: cacheHeight * 2,
                        placeholder: (_, _) => AnalysisPlaceholder(
                          state: photo.analysisState,
                        ),
                        errorWidget: (_, _, _) => AnalysisPlaceholder(
                          state: photo.analysisState,
                        ),
                      )
                  else
                    AnalysisPlaceholder(state: photo.analysisState),
                  if (album) ...[
                    if (cover) ...[
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black38, Colors.transparent, Colors.black87], stops: [0, .37, 1]),
                        ),
                      ),
                      Positioned(right: 14, top: 12, child: _photoBadge('最近收到$clock', dark: true)),
                      Positioned(
                        left: 16,
                        bottom: 12,
                        right: 12,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 23, color: Colors.white, fontWeight: FontWeight.w800),
                                  ),
                                  Text(
                                    [if (label.isNotEmpty) label, if (count > 1) '$count 只' else if (needsReview) '鸟名待核对' else if (photo.hasManualSpecies) '已核对' else if (photo.hasCompletedRecognition) 'AI 建议', '查看照片'].join('  ·  '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 15, color: Colors.white, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                            const CircleAvatar(
                              radius: 20,
                              backgroundColor: Colors.white24,
                              child: Icon(Icons.north_east_rounded, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ] else if (stamp != null)
                      Positioned(
                        left: 6,
                        bottom: 6,
                        right: 6,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: KeyedSubtree(
                            key: count > 1 ? ValueKey('multibird-badge-${photo.id}') : null,
                            child: _photoBadge(stamp, warning: operationFailed || count <= 1),
                          ),
                        ),
                      ),
                    if (selecting)
                      Positioned(
                        right: 7,
                        top: 7,
                        child: Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          constraints: const BoxConstraints(minHeight: 30, minWidth: 30),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: selected ? AppColors.brand : Colors.black26,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: Text(
                            ordinal?.toString() ?? '',
                            style: const TextStyle(fontSize: 14, color: Colors.white, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    if (selected)
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(width: 3, color: AppColors.brand),
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                  ] else ...[
                    ...overlayLayers(
                      score: photo.rating?.totalScore,
                      keepState: KeepStateWireValue.fromWire(photo.keepState),
                      compact: compact,
                      selected: selected,
                      showRatingOverlay: showRatingOverlay,
                      scoreBottom: scoreBottom,
                    ),
                    if (summary != null)
                      Positioned.fill(
                        child: MultiBirdTileSummary(
                          summary: summary,
                          fromCache: birdSummaryFromCache,
                          topInset: showRatingOverlay && (operationFailed || !compact && photo.analysisState == AnalysisState.failed) ? 32 : 6,
                        ),
                      ),
                    if (showRatingOverlay && operationFailed)
                      const Positioned(
                        left: 7,
                        top: 7,
                        child: _StatusBadge(
                          label: '操作失败',
                          color: AppColors.danger,
                        ),
                      ),
                    if (showRatingOverlay && !operationFailed && !compact && photo.analysisState == AnalysisState.failed)
                      const Positioned(
                        left: 8,
                        top: 8,
                        child: _StatusBadge(label: '识别未完成', color: AppColors.danger),
                      )
                    else if (showRatingOverlay && !compact && photo.clarityState == ClarityState.blurred)
                      Positioned(
                        right: 7,
                        bottom: statusBottom,
                        child: const _StatusBadge(label: '模糊', color: AppColors.inkMuted),
                      )
                    else if (showRatingOverlay && !compact && needsReview)
                      Positioned(
                        right: 7,
                        bottom: statusBottom,
                        child: const _StatusBadge(label: '需要确认', color: AppColors.amber),
                      )
                    else if (showRatingOverlay && !compact && photo.isRecommended)
                      Positioned(
                        right: 7,
                        bottom: statusBottom,
                        child: const _StatusBadge(label: '系统推荐', color: AppColors.brandDark),
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!album || cover) return tile;
    final markColor = state == KeepState.keep
        ? AppColors.brand
        : state == KeepState.featured
        ? const Color(0xff945700)
        : AppColors.inkMuted;
    return Semantics(
      label: '$name ${photo.filename} $label${selected ? "，已选第 $ordinal 张" : ""}',
      selected: selected,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: tile),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.only(top: 5, bottom: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: compact ? 14 : 16, fontWeight: FontWeight.w700, color: Colors.black),
                        ),
                      ),
                      if (label.isNotEmpty) ...[
                        Icon(
                          state == KeepState.keep
                              ? Icons.check_rounded
                              : state == KeepState.featured
                              ? Icons.star_outline
                              : Icons.remove_circle_outline,
                          size: 16,
                          color: markColor,
                          semanticLabel: label,
                        ),
                        if (!compact && MediaQuery.textScalerOf(context).scale(14) < 19)
                          Text(
                            label,
                            style: TextStyle(color: state == KeepState.keep ? Colors.black : markColor, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                      ],
                    ],
                  ),
                  if (query.isNotEmpty)
                    Text(
                      hint ?? '鸟名匹配',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.inkMuted, fontSize: 13),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _photoBadge(String text, {bool dark = false, bool warning = false}) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(8),
      color: dark
          ? Colors.black54
          : warning
          ? const Color(0xffffedc6)
          : AppColors.cream,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: dark
              ? Colors.white
              : warning
              ? const Color(0xff834300)
              : Colors.black,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );

  static const compactRadius = 9.0;

  /// Shared by the album and its non-interactive display settings preview.
  static List<Widget> overlayLayers({
    required double? score,
    required KeepState keepState,
    required bool compact,
    required bool selected,
    required bool showRatingOverlay,
    double scoreBottom = 7,
  }) {
    final state = keepState.wireValue;
    final (statusIcon, statusText) = switch (keepState) {
      KeepState.pending => (Icons.schedule_rounded, '待定'),
      KeepState.keep => (Icons.check_rounded, '已保留'),
      KeepState.discard => (Icons.close_rounded, '已弃用'),
      KeepState.featured => (Icons.star_rounded, '精选'),
    };
    final statusColor = switch (keepState) {
      KeepState.pending => AppColors.pending,
      KeepState.keep => AppColors.keep,
      KeepState.discard => AppColors.danger,
      KeepState.featured => AppColors.featured,
    };
    return [
      const IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.transparent,
                Color(0xAA182016),
              ],
            ),
          ),
        ),
      ),
      if (showRatingOverlay)
        Positioned(
          left: 8,
          bottom: scoreBottom,
          child: Text(
            score?.toStringAsFixed(1) ?? '—',
            style: TextStyle(
              color: Colors.white,
              fontSize: compact ? 16 : 18,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      if (selected || showRatingOverlay)
        Positioned(
          right: 8,
          top: 8,
          child: selected
              ? const CircleAvatar(
                  radius: 12,
                  backgroundColor: AppColors.brand,
                  child: Icon(Icons.check_rounded, size: 16, color: Colors.white),
                )
              : DecoratedBox(
                  key: ValueKey('photo-mark-$state'),
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: .85)),
                  ),
                  child: SizedBox.square(
                    dimension: compact ? 22 : 24,
                    child: Icon(
                      key: ValueKey('photo-status-$state'),
                      statusIcon,
                      semanticLabel: statusText,
                      size: compact ? 14 : 16,
                      color: keepState == KeepState.keep ? Colors.white : const Color(0xFF231A0F),
                    ),
                  ),
                ),
        ),
    ];
  }

  String _deviceIdFor(Uri image) {
    final explicit = deviceNamespace?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return image.authority.isEmpty ? 'unbound' : image.authority;
  }
}

class _ThumbnailFailure extends StatelessWidget {
  const _ThumbnailFailure({
    super.key,
    required this.error,
    required this.compact,
    required this.onRetry,
    required this.photoId,
  });

  final Object error;
  final bool compact;
  final VoidCallback onRetry;
  final String photoId;

  @override
  Widget build(BuildContext context) {
    final failure = error is MediaAssetFailure ? error as MediaAssetFailure : null;
    final generatedFailed = failure?.kind == MediaAssetFailureKind.assetFailed;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(compact ? 4 : 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.broken_image_outlined,
                size: compact ? 20 : 26,
                color: AppColors.inkMuted,
              ),
              SizedBox(height: compact ? 1 : 4),
              Text(
                generatedFailed ? '缩略图生成失败' : '缩略图暂不可用',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.inkMuted,
                  fontSize: compact ? 9 : 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(
                height: compact ? 24 : 30,
                child: TextButton(
                  key: ValueKey('media-asset-retry-$photoId'),
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    '重试',
                    style: TextStyle(fontSize: compact ? 10 : 12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color.withValues(alpha: .9), borderRadius: BorderRadius.circular(6)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Text(
        label,
        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
      ),
    ),
  );
}
