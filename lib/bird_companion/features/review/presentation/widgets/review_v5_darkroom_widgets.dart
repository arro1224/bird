import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/photo_filmstrip.dart';
import 'package:flutter/material.dart';

/// Shows the photo cue and eye zoom controls over the preview.
class PhotoDetailStageControls extends StatelessWidget {
  const PhotoDetailStageControls({
    super.key,
    required this.cueText,
    required this.zoomed,
    required this.onToggleZoom,
  });

  final String cueText;
  final bool zoomed;
  final VoidCallback onToggleZoom;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 24, 14, 12),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [AppColors.paper.withValues(alpha: .92), AppColors.paper.withValues(alpha: 0)],
      ),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.paperStrong.withValues(alpha: .94),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              cueText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w500,
                color: AppColors.ink,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Material(
          color: zoomed ? AppColors.brand : AppColors.paperStrong,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: zoomed ? AppColors.brand : AppColors.outlineStrong,
              width: 1,
            ),
          ),
          child: InkWell(
            key: const Key('photo-detail-eye-zoom'),
            onTap: onToggleZoom,
            borderRadius: BorderRadius.circular(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      zoomed ? Icons.zoom_out_rounded : Icons.center_focus_strong_outlined,
                      size: 19,
                      color: zoomed ? AppColors.cream : AppColors.brand,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      zoomed ? '恢复全图' : '眼部放大',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: zoomed ? AppColors.cream : AppColors.brand,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// V5 屏 4 同组连拍缩略条 + 滑动收敛提示（滑满 2 次自动隐藏「左右滑切换」）。
class PhotoDetailV5Filmstrip extends StatelessWidget {
  const PhotoDetailV5Filmstrip({
    super.key,
    required this.sequence,
    this.thumbnailSize = 'medium',
    required this.currentIndex,
    required this.swipeCount,
    required this.memberLookup,
    required this.keepOverrides,
    required this.media,
    required this.onSelectId,
  });

  final List<String> sequence;
  final String thumbnailSize;
  final int currentIndex;
  final int swipeCount;
  final Map<String, PhotoSummary> memberLookup;
  final Map<String, KeepState> keepOverrides;
  final ReviewMediaContext media;
  final ValueChanged<String> onSelectId;

  @override
  Widget build(BuildContext context) {
    if (sequence.length <= 1) return const SizedBox.shrink();
    final group = memberLookup[sequence.first]?.groupId;
    final same = group != null && group.trim().isNotEmpty && sequence.every((id) => memberLookup[id]?.groupId == group);
    final note = '${same ? "同组" : "当前列表"} ${sequence.length} 张${swipeCount < 2 ? " · 左右滑切换" : ""}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PhotoFilmstrip(
            thumbnailSize: thumbnailSize,
            itemCount: sequence.length,
            currentIndex: currentIndex,
            itemBuilder: (context, index, height) {
              final id = sequence[index];
              return _FilmstripCell(
                fileId: id,
                index: index,
                height: height,
                active: index == currentIndex,
                recommended: memberLookup[id]?.isRecommended == true,
                summary: memberLookup[id],
                keepState: keepOverrides[id] ?? _keepFromSummary(memberLookup[id]),
                media: media,
                onTap: () => onSelectId(id),
              );
            },
          ),
          const SizedBox(height: 6),
          Text(
            note,
            key: const Key('photo-detail-filmstrip-note'),
            style: const TextStyle(
              fontSize: 16.5,
              color: AppColors.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilmstripCell extends StatelessWidget {
  const _FilmstripCell({
    required this.fileId,
    required this.height,
    required this.index,
    required this.active,
    required this.recommended,
    required this.summary,
    required this.keepState,
    required this.media,
    required this.onTap,
  });

  final String fileId;
  final double height;
  final int index;
  final bool active;
  final bool recommended;
  final PhotoSummary? summary;
  final KeepState? keepState;
  final ReviewMediaContext media;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: '第 ${index + 1} 张',
      child: GestureDetector(
        key: Key('photo-detail-strip-$fileId'),
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Center(
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: PhotoFilmstripFrame(
              active: active,
              recommended: recommended,
              keepState: keepState,
              child: summary != null
                  ? ProgressivePhotoImage(
                      photo: summary!,
                      kind: MediaAssetKind.thumbnail,
                      loader: media.loader,
                      coordinator: media.coordinator,
                      deviceNamespace: media.deviceNamespace,
                      allowNetworkFallback: media.allowNetworkFallback,
                      fit: BoxFit.cover,
                      cacheWidth: 160,
                      cacheHeight: 120,
                      missingBuilder: (_) => _indexStub(index),
                      placeholderBuilder: (_) => _indexStub(index),
                    )
                  : _indexStub(index),
            ),
          ),
        ),
      ),
    );
  }

  Widget _indexStub(int index) => Center(
    child: Text(
      '${index + 1}',
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.inkMuted,
      ),
    ),
  );
}

class PhotoDetailSpeciesRows extends StatelessWidget {
  const PhotoDetailSpeciesRows({
    super.key,
    required this.species,
    required this.sourceLabel,
    required this.hasManual,
    required this.alternate,
    required this.subjectCount,
    required this.onEditSpecies,
    required this.onQuickSwap,
    required this.onPerBirdEntry,
  });

  final String species;
  final String sourceLabel;
  final bool hasManual;
  final SpeciesCandidate? alternate;
  final int subjectCount;
  final VoidCallback? onEditSpecies;
  final ValueChanged<SpeciesCandidate>? onQuickSwap;
  final VoidCallback? onPerBirdEntry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.outline)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(
                      species,
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                        height: 1.15,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        sourceLabel,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w400,
                          color: hasManual ? AppColors.brand : AppColors.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                key: const Key('photo-detail-change-species'),
                onPressed: onEditSpecies,
                icon: const Icon(Icons.edit_outlined, size: 19),
                label: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('改鸟名'),
                    SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 21),
                  ],
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.brand,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
        if (!hasManual && alternate != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '也可能是',
                    style: TextStyle(fontSize: 16.5, color: AppColors.inkMuted),
                  ),
                ),
                TextButton(
                  key: const Key('photo-detail-quick-swap-species'),
                  onPressed: onQuickSwap == null ? null : () => onQuickSwap!(alternate!),
                  style: TextButton.styleFrom(
                    backgroundColor: AppColors.brandLight,
                    foregroundColor: AppColors.brand,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500),
                  ),
                  child: Text('换${alternate!.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
        InkWell(
          key: const Key('photo-detail-per-bird-entry'),
          onTap: onPerBirdEntry,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.outline)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    subjectCount > 1 ? '画面含 $subjectCount 只鸟 · 逐只改鸟种' : '逐只改鸟种',
                    style: const TextStyle(fontSize: 17.5, color: AppColors.inkMuted),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 21, color: AppColors.brand),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class PhotoDetailDecisionBar extends StatelessWidget {
  const PhotoDetailDecisionBar({
    super.key,
    required this.saving,
    required this.keepState,
    required this.onDiscard,
    required this.onPending,
    required this.onKeep,
  });

  final bool saving;
  final KeepState keepState;
  final VoidCallback onDiscard;
  final VoidCallback onPending;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: AppColors.paperStrong,
    elevation: 0,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: const BorderSide(color: AppColors.outline),
    ),
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        spacing: 6,
        children: [
          Expanded(
            child: _decisionButton(
              context,
              key: const Key('photo-detail-action-discard'),
              label: '不选',
              decision: KeepState.discard,
              onPressed: onDiscard,
            ),
          ),
          Expanded(
            child: _decisionButton(
              context,
              key: const Key('photo-detail-action-pending'),
              label: '待定',
              decision: KeepState.pending,
              onPressed: onPending,
            ),
          ),
          Expanded(
            child: _decisionButton(
              context,
              key: const Key('photo-detail-action-keep'),
              label: '保留',
              decision: KeepState.keep,
              onPressed: onKeep,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _decisionButton(
    BuildContext context, {
    required Key key,
    required String label,
    required KeepState decision,
    required VoidCallback onPressed,
  }) {
    final selected = keepState == decision || (decision.isRetained && keepState.isRetained);
    return Semantics(
      selected: selected,
      child: FilledButton(
        key: key,
        onPressed: saving ? null : onPressed,
        style: FilledButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(0, 52),
          backgroundColor: AppColors.brandLight,
          foregroundColor: Colors.black,
          disabledBackgroundColor: AppColors.brandLight,
          disabledForegroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          side: BorderSide(color: AppColors.brandMid, width: selected ? 2.5 : 1.25),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (MediaQuery.textScalerOf(context).scale(16) < 20 && MediaQuery.sizeOf(context).width >= 355) ...[
              Icon(
                decision == KeepState.keep
                    ? Icons.check_rounded
                    : decision == KeepState.pending
                    ? Icons.schedule
                    : Icons.close,
                size: 18,
              ),
              const SizedBox(width: 5),
            ],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      ),
    );
  }
}

KeepState? _keepFromSummary(PhotoSummary? summary) {
  final raw = summary?.keepState;
  if (raw == null || raw.isEmpty) return null;
  return KeepStateWireValue.fromWire(raw);
}
