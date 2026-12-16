import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/media/media_asset_coordinator.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/media_asset_service.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:flutter/material.dart';

class SubjectOverlayView extends StatelessWidget {
  const SubjectOverlayView({
    super.key,
    required this.photo,
    required this.subjects,
    this.onPrevious,
    this.onNext,
    this.onEnlarge,
    this.navigationEnabled = true,
    this.mediaAssetLoader,
    this.mediaAssetCoordinator,
    this.deviceNamespace,
    this.allowNetworkFallback = true,
    this.borderRadius = 26,
    this.height,
    this.enlargeAtTop = false,
    this.transformationController,
    this.zoomEnabled = false,
  });

  final PhotoDetail photo;
  final List<SubjectBox> subjects;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onEnlarge;
  final bool navigationEnabled;
  final MediaAssetLoader? mediaAssetLoader;
  final MediaAssetCoordinator? mediaAssetCoordinator;
  final String? deviceNamespace;
  final bool allowNetworkFallback;
  final double borderRadius;
  final double? height;
  final bool enlargeAtTop;
  final TransformationController? transformationController;
  final bool zoomEnabled;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Keep the approved near-square review viewport on every camera format.
      // The original dimensions still drive cache decoding below.
      final naturalHeight = constraints.maxWidth / 1.22;
      // Do not use the original camera resolution as physical widget height.
      // A capped responsive preview keeps the review controls reachable on a
      // 390×844 phone as well as on larger Android screens.
      final resolvedHeight = height ?? naturalHeight.clamp(240.0, 360.0);
      final mediaLayer = Stack(
        fit: StackFit.expand,
        children: [
          ProgressivePhotoImage(
            photo: photo.summary,
            kind: MediaAssetKind.preview,
            loader: mediaAssetLoader,
            coordinator: mediaAssetCoordinator,
            deviceNamespace: deviceNamespace,
            allowNetworkFallback: allowNetworkFallback,
            fallbackToThumbnail: true,
            fit: BoxFit.cover,
            cacheWidth: (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(320, 1440),
            cacheHeight: (resolvedHeight * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(240, 1080),
            legacyCacheVariant: 'preview',
            missingBuilder: (_) => ColoredBox(
              color: AppColors.mist,
            ),
            placeholderBuilder: (_) => ColoredBox(
              color: AppColors.brandLight,
              child: const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          for (var subjectIndex = 0; subjectIndex < subjects.length; subjectIndex++)
            Positioned(
              left: subjects[subjectIndex].x * constraints.maxWidth,
              top: subjects[subjectIndex].y * resolvedHeight,
              width: subjects[subjectIndex].width * constraints.maxWidth,
              height: subjects[subjectIndex].height * resolvedHeight,
              child: DecoratedBox(
                key: ValueKey('subject-box-$subjectIndex'),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.lightGreenAccent, width: 2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
        ],
      );
      final stageContent = transformationController == null
          ? mediaLayer
          : InteractiveViewer(
              transformationController: transformationController,
              minScale: 1,
              maxScale: 4,
              panEnabled: zoomEnabled,
              scaleEnabled: zoomEnabled,
              child: mediaLayer,
            );
      final stack = SizedBox(
        height: resolvedHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            stageContent,
            if (onPrevious != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: _PhotoNavigationButton(
                    key: const ValueKey('photo-previous-button'),
                    icon: Icons.chevron_left_rounded,
                    tooltip: '上一张',
                    enabled: navigationEnabled,
                    onPressed: onPrevious!,
                  ),
                ),
              ),
            if (onNext != null)
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: _PhotoNavigationButton(
                    key: const ValueKey('photo-next-button'),
                    icon: Icons.chevron_right_rounded,
                    tooltip: '下一张',
                    enabled: navigationEnabled,
                    onPressed: onNext!,
                  ),
                ),
              ),
            if (onEnlarge != null)
              Positioned(
                right: 8,
                top: enlargeAtTop ? 8 : null,
                bottom: enlargeAtTop ? null : 6,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('photo-enlarge'),
                  onPressed: onEnlarge,
                  icon: const Icon(Icons.fullscreen, size: 18),
                  label: const Text('查看大图'),
                ),
              ),
          ],
        ),
      );
      if (borderRadius <= 0) return stack;
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: stack,
      );
    },
  );
}

class _PhotoNavigationButton extends StatelessWidget {
  const _PhotoNavigationButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.paperStrong.withValues(alpha: enabled ? .52 : .30),
      shape: BoxShape.circle,
    ),
    child: IconButton(
      tooltip: tooltip,
      onPressed: enabled ? onPressed : null,
      color: AppColors.inkMuted,
      disabledColor: AppColors.inkMuted.withValues(alpha: .42),
      iconSize: 40,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 52, height: 52),
      icon: Icon(icon),
    ),
  );
}
