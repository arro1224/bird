import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/copy_v4b_api_helpers.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_home_sections.dart';
import 'package:flutter/material.dart';

/// V5 屏 1：顶部柔灰 K7 实物展台（无卡片套壳，状态图标+文字+颜色，单处盾牌安全锚点）。
class TaskV5OfflineShowcase extends StatelessWidget {
  const TaskV5OfflineShowcase({
    super.key,
    required this.reconnecting,
    required this.hasCachedTasks,
    this.onReconnect,
  });

  final bool reconnecting;
  final bool hasCachedTasks;
  final VoidCallback? onReconnect;

  @override
  Widget build(BuildContext context) {
    final statusColor = reconnecting ? TaskUi.brandInk : TaskUi.amber;
    return Container(
      key: const Key('task-v5-offline-showcase'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 12, TaskUi.gutter, 20),
      decoration: const BoxDecoration(
        color: TaskUi.band,
        border: Border(bottom: BorderSide(color: TaskUi.sep, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: SizedBox(
              height: 92,
              child: Image.asset(
                'assets/bird_companion/connection/k7_front.png',
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.router_outlined,
                  size: 56,
                  color: TaskUi.ink2,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                reconnecting ? Icons.sync_rounded : Icons.remove_circle_outline_rounded,
                size: 16,
                color: statusColor,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  reconnecting ? '正在连接拍鸟盒子 K7' : '拍鸟盒子 K7 未连接',
                  key: const Key('task-connection-chip'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            reconnecting ? '正在握手并读取卡槽' : '打开盒子后连接',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: TaskUi.ink,
              height: 1.25,
              letterSpacing: -0.2,
            ),
          ),
          if (reconnecting) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: const LinearProgressIndicator(
                minHeight: 5,
                backgroundColor: TaskUi.sep,
                color: TaskUi.brand,
              ),
            ),
          ],
          if (onReconnect != null) ...[
            const SizedBox(height: 18),
            TaskV4bPrimaryButton(
              key: const Key('task-reconnect-button'),
              label: reconnecting ? '重新连接' : '连接盒子',
              onPressed: onReconnect,
            ),
          ],
        ],
      ),
    );
  }
}

/// V5 屏 2：待挑片主体（纯白通栏 + 1+3 真图画廊 + 开放双栏分账 + 唯一主操作）。
class TaskV5NeedsReviewBody extends StatelessWidget {
  const TaskV5NeedsReviewBody({
    super.key,
    this.task,
    this.activeBatch,
    required this.pendingCount,
    required this.previewPhotos,
    this.onOpenReview,
    this.onOpenRecommended,
    this.onOpenPreviewPhoto,
    this.onCopyAllDirectly,
    this.liveSlotBuilder,
  });

  final TaskSummary? task;
  final BatchSummary? activeBatch;
  final int pendingCount;
  final List<PhotoSummary> previewPhotos;
  final VoidCallback? onOpenReview;
  final VoidCallback? onOpenRecommended;
  final ValueChanged<PhotoSummary>? onOpenPreviewPhoto;
  final VoidCallback? onCopyAllDirectly;
  final Widget Function(BuildContext context, Widget fallback)? liveSlotBuilder;

