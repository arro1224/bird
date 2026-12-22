import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';

/// V5 屏 4 暗室底部 HUD：左下焦点/清晰度提示 + 右下「眼部放大 / 恢复全图」。
class PhotoDetailV5DarkHud extends StatelessWidget {
  const PhotoDetailV5DarkHud({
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
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [Color(0xDC0D0F0E), Color(0x000D0F0E)],
      ),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xA30D0F0E),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              cueText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w500,
                color: Color(0xFFEBF5EE),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Material(
          color: zoomed ? const Color(0xD91F6E40) : const Color(0xAD0D0F0E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: zoomed ? const Color(0xFF7EE0A3) : const Color(0x38FFFFFF),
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
                      color: Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      zoomed ? '恢复全图' : '眼部放大',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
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
    this.prefixLabel = '同组',
    this.batchTotalCount,
    this.onOpenAll,
  });

  final List<String> sequence;
  final int currentIndex;
  final int swipeCount;
  final Map<String, PhotoSummary> memberLookup;
  final Map<String, KeepState> keepOverrides;
  final ReviewMediaContext media;
  final ValueChanged<String> onSelectId;
  final String prefixLabel;
  final int? batchTotalCount;
  final VoidCallback? onOpenAll;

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
        ? '$prefixLabel ${sequence.length} 张 · 左右滑切换'
        : '$prefixLabel ${sequence.length} 张';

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
          Row(
            children: [
              Expanded(
                child: Text(
                  note,
                  key: const Key('photo-detail-filmstrip-note'),
                  style: const TextStyle(
                    fontSize: 16,
                    color: TaskUi.darkInk2,
                  ),
                ),
              ),
              if (onOpenAll != null)
                TextButton(
                  key: const Key('photo-detail-view-all-batch'),
                  onPressed: onOpenAll,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF8AD4A4),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                  ),
                  child: Text(
                    batchTotalCount != null && batchTotalCount! > sequence.length
                        ? '查看全部 $batchTotalCount 张'
                        : '查看全部照片',
                  ),
                ),
            ],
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
      KeepState.keep || KeepState.featured => ('留', const Color(0xFF1F6E40), Colors.white),
      KeepState.discard => ('弃', const Color(0xFF4A2323), const Color(0xFFF6AEA3)),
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
              color: const Color(0xFF171B19),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: active ? Colors.white : const Color(0x26FFFFFF),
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
                    failureBuilder: (_, _, _) => _indexStub(index),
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
                        color: const Color(0xFF7EE0A3),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: const Text(
                        '荐',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0D2B18),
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
        color: TaskUi.darkInk2,
      ),
    ),
  );
}

/// V5 屏 4 暗室鸟种细线行 + 多鸟逐只改入口行。
class PhotoDetailV5DarkSpeciesRows extends StatelessWidget {
  const PhotoDetailV5DarkSpeciesRows({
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
            border: Border(top: BorderSide(color: Color(0x1AFFFFFF), width: 1)),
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
                        color: TaskUi.darkInk,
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
                          color: hasManual ? const Color(0xFF8AD4A4) : TaskUi.darkInk2,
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
                    Text('修改鸟名'),
                    SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 21),
                  ],
                ),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF8AD4A4),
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
                    style: TextStyle(fontSize: 16.5, color: TaskUi.darkInk2),
                  ),
                ),
                TextButton(
                  key: const Key('photo-detail-quick-swap-species'),
                  onPressed: onQuickSwap == null ? null : () => onQuickSwap!(alternate!),
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFF1A2820),
                    foregroundColor: const Color(0xFF8AD4A4),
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
              border: Border(top: BorderSide(color: Color(0x1AFFFFFF), width: 1)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    subjectCount > 1
                        ? '画面含 $subjectCount 只鸟 · 逐只改鸟种'
                        : '逐只改鸟种',
                    style: const TextStyle(fontSize: 17.5, color: TaskUi.darkInk2),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 21, color: TaskUi.darkInk2),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// V5 屏 4 暗室底部三阶判定台：明确「保留整张照片 · 仅做标记，不删原片」+ 不选 / 稍后再看 / 留这张。
