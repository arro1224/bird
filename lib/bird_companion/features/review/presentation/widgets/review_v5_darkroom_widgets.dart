import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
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
    required this.currentIndex,
    required this.swipeCount,
    required this.memberLookup,
    required this.keepOverrides,
    required this.media,
    required this.onSelectId,
  });

  final List<String> sequence;
  final int currentIndex;
  final int swipeCount;
  final Map<String, PhotoSummary> memberLookup;
  final Map<String, KeepState> keepOverrides;
  final ReviewMediaContext media;
  final ValueChanged<String> onSelectId;

  @override
  Widget build(BuildContext context) {
    if (sequence.length <= 1) return const SizedBox.shrink();
    const maxVisible = 6;
    final start = sequence.length <= maxVisible
        ? 0
        : (currentIndex - 2).clamp(0, sequence.length - maxVisible);
    final end = (start + maxVisible).clamp(0, sequence.length);
    final window = sequence.sublist(start, end);
    final note = swipeCount < 2
        ? '同组 ${sequence.length} 张 · 左右滑切换'
        : '同组 ${sequence.length} 张';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                for (var i = 0; i < window.length; i++) ...[
                  if (i > 0) const SizedBox(width: 5),
                  Expanded(
                    child: _FilmstripCell(
                      fileId: window[i],
                      index: start + i,
                      active: start + i == currentIndex,
                      recommended: start + i == 0,
                      summary: memberLookup[window[i]],
                      keepState: keepOverrides[window[i]] ??
                          _keepFromSummary(memberLookup[window[i]]),
                      media: media,
                      onTap: () => onSelectId(window[i]),
                    ),
                  ),
                ],
              ],
            ),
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
    required this.index,
    required this.active,
    required this.recommended,
    required this.summary,
    required this.keepState,
    required this.media,
    required this.onTap,
  });

  final String fileId;
  final int index;
  final bool active;
  final bool recommended;
  final PhotoSummary? summary;
  final KeepState? keepState;
  final ReviewMediaContext media;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badge = switch (keepState) {
      KeepState.keep || KeepState.featured => ('留', AppColors.brand, AppColors.cream),
      KeepState.discard => ('弃', AppColors.paperStrong, AppColors.ink),
      _ => null,
    };
    return Semantics(
      button: true,
      selected: active,
      label: '第 ${index + 1} 张',
      child: GestureDetector(
        key: Key('photo-detail-strip-$fileId'),
        onTap: onTap,
        child: Opacity(
          opacity: active ? 1 : 0.66,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.brandLight,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: active ? AppColors.brand : AppColors.outline,
                width: active ? 2 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (summary != null)
                  ProgressivePhotoImage(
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
                else
                  _indexStub(index),
                if (recommended)
                  Positioned(
                    left: 3,
                    top: 3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppColors.brandLight,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: const Text(
                        '荐',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.brandDark,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                if (badge != null)
                  Positioned(
                    right: 3,
                    bottom: 3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: badge.$2,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        badge.$1,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: badge.$3,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
              ],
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
                    Text('改鸟种'),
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
                    subjectCount > 1
                        ? '画面含 $subjectCount 只鸟 · 逐只改鸟种'
                        : '逐只改鸟种',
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
              key: const Key('photo-detail-action-discard'),
              label: '弃用',
              decision: KeepState.discard,
              onPressed: onDiscard,
            ),
          ),
          Expanded(
            child: _decisionButton(
              key: const Key('photo-detail-action-pending'),
              label: '待定',
              decision: KeepState.pending,
              onPressed: onPending,
            ),
          ),
          Expanded(
            child: _decisionButton(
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

  Widget _decisionButton({
    required Key key,
    required String label,
    required KeepState decision,
    required VoidCallback onPressed,
  }) {
    const discardRed = Color(0xFFA63427);
    const pendingInk = Color(0xFF634311);
    final selected = keepState == decision || (decision.isRetained && keepState.isRetained);
    final (background, foreground, border) = switch (decision) {
      KeepState.discard => (
        selected ? discardRed : AppColors.paperStrong,
        selected ? AppColors.cream : discardRed,
        discardRed,
      ),
      KeepState.pending => (AppColors.amberLight, pendingInk, AppColors.amber),
      KeepState.keep || KeepState.featured => (
        selected ? AppColors.brand : AppColors.paperStrong,
        selected ? AppColors.cream : AppColors.brand,
        AppColors.brand,
      ),
    };
    return Semantics(
      selected: selected,
      child: FilledButton(
        key: key,
        onPressed: saving ? null : onPressed,
        style: FilledButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(0, 52),
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: selected ? AppColors.brandLight : AppColors.mist,
          disabledForegroundColor: AppColors.inkMuted,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          side: BorderSide(color: saving ? AppColors.outline : border, width: selected ? 2 : 1.25),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}

KeepState? _keepFromSummary(PhotoSummary? summary) {
  final raw = summary?.keepState;
  if (raw == null || raw.isEmpty) return null;
  return KeepStateWireValue.fromWire(raw);
}