  @override
  Widget build(BuildContext context) {
    final batchName = (activeBatch?.name.trim().isNotEmpty == true)
        ? activeBatch!.name.trim()
        : (task?.sourceBatch?.trim().isNotEmpty == true ? task!.sourceBatch!.trim() : '当前拍摄批次');
    final total = activeBatch != null && activeBatch!.totalFiles > 0
        ? activeBatch!.totalFiles
        : ((task?.total ?? 0) > 0 ? task!.total : (task?.processed ?? 0));
    final recommended = activeBatch?.recognizedCount ??
        task?.reviewedCount ??
        (total > pendingCount ? total - pendingCount : 0);
    final metaParts = <String>[
      if (activeBatch != null) '${activeBatch!.createdAt.toLocal().month}月${activeBatch!.createdAt.toLocal().day}日',
      if ((activeBatch?.burstGroupCount ?? 0) > 0) '${formatTaskCount(activeBatch!.burstGroupCount)} 组连拍',
      if (total > 0) '共 ${formatTaskCount(total)} 张',
    ];
    final speciesNames = _extractSpeciesLine(previewPhotos);
    final buttonKey = task != null ? Key('task-need-${task!.id}') : const Key('task-need-active-batch');

    return Padding(
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 12, TaskUi.gutter, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  batchName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w700,
                    color: TaskUi.ink,
                    height: 1.22,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.error_outline_rounded, size: 18, color: TaskUi.amber),
              const SizedBox(width: 4),
              const Text(
                '待你挑片',
                style: TextStyle(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w500,
                  color: TaskUi.amber,
                ),
              ),
            ],
          ),
          if (metaParts.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              metaParts.join(' · '),
              style: const TextStyle(
                fontSize: 17,
                color: TaskUi.ink2,
                height: 1.35,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (liveSlotBuilder != null) ...[
            const SizedBox(height: 10),
            liveSlotBuilder!(
              context,
              _buildPhotoFallback(total, speciesNames),
            ),
          ] else if (previewPhotos.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildPhotoFallback(total, speciesNames),
          ],
          const SizedBox(height: 12),
          // 开放双栏分账（去小字解释，主数字与分类名大幅放大；细则收进帮助）
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: TaskUi.sep, width: 1),
                bottom: BorderSide(color: TaskUi.sep, width: 1),
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.only(left: 12),
                      decoration: const BoxDecoration(
                        border: Border(left: BorderSide(color: Color(0xFFC77614), width: 3.5)),
                      ),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.end,
                        spacing: 6,
                        children: [
                          Text(
                            '${formatTaskCount(pendingCount)} 张',
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              color: TaskUi.amber,
                              height: 1.05,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.only(bottom: 4),
                            child: Text(
                              '拿不准',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w500,
                                color: TaskUi.amber,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 36,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    color: TaskUi.sep,
                  ),
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.end,
                      spacing: 6,
                      children: [
                        Text(
                          '${formatTaskCount(recommended > 0 ? recommended : total)} 张',
                          style: const TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w700,
                            color: TaskUi.ink,
                            height: 1.05,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            recommended > 0 ? '推荐精选' : '已整理',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w500,
                              color: TaskUi.ink2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          TaskV4bPrimaryButton(
            key: buttonKey,
            label: '挑这 ${formatTaskCount(pendingCount)} 张',
            onPressed: onOpenReview,
          ),
          if (recommended > 0 && onOpenRecommended != null)
            InkWell(
              key: const Key('task-v5-open-recommended'),
              onTap: onOpenRecommended,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '先看 ${formatTaskCount(recommended)} 张推荐精选',
                          style: const TextStyle(
                            fontSize: 18.5,
                            fontWeight: FontWeight.w500,
                            color: TaskUi.brandInk,
                          ),
                        ),
                      ),
                      const Text(
                        '查看',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          color: TaskUi.brandInk,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(Icons.chevron_right_rounded, size: 21, color: TaskUi.brandInk),
                    ],
                  ),
                ),
              ),
            )
          else if (onCopyAllDirectly != null)
            InkWell(
              key: const Key('task-v4b-skip-review-copy-all'),
              onTap: onCopyAllDirectly,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '跳过挑片，直接全存',
                          style: TextStyle(
                            fontSize: 18.5,
                            fontWeight: FontWeight.w500,
                            color: TaskUi.brandInk,
                          ),
                        ),
                      ),
                      Text(
                        '去存盘',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          color: TaskUi.brandInk,
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 21, color: TaskUi.brandInk),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPhotoFallback(int total, String? speciesNames) {
    if (previewPhotos.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TaskV5PhotoMosaic(
          photos: previewPhotos,
          totalCount: total > 0 ? total : null,
          onTapPhoto: onOpenPreviewPhoto ?? (onOpenReview == null ? null : (_) => onOpenReview!()),
          onTapMore: onOpenReview,
        ),
        if (speciesNames != null) ...[
          const SizedBox(height: 8),
          GestureDetector(
            onTap: onOpenReview,
            child: Text(
              speciesNames,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, color: TaskUi.ink2, height: 1.35),
            ),
          ),
        ],
      ],
    );
  }

  static String? _extractSpeciesLine(List<PhotoSummary> photos) {
    final counts = <String, int>{};
    for (final photo in photos) {
      final name = photo.displaySpecies?.trim();
      if (name != null && name.isNotEmpty && name != '未知鸟种') {
        counts[name] = (counts[name] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return null;
    return counts.keys.take(4).join(' · ');
  }
}

/// V5 格式化默认目标盘状态摘要（B2 口径：`available_bytes == null` 绝不写 0 MB 或「未知」）。
String? formatV5StorageTelemetry(DefaultTargetStorage? storage) {
  if (storage == null) return null;
  if (!storage.online) return '${storage.label} 未连接';
  if (storage.availableBytes != null) {
    return '${storage.label} 剩 ${formatV4bStorageBytes(storage.availableBytes!)}';
  }
  return '${storage.label} 已就绪';
}

String formatTaskCount(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}
