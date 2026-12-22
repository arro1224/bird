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
    this.previewFocusBoxes = const {},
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
  final Map<String, SubjectBox> previewFocusBoxes;
  final VoidCallback? onOpenReview;
  final VoidCallback? onOpenRecommended;
  final ValueChanged<PhotoSummary>? onOpenPreviewPhoto;
  final VoidCallback? onCopyAllDirectly;
  final Widget Function(BuildContext context, Widget fallback)? liveSlotBuilder;

  @override
  Widget build(BuildContext context) {
    final rawBatchName = (activeBatch?.name.trim().isNotEmpty == true)
        ? activeBatch!.name.trim()
        : (task?.sourceBatch?.trim().isNotEmpty == true ? task!.sourceBatch!.trim() : '当前拍摄批次');
    // 若批次名已含前缀日期（如「2026.07.16 崇明东滩」），展示时拆成清爽地点名 + 右侧规范日期。
    final datePrefixMatch = RegExp(r'^\d{4}[.\-/]\d{1,2}[.\-/]\d{1,2}\s+(.+)$').firstMatch(rawBatchName);
    final batchTitle = datePrefixMatch?.group(1)?.trim().isNotEmpty == true ? datePrefixMatch!.group(1)!.trim() : rawBatchName;
    final dateLabel = activeBatch != null
        ? '${activeBatch!.createdAt.toLocal().year} 年 ${activeBatch!.createdAt.toLocal().month} 月 ${activeBatch!.createdAt.toLocal().day} 日'
        : null;
    final total = activeBatch != null && activeBatch!.totalFiles > 0
        ? activeBatch!.totalFiles
        : ((task?.total ?? 0) > 0 ? task!.total : (task?.processed ?? 0));
    final recommended = activeBatch?.recognizedCount ??
        task?.reviewedCount ??
        (total > pendingCount ? total - pendingCount : 0);
    final burstCount = activeBatch?.burstGroupCount ?? 0;
    final speciesNames = _extractSpeciesLine(previewPhotos);
    final buttonKey = task != null ? Key('task-need-${task!.id}') : const Key('task-need-active-batch');
    final primaryLabel = pendingCount > 0
        ? '分组挑选 ${formatTaskCount(pendingCount)} 张待定照片'
        : '分组挑选待定照片';

    return Padding(
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 10, TaskUi.gutter, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(
                batchTitle,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: TaskUi.ink,
                  height: 1.22,
                  letterSpacing: -0.3,
                ),
              ),
              if (dateLabel != null)
                Text(
                  dateLabel,
                  style: const TextStyle(
                    fontSize: 16,
                    color: TaskUi.ink2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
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
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                total > 0 ? '共 ${formatTaskCount(total)} 张照片' : '当前拍摄照片',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  color: TaskUi.ink,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (burstCount > 0)
                Text(
                  '${formatTaskCount(burstCount)} 组连拍',
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w500,
                    color: TaskUi.ink2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TaskV4bPrimaryButton(
            key: buttonKey,
            label: primaryLabel,
            onPressed: onOpenReview,
          ),
          if (recommended > 0 && onOpenRecommended != null) ...[
            const SizedBox(height: 8),
            TaskV4bSecondaryButton(
              key: const Key('task-v5-open-recommended'),
              label: '查看 ${formatTaskCount(recommended)} 张推荐照片',
              onPressed: onOpenRecommended,
            ),
          ] else if (onCopyAllDirectly != null) ...[
            const SizedBox(height: 8),
            TaskV4bSecondaryButton(
              key: const Key('task-v4b-skip-review-copy-all'),
              label: '跳过挑片，直接复制全部',
              onPressed: onCopyAllDirectly,
            ),
          ],
          const SizedBox(height: 9),
          const Row(
            key: Key('task-v5-review-safety-note'),
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.verified_user_outlined, size: 15, color: TaskUi.ink3),
              SizedBox(width: 5),
              Flexible(
                child: Text(
                  '挑片仅做标记，不改动相机卡原片',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: TaskUi.ink3,
                    height: 1.3,
                  ),
                ),
              ),
            ],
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
          focusBoxes: previewFocusBoxes,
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
    return '${storage.label} 余 ${formatV4bStorageBytes(storage.availableBytes!)}';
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
