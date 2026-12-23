import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';

/// V5 屏 3 筛选桶：拿不准 / 推荐 / 全部。
enum GroupReviewBucket { uncertain, recommended, all }

/// 判定单个连拍组属于「拿不准」还是「推荐」（互斥分桶）。
GroupReviewBucket classifyBirdGroupBucket(BirdGroup group) {
  final hasUncertain = group.members.any(
    (m) => m.needsRecognitionReview || (m.recognition?.isLowConfidence == true),
  );
  if (hasUncertain) return GroupReviewBucket.uncertain;
  final hasRecommended = group.members.any((m) => m.isRecommended || m.isRecognized);
  if (hasRecommended) return GroupReviewBucket.recommended;
  return GroupReviewBucket.uncertain;
}

/// 统计所有组中已人工确认保留（keep / featured）的照片去重张数。
int countConfirmedPhotosInGroups(List<BirdGroup> groups) {
  final keptIds = <String>{};
  for (final group in groups) {
    for (final m in group.members) {
      if (m.keepState == 'keep' || m.keepState == 'featured') {
        keptIds.add(m.id);
      }
    }
  }
  return keptIds.length;
}

/// V5 屏 3 三栏细线 Tab（拿不准 / 推荐 / 全部，底部 2.5px 深林绿指示条）。
class GroupReviewV5TabsLine extends StatelessWidget {
  const GroupReviewV5TabsLine({
    super.key,
    required this.active,
    required this.uncertainCount,
    required this.recommendedCount,
    required this.allCount,
    required this.onSelect,
  });

  final GroupReviewBucket active;
  final int uncertainCount;
  final int recommendedCount;
  final int allCount;
  final ValueChanged<GroupReviewBucket> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('group-review-v5-tabs'),
    decoration: const BoxDecoration(
      color: TaskUi.canvas,
      border: Border(bottom: BorderSide(color: TaskUi.sep, width: 1)),
    ),
    child: Row(
      children: [
        _tab(GroupReviewBucket.uncertain, '待确认 $uncertainCount 组'),
        _tab(GroupReviewBucket.recommended, '推荐 $recommendedCount 组'),
        _tab(GroupReviewBucket.all, '全部 $allCount 组'),
      ],
    ),
  );

  Widget _tab(GroupReviewBucket bucket, String label) {
    final isActive = active == bucket;
    return Expanded(
      child: InkWell(
        key: Key('group-review-tab-${bucket.name}'),
        onTap: () => onSelect(bucket),
        child: Container(
          constraints: const BoxConstraints(minHeight: TaskUi.minTouch),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isActive ? TaskUi.brand : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18.5,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
              color: isActive ? TaskUi.ink : TaskUi.ink3,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

/// V5 屏 3 柔灰规则细带（配额档位 / 无连拍降级单张说明）。
class GroupReviewV5RuleStrip extends StatelessWidget {
  const GroupReviewV5RuleStrip({
    super.key,
    required this.text,
    this.showQuotaButton = true,
    this.onOpenQuota,
  });

  final String text;
  final bool showQuotaButton;
  final VoidCallback? onOpenQuota;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('group-review-v5-rule-strip'),
    constraints: const BoxConstraints(minHeight: TaskUi.minTouch),
    padding: const EdgeInsets.symmetric(horizontal: TaskUi.gutter),
    decoration: const BoxDecoration(
      color: TaskUi.band,
      border: Border(bottom: BorderSide(color: TaskUi.sep, width: 1)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 17, color: TaskUi.ink2),
          ),
        ),
        if (showQuotaButton && onOpenQuota != null)
          TextButton(
            key: const Key('group-review-v5-quota-btn'),
            onPressed: onOpenQuota,
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.brandInk,
              minimumSize: const Size(0, TaskUi.minTouch),
              padding: const EdgeInsets.only(left: 10, right: 2),
              textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('留多少'),
                SizedBox(width: 2),
                Icon(Icons.keyboard_arrow_down_rounded, size: 18),
              ],
            ),
          ),
      ],
    ),
  );
}

/// V5 屏 3 单条连拍组平铺行（104×76 4:3 横幅图 + 鸟种/张数时间 + 对焦/待定证据 + 状态/进组对比 + 132px 缩进细线）。
class GroupReviewV5BurstRow extends StatelessWidget {
  const GroupReviewV5BurstRow({
    super.key,
    required this.group,
    required this.media,
    required this.quickMode,
    required this.busy,
    required this.showDivider,
    required this.onOpenGroup,
    this.onQuickKeep,
  });

  final BirdGroup group;
  final ReviewMediaContext media;
  final bool quickMode;
  final bool busy;
  final bool showDivider;
  final VoidCallback onOpenGroup;
  final VoidCallback? onQuickKeep;

