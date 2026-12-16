import 'package:aves/bird_companion/app/theme/bird_ui.dart';
import 'package:aves/bird_companion/core/media/media_asset_coordinator.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/media_asset_service.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';

class ComparisonPhotoPane extends StatelessWidget {
  const ComparisonPhotoPane({
    super.key,
    required this.detail,
    required this.rank,
    this.selected = false,
    required this.saving,
    this.onTap,
    this.onMark,
    this.transformationController,
    this.mediaAssetLoader,
    this.mediaAssetCoordinator,
    this.deviceNamespace,
    this.allowNetworkFallback = true,
  });

  final ReviewDetail detail;
  final int rank;
  final bool selected;
  final bool saving;
  final VoidCallback? onTap;
  final ValueChanged<KeepState>? onMark;
  final TransformationController? transformationController;
  final MediaAssetLoader? mediaAssetLoader;
  final MediaAssetCoordinator? mediaAssetCoordinator;
  final String? deviceNamespace;
  final bool allowNetworkFallback;

  @override
  Widget build(BuildContext context) {
    final photo = detail.photo.summary;
    final reasons = photo.rating?.reasonTags ?? const <String>[];
    final currentScore = detail.decision?.userScore ?? photo.rating?.totalScore;
    return BirdPressable(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF050706),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? const Color(0xFF7EE0A3) : const Color(0x26FFFFFF),
                  width: selected ? 2.2 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  InteractiveViewer(
                    transformationController: transformationController,
                    minScale: 1,
                    maxScale: 5,
                    child: ProgressivePhotoImage(
                      photo: photo,
                      kind: MediaAssetKind.preview,
                      loader: mediaAssetLoader,
                      coordinator: mediaAssetCoordinator,
                      deviceNamespace: deviceNamespace,
                      allowNetworkFallback: allowNetworkFallback,
                      fallbackToThumbnail: true,
                      fit: BoxFit.cover,
                      legacyCacheVariant: 'comparison-preview',
                      missingBuilder: (_) => const ColoredBox(
                        color: Color(0xFF151917),
                        child: Center(
                          child: Icon(Icons.photo_outlined, size: 40, color: TaskUi.darkInk2),
                        ),
                      ),
                      placeholderBuilder: (_) => const ColoredBox(
                        color: Color(0xFF151917),
                        child: Center(
                          child: Icon(Icons.photo_outlined, size: 40, color: TaskUi.darkInk2),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: rank == 0 ? const Color(0xFF7EE0A3) : const Color(0xB80D0F0E),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        child: Text(
                          '推荐 ${rank + 1}',
                          style: TextStyle(
                            color: rank == 0 ? const Color(0xFF0D2B18) : TaskUi.darkInk,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (selected)
                    const Positioned(
                      right: 10,
                      top: 10,
                      child: CircleAvatar(
                        radius: 13,
                        backgroundColor: Color(0xFF1F6E40),
                        child: Icon(Icons.check_rounded, color: Colors.white, size: 17),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: const Color(0xFF161A18),
              border: Border.all(color: selected ? const Color(0x4D7EE0A3) : const Color(0x1AFFFFFF)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final score = Text(
                      currentScore?.toStringAsFixed(1) ?? '—',
                      style: TextStyle(
                        fontSize: constraints.maxWidth < 110 ? 22 : 26,
                        fontWeight: FontWeight.w800,
                        color: selected ? const Color(0xFF8AD4A4) : TaskUi.darkInk,
                      ),
                    );
                    if (constraints.maxWidth < 110) return score;
                    return Row(
                      children: [
                        score,
                        const Spacer(),
                        Flexible(
                          child: Text(
                            _qualityLabel(photo.clarityState, reasons, compact: constraints.maxWidth < 140),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: TaskUi.darkInk2, fontSize: constraints.maxWidth < 140 ? 12 : 13.5),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const Divider(height: 16, color: Color(0x1AFFFFFF)),
                if (photo.rating?.eyeScore != null) _Metric(icon: Icons.remove_red_eye_outlined, label: '鸟眼', value: photo.rating!.eyeScore!),
                if (photo.rating?.compositionScore != null) _Metric(icon: Icons.crop_free_rounded, label: '画面安排', value: photo.rating!.compositionScore!),
                if (saving) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(minHeight: 2, color: Color(0xFF7EE0A3))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _qualityLabel(ClarityState clarity, List<String> reasons, {required bool compact}) {
  if (clarity == ClarityState.blurred || clarity == ClarityState.average) {
    return compact ? '轻微模糊' : '轻微运动模糊';
  }
  if (reasons.isEmpty) return '暂无照片质量说明';
  return reasons.first == '鸟眼清晰' ? '眼部清晰' : reasons.first;
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final double value;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: const Color(0xFF1F2B23),
            child: Icon(icon, size: 15, color: const Color(0xFF8AD4A4)),
          ),
          const SizedBox(width: 6),
          if (constraints.maxWidth >= 110)
            Expanded(
              child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, color: TaskUi.darkInk2)),
            )
          else
            const Spacer(),
          Text(
            value.toStringAsFixed(1),
            style: const TextStyle(color: Color(0xFF8AD4A4), fontWeight: FontWeight.w700),
          ),
        ],
      ),
    ),
  );
}