/// 去掉容易让中老年摄影师误以为会删除原片的红色底色，用图标 + 文字 + 对比度表达状态（R12）。
class PhotoDetailV5DarkDock extends StatelessWidget {
  const PhotoDetailV5DarkDock({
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
  Widget build(BuildContext context) {
    final compactLargeText = MediaQuery.textScalerOf(context).scale(1) >= 1.35 &&
        MediaQuery.sizeOf(context).width < 390;
    final discardSelected = keepState == KeepState.discard;
    final pendingSelected = keepState == KeepState.pending;
    final keepSelected = keepState == KeepState.keep || keepState == KeepState.featured;
    final discard = _darkDockButton(
      key: const Key('photo-detail-action-discard'),
      label: '不选',
      icon: discardSelected ? Icons.block_rounded : null,
      bg: discardSelected ? const Color(0xFF2D312F) : const Color(0xFF1B1F1D),
      fg: discardSelected ? const Color(0xFFE6ECE8) : const Color(0xFFB5BEB8),
      selected: discardSelected,
      weight: FontWeight.w600,
      onPressed: saving ? null : onDiscard,
    );
    final defer = _darkDockButton(
      key: const Key('photo-detail-action-pending'),
      label: '稍后再看',
      icon: pendingSelected ? Icons.schedule_rounded : null,
      bg: pendingSelected ? const Color(0xFF252B28) : const Color(0xFF171B19),
      fg: pendingSelected ? const Color(0xFFE6ECE8) : const Color(0xFFBDC6C0),
      selected: pendingSelected,
      weight: FontWeight.w500,
      onPressed: saving ? null : onPending,
    );
    final keep = _darkDockButton(
      key: const Key('photo-detail-action-keep'),
      label: '留这张',
      icon: keepSelected ? Icons.check_rounded : null,
      bg: keepSelected ? const Color(0xFF28844E) : const Color(0xFF1F6E40),
      fg: Colors.white,
      selected: keepSelected,
      weight: FontWeight.w600,
      onPressed: saving ? null : onKeep,
    );

    return Container(
      key: const Key('photo-detail-pinned-dock'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: const BoxDecoration(
        color: TaskUi.darkBg,
        border: Border(top: BorderSide(color: Color(0x1FFFFFFF), width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                '保留整张照片 · 仅做标记，不会删除相机卡原片',
                key: Key('photo-detail-dock-scope-note'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: TaskUi.darkInk2, height: 1.3),
              ),
            ),
            if (compactLargeText) ...[
              keep,
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: discard),
                  const SizedBox(width: 8),
                  Expanded(child: defer),
                ],
              ),
            ] else
              Row(
                children: [
                  Expanded(flex: 92, child: discard),
                  const SizedBox(width: 8),
                  Expanded(flex: 108, child: defer),
                  const SizedBox(width: 8),
                  Expanded(flex: 124, child: keep),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

Widget _darkDockButton({
  required Key key,
  required String label,
  IconData? icon,
  required Color bg,
  required Color fg,
  required bool selected,
  required FontWeight weight,
  required VoidCallback? onPressed,
}) => SizedBox(
  height: 54,
  child: FilledButton(
    key: key,
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      elevation: 0,
      backgroundColor: bg,
      foregroundColor: fg,
      disabledBackgroundColor: bg.withValues(alpha: .5),
      disabledForegroundColor: fg.withValues(alpha: .5),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: selected
            ? BorderSide(color: fg.withValues(alpha: .65), width: 1.4)
            : const BorderSide(color: Color(0x26FFFFFF), width: 1),
      ),
      textStyle: TextStyle(fontSize: 18, fontWeight: weight),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
  ),
);

KeepState? _keepFromSummary(PhotoSummary? summary) {
  final raw = summary?.keepState;
  if (raw == null || raw.isEmpty) return null;
  return KeepStateWireValue.fromWire(raw);
}