  @override
  Widget build(BuildContext context) {
    final cover = _coverPhoto(group);
    final species = _groupSpeciesName(group, cover);
    final frameCount = group.memberFileIds.isNotEmpty ? group.memberFileIds.length : group.members.length;
    final timeText = _formatGroupTime(group, cover);
    final countMeta = timeText == null ? '$frameCount 张' : '$frameCount 张 · $timeText';
    final isUncertain = classifyBirdGroupBucket(group) == GroupReviewBucket.uncertain;
    final evidence = _groupEvidenceText(group, isUncertain: isUncertain);
    final (statusLabel, statusColor) = _groupDecisionStatus(group);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TaskUi.gutter, vertical: 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: InkWell(
                  key: Key('group-review-row-${group.id}'),
                  onTap: onOpenGroup,
                  borderRadius: BorderRadius.circular(8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 104,
                          height: 76,
                          child: cover != null
                              ? ProgressivePhotoImage(
                                  photo: cover,
                                  kind: MediaAssetKind.thumbnail,
                                  loader: media.loader,
                                  coordinator: media.coordinator,
                                  deviceNamespace: media.deviceNamespace,
                                  allowNetworkFallback: media.allowNetworkFallback,
                                  fit: BoxFit.cover,
                                  legacyCacheVariant: 'group-v5-thumb',
                                  placeholderBuilder: (_) => Container(color: TaskUi.band),
                                  failureBuilder: (_, _, _) => Container(
                                    color: TaskUi.band,
                                    alignment: Alignment.center,
                                    child: const Icon(Icons.photo_outlined, size: 22, color: TaskUi.ink3),
                                  ),
                                )
                              : Container(
                                  color: TaskUi.band,
                                  alignment: Alignment.center,
                                  child: const Icon(Icons.photo_outlined, size: 22, color: TaskUi.ink3),
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Expanded(
                                  child: Text(
                                    species,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w600,
                                      color: TaskUi.ink,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  countMeta,
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w400,
                                    color: TaskUi.ink2,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Icon(
                                  isUncertain ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
                                  size: 17,
                                  color: isUncertain ? TaskUi.amber : TaskUi.brandInk,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    evidence,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w500,
                                      color: isUncertain ? TaskUi.amber : TaskUi.brandInk,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    statusLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: statusColor == TaskUi.ink3 ? FontWeight.w400 : FontWeight.w500,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                                Text(
                                  quickMode ? '进组细看' : (frameCount > 1 ? '进组对比' : '进暗室看'),
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w500,
                                    color: TaskUi.brandInk,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                const Icon(Icons.chevron_right_rounded, size: 20, color: TaskUi.brandInk),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (quickMode && onQuickKeep != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  key: Key('group-review-quick-keep-${group.id}'),
                  onPressed: busy ? null : onQuickKeep,
                  style: TextButton.styleFrom(
                    foregroundColor: TaskUi.brandInk,
                    backgroundColor: TaskUi.brandSoft,
                    minimumSize: const Size(0, TaskUi.minTouch),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  child: const Text('留暂推'),
                ),
              ],
            ],
          ),
        ),
        if (showDivider)
          const Padding(
            padding: EdgeInsets.only(left: 132, right: TaskUi.gutter),
            child: Divider(height: 1, thickness: 1, color: TaskUi.sep),
          ),
      ],
    );
  }

  static PhotoSummary? _coverPhoto(BirdGroup group) {
    if (group.members.isEmpty) return null;
    final repId = group.rankOrder.isNotEmpty ? group.rankOrder.first : group.representativeFileId;
    return group.members.where((m) => m.id == repId).firstOrNull ?? group.members.first;
  }

  static String _groupSpeciesName(BirdGroup group, PhotoSummary? cover) {
    final name = cover?.displaySpecies?.trim();
    if (name != null && name.isNotEmpty && name != '未知鸟种') return name;
    for (final m in group.members) {
      final candidate = m.displaySpecies?.trim();
      if (candidate != null && candidate.isNotEmpty && candidate != '未知鸟种') return candidate;
    }
    return '待确认鸟种';
  }

  static String? _formatGroupTime(BirdGroup group, PhotoSummary? cover) {
    final dt = (group.capturedFrom ?? cover?.capturedAt)?.toLocal();
    if (dt == null) return null;
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  static String _groupEvidenceText(BirdGroup group, {required bool isUncertain}) {
    final sharpCount = group.members.where((m) => m.clarityState == ClarityState.clear).length;
    if (isUncertain) {
      final hasUnidentified = group.members.any((m) {
        final name = m.displaySpecies?.trim();
        return name == null || name.isEmpty || name == '未知鸟种';
      });
      if (hasUnidentified) return '鸟种未认出 · 需手动确认';
      final hasBlurry = group.members.any((m) => m.clarityState == ClarityState.blurred);
      final hasMultiCandidateLowConf = group.members.any(
        (m) => (m.recognition?.isLowConfidence ?? false) && (m.recognition?.candidates.length ?? 0) >= 2,
      );
      if (hasMultiCandidateLowConf && hasBlurry) return '鸟种拿不准 · 建议核对候选';
      if (hasBlurry) return '部分偏柔 · 放大看鸟眼';
      if (hasMultiCandidateLowConf) return '多候选鸟种 · 建议进组核对';
      if (sharpCount >= 2) return '$sharpCount 张都很清 · 进组挑最佳姿态';
      return '鸟种或主体拿不准 · 建议放大核对';
    }
    if (group.recommendationReasons.isNotEmpty) {
      final clean = group.recommendationReasons.first.trim();
      if (clean.isNotEmpty) return clean;
    }
    if (sharpCount > 0) return '画面清晰 · 推荐第 1 张';
    return '推荐暂推第 1 张';
  }

  static (String, Color) _groupDecisionStatus(BirdGroup group) {
    final kept = group.members.where((m) => m.keepState == 'keep' || m.keepState == 'featured').length;
    if (kept > 0) return ('已留 $kept 张', TaskUi.brandInk);
    final discarded = group.members.where((m) => m.keepState == 'discard').length;
    if (discarded > 0 && discarded == group.members.length) return ('已标不用', TaskUi.ink3);
    return ('未确认', TaskUi.ink3);
  }
}

/// V5 屏 3 底部固定操作栏（已确认张数 + 存进硬盘按钮，0 张时高对比禁用）。
class GroupReviewV5StickyBar extends StatelessWidget {
  const GroupReviewV5StickyBar({
    super.key,
    required this.confirmedCount,
    required this.onOpenCopy,
  });

  final int confirmedCount;
  final VoidCallback onOpenCopy;

  @override
  Widget build(BuildContext context) {
    final canCopy = confirmedCount > 0;
    return Container(
      key: const Key('group-review-v5-sticky-bar'),
      decoration: const BoxDecoration(
        color: TaskUi.canvas,
        border: Border(top: BorderSide(color: TaskUi.sep, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 10, TaskUi.gutter, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  canCopy ? '已确认 $confirmedCount 张' : '先挑照片再存盘',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w600,
                    color: canCopy ? TaskUi.ink : TaskUi.ink3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                key: const Key('group-review-v5-copy-btn'),
                onPressed: canCopy ? onOpenCopy : null,
                style: FilledButton.styleFrom(
                  backgroundColor: TaskUi.brand,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: TaskUi.disabledBg,
                  disabledForegroundColor: TaskUi.disabledInk,
                  minimumSize: const Size(128, 54),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
                  textStyle: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
                ),
                child: const Text('存进硬盘'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// V5 屏 3 配额设置抽屉（每组默认留几张：1 张 / 2 张 / 不限）。
Future<int?> showGroupQuotaV5Sheet(BuildContext context, {required int currentQuota}) => showModalBottomSheet<int>(
  context: context,
  isScrollControlled: true,
  backgroundColor: TaskUi.canvas,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (sheetContext) {
    const options = [
      (quota: 1, label: '每组默认留 1 张精选', sub: '最省硬盘空间，快选时留每组第 1 推荐'),
      (quota: 2, label: '每组默认留 2 张精选', sub: '姿态难分时保留前 2 张清晰照片'),
      (quota: 0, label: '不限张数，组内自行选', sub: '完全由你进暗室逐张定夺'),
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 4, TaskUi.gutter, 20),
        child: Column(
          key: const Key('group-review-v5-quota-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '设置每组默认留几张',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: TaskUi.ink),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1, thickness: 1, color: TaskUi.sep),
            for (final opt in options) ...[
              InkWell(
                key: Key('group-review-quota-${opt.quota}'),
                onTap: () => Navigator.of(sheetContext).pop(opt.quota),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              opt.label,
                              style: TextStyle(
                                fontSize: 18.5,
                                fontWeight: FontWeight.w600,
                                color: currentQuota == opt.quota ? TaskUi.brandInk : TaskUi.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(opt.sub, style: const TextStyle(fontSize: 16.5, color: TaskUi.ink2)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        currentQuota == opt.quota ? '当前' : '选择',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                          color: currentQuota == opt.quota ? TaskUi.brandInk : TaskUi.ink2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, thickness: 1, color: TaskUi.sep),
            ],
          ],
        ),
      ),
    );
  },
);
