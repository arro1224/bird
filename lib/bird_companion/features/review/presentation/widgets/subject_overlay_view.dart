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
    this.navigationEnabled = true,
    this.mediaAssetLoader,
    this.mediaAssetCoordinator,
    this.deviceNamespace,
    this.allowNetworkFallback = true,
    this.borderRadius = 26,
    this.height,
    this.darkroom = false,
    this.transformationController,
    this.zoomEnabled = false,
  });

  final PhotoDetail photo;
  final List<SubjectBox> subjects;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final bool navigationEnabled;
  final MediaAssetLoader? mediaAssetLoader;
  final MediaAssetCoordinator? mediaAssetCoordinator;
  final String? deviceNamespace;
  final bool allowNetworkFallback;
  final double borderRadius;
  final double? height;
  final bool darkroom;
  final TransformationController? transformationController;
  final bool zoomEnabled;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Keep the approved near-square review viewport on every camera format.
      // The original dimensions still drive cache decoding below.
      final naturalHeight = constraints.maxWidth / (darkroom ? 1.05 : 1.22);
      // Do not use the original camera resolution as physical widget height.
      // A capped responsive preview keeps the review controls reachable on a
      // 390×844 phone as well as on larger Android screens.
      final resolvedHeight = height ?? naturalHeight.clamp(240.0, darkroom ? 400.0 : 360.0);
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
              color: darkroom ? const Color(0xFF050706) : const Color(0xff24352d),
            ),
            placeholderBuilder: (_) => ColoredBox(
              color: darkroom ? const Color(0xFF101412) : const Color(0xffdfe7d8),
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
                    darkroom: darkroom,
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
                    darkroom: darkroom,
                    onPressed: onNext!,
                  ),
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
    required this.darkroom,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final bool darkroom;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: darkroom
          ? const Color(0xFF0D0F0E).withValues(alpha: enabled ? .48 : .22)
          : AppColors.paperStrong.withValues(alpha: enabled ? .52 : .30),
      shape: BoxShape.circle,
    ),
    child: IconButton(
      tooltip: tooltip,
      onPressed: enabled ? onPressed : null,
      color: darkroom ? Colors.white.withValues(alpha: .90) : AppColors.inkMuted,
      disabledColor: darkroom ? Colors.white.withValues(alpha: .36) : AppColors.inkMuted.withValues(alpha: .42),
      iconSize: 40,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 52, height: 52),
      icon: Icon(icon),
    ),
  );
}
