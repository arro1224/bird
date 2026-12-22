import 'dart:async';

import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_job_recovery.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_history_v4b_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_home_v4b_stage.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_home_sections.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_stage_bodies.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 任务首页（V5 V3 纯白通栏去卡片化基线）。
class TaskHomePage extends StatelessWidget {
  const TaskHomePage({
    super.key,
    required this.controller,
    this.onOpenCurrentTask,
    this.onOpenSdCard,
    this.onOpenTask,
    this.onStartTask,
    this.onCopyAllDirectly,
    this.onOpenCopyJobs,
    this.onOpenGallery,
    this.onOpenGroupReview,
    this.onOpenPreviewPhoto,
    this.onReconnect,
    this.onControl,
    this.copyRecoveryBanner,
    this.copyJobRecovery,
    this.pendingRetryCopyCount,
    this.onHistoryClosed,
    this.onSafeRemoveCompletedJob,
    this.onOpenHelpCenter,
    this.defaultTargetStorage,
    this.previewPhotos = const [],
    this.previewFocusBoxes = const {},
    this.liveSlotBuilder,
  });

  final TaskExperienceController controller;
  final VoidCallback? onOpenCurrentTask;
  final VoidCallback? onOpenSdCard;
  final ValueChanged<String>? onOpenTask;
  final ValueChanged<TaskType>? onStartTask;
  final VoidCallback? onCopyAllDirectly;
  final VoidCallback? onOpenCopyJobs;
  final ValueChanged<GalleryArgs>? onOpenGallery;
  final ValueChanged<GroupReviewArgs>? onOpenGroupReview;
  final ValueChanged<PhotoSummary>? onOpenPreviewPhoto;
  final VoidCallback? onReconnect;
  final Future<void> Function(String taskId, TaskAction action)? onControl;
  final Widget? copyRecoveryBanner;
  final CopyJobRecovery? copyJobRecovery;
  final int? pendingRetryCopyCount;
  final VoidCallback? onHistoryClosed;
  final Future<CopySafeRemoval> Function(String copyJobId)? onSafeRemoveCompletedJob;
  final VoidCallback? onOpenHelpCenter;
  final DefaultTargetStorage? defaultTargetStorage;
  final List<PhotoSummary> previewPhotos;
  final Map<String, SubjectBox> previewFocusBoxes;
  final Widget Function(BuildContext context, Widget fallback)? liveSlotBuilder;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      key: const Key('task-home-page'),
      backgroundColor: TaskUi.canvas,
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final snap = resolveTaskHomeStage(controller);
          final isOffline = snap.mode == TaskHomeStageMode.offline;
          final extraRunning = _runningTasks(controller.tasks)
              .where((t) => t.id != snap.primaryTask?.id)
              .toList(growable: false);
          final stageCoversNeed =
              snap.mode == TaskHomeStageMode.needsReview ||
              snap.mode == TaskHomeStageMode.failed ||
              snap.mode == TaskHomeStageMode.paused;
          final retryNeeds = _retryNeeds();
          final extraNeeds = _needs()
              .where((item) => (!stageCoversNeed || item.taskId != snap.primaryTask?.id) && !retryNeeds.any((r) => r.taskId == item.taskId))
              .toList(growable: false);

          return SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TaskHomeV4bStage(
                  controller: controller,
                  onReconnect: onReconnect,
                  onOpenTask: _openTask,
                  onOpenPendingPhotos: _openPendingPhotos,
                  onOpenBatchReview: (batchId) {
                    if (onOpenGroupReview != null) {
                      onOpenGroupReview!(GroupReviewArgs(batchId));
                    } else if (onOpenGallery != null) {
                      onOpenGallery!(GalleryArgs(batchId, initialQuery: const PhotoQuery(keepState: 'pending'), restoreSavedView: false));
                    }
                  },
                  onOpenBatchRecommended: onOpenGallery == null
                      ? null
                      : (batchId) => onOpenGallery!(GalleryArgs(batchId, initialQuery: const PhotoQuery(recommendedOnly: true), restoreSavedView: false)),
                  onStartCopy: () => _activateType(TaskType.copy),
                  onCopyAllDirectly: onCopyAllDirectly ?? () => _activateType(TaskType.copy),
                  onOpenGalleryForTask: _openTaskGallery,
                  onOpenSdCard: () => _activateType(TaskType.importIndex),
                  onControl: onControl,
                  onSafeRemoveCompletedJob: onSafeRemoveCompletedJob,
                  onOpenHelpCenter: onOpenHelpCenter,
                  defaultTargetStorage: defaultTargetStorage,
                  previewPhotos: previewPhotos,
                  previewFocusBoxes: previewFocusBoxes,
                  onOpenPreviewPhoto: onOpenPreviewPhoto,
                  liveSlotBuilder: liveSlotBuilder,
                ),
                if (isOffline) ...[
                  _offlineSections(context),
                ] else ...[
                  if (controller.error != null && controller.tasks.isNotEmpty)
                    _readStateBand(
                      lastConfirmedAt: controller.lastConfirmedAt,
                      onRetry: controller.loading ? null : controller.refreshFromBox,
                    ),
                  if (extraRunning.isNotEmpty) ...[
                    const TaskV5BandGap(),
                    _extraRunningSection(extraRunning),
                  ],
                  if (extraNeeds.isNotEmpty) ...[
                    const TaskV5BandGap(),
                    _extraNeedsSection(extraNeeds),
                  ],
                  const TaskV5BandGap(),
                  _utilitySection(context, snap.mode, retryNeeds: retryNeeds),
                ],
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    ),
  );

  // ---------------------------------------------------------------- 屏 1 未连接下方区块

  Widget _offlineSections(BuildContext context) {
    final finished = _finishedTasks(controller.tasks);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabelRow(label: '没有盒子也能用'),
        TaskV5FlatRow(
          key: const Key('task-v5-phone-bird-id'),
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: TaskUi.brandSoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.photo_camera_outlined, size: 22, color: TaskUi.brandInk),
          ),
          title: '用手机识鸟',
          subtitle: '挑一张手机里的鸟片认鸟种',
          trailingText: '去试试',
          showBottomDivider: false,
          onTap: () => showTaskV5PhoneBirdIdSheet(context),
        ),
        const TaskV5BandGap(),
        _SectionLabelRow(
          label: '上次拍摄',
          trailingLabel: finished.isNotEmpty ? '全部 ${finished.length} 次' : '全部',
          trailingKey: const Key('task-history-entry-link'),
          onTrailingTap: () => _openHistoryPage(context),
        ),
        if (finished.isEmpty)
          const Padding(
            key: Key('task-v5-recent-history'),
            padding: EdgeInsets.fromLTRB(TaskUi.gutter, 4, TaskUi.gutter, 16),
            child: Text(
              '还没有历史拍摄记录。连上盒子挑完第一批鸟片后，会自动留在这里方便回看。',
              style: TextStyle(fontSize: 14.5, color: TaskUi.ink2, height: 1.5),
            ),
          )
        else
          Column(
            key: const Key('task-v5-recent-history'),
            children: [
              for (var i = 0; i < finished.take(2).length; i++)
                _recentHistoryRow(finished[i], showDivider: i == 0 && finished.length > 1),
            ],
          ),
      ],
    );
  }

  Widget _recentHistoryRow(TaskSummary task, {required bool showDivider}) {
    final failed = task.failedCount ?? 0;
    final hasProblem = failed > 0 || task.state == TaskRunState.failed;
    final title = task.type == TaskType.fullBackup
        ? '备份整张卡'
        : (task.sourceBatch?.trim().isNotEmpty == true ? task.sourceBatch!.trim() : _actionLabel(task.type));
    final count = task.processed > 0 ? task.processed : task.total;
    final unit = task.type == TaskType.fullBackup ? '个文件' : '张';
    final datePart = task.finishedAt != null ? '${task.finishedAt!.toLocal().month}月${task.finishedAt!.toLocal().day}日 · ' : '';
    return TaskV5FlatRow(
      key: Key('task-recent-${task.id}'),
      title: title,
      subtitle: '$datePart${formatTaskCount(count)} $unit',
      statusText: failed > 0
          ? '$failed 个文件没存进去'
          : (task.state == TaskRunState.failed ? '上次未能完成' : '已完成'),
      statusIcon: hasProblem ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
      statusColor: hasProblem ? TaskUi.danger : TaskUi.brandInk,
      showBottomDivider: showDivider,
      onTap: () => _openTask(task),
    );
  }

  // ---------------------------------------------------------------- 屏 2 下方工具与补充区块

  Widget _utilitySection(
    BuildContext context,
    TaskHomeStageMode stageMode, {
    List<_NeedItem> retryNeeds = const [],
  }) {
    final capabilities = controller.taskHomeCapabilities;
    final importCap = capabilities.where((c) => c.type == TaskType.importIndex).firstOrNull;
    final backupCap = capabilities.where((c) => c.type == TaskType.fullBackup).firstOrNull;
    final syncCap = capabilities.where((c) => c.type == TaskType.sync).firstOrNull;
    final showStartTools = stageMode != TaskHomeStageMode.allSaved && stageMode != TaskHomeStageMode.safeEjected;
    // 设计稿屏 2（待挑片 / 待命）底部保持简洁：待挑片态只留「备份整张卡 + 以前的任务」，
    // 待命态顶部已有「扫描相机卡」主按钮，不再重复堆一行「导入新照片」。
    final showImportRow = showStartTools &&
        importCap != null &&
        stageMode != TaskHomeStageMode.needsReview &&
        stageMode != TaskHomeStageMode.idle;
    final finished = _finishedTasks(controller.tasks);
    final latest = finished.firstOrNull;
    final historySub = latest == null
        ? null
        : () {
            final name = latest.type == TaskType.fullBackup
                ? '备份整张卡'
                : (latest.sourceBatch?.trim().isNotEmpty == true ? latest.sourceBatch!.trim() : _actionLabel(latest.type));
            final count = latest.processed > 0 ? latest.processed : latest.total;
            final unit = latest.type == TaskType.fullBackup ? '个文件' : '张';
            final tail = (latest.failedCount ?? 0) > 0 ? '${latest.failedCount} 张没存进去' : '${formatTaskCount(count)} $unit';
            return '$name · $tail';
          }();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showImportRow)
          TaskV5FlatRow(
            key: const Key('task-action-importIndex'),
            title: importCap.label?.trim().isNotEmpty == true ? importCap.label! : '导入新照片',
            subtitle: importCap.enabled ? (importCap.hint ?? importCap.description) : (importCap.disabledReason ?? '当前暂不可用'),
            trailingText: '去导入',
            enabled: importCap.enabled,
            disabledBadge: _shortReason(importCap.disabledReason),
            onTap: () => _activateType(TaskType.importIndex),
          ),
        if (showStartTools && backupCap != null)
          TaskV5FlatRow(
            key: const Key('task-action-fullBackup'),
            title: backupCap.label?.trim().isNotEmpty == true ? backupCap.label! : '备份整张卡',
            subtitle: backupCap.enabled ? null : (backupCap.disabledReason ?? '当前暂不可用'),
            trailingText: '包括未选照片',
            enabled: backupCap.enabled,
            disabledBadge: _shortReason(backupCap.disabledReason),
            onTap: () => _activateType(TaskType.fullBackup),
          ),
        if (syncCap != null && syncCap.enabled)
          TaskV5FlatRow(
            key: const Key('task-action-sync'),
            title: syncCap.label?.trim().isNotEmpty == true ? syncCap.label! : '同步离线修改',
            subtitle: syncCap.description,
            trailingText: '去同步',
            onTap: () => _activateType(TaskType.sync),
          ),
        if (_canShowDirectCopyAll(stageMode))
          TaskV5FlatRow(
            key: const Key('task-home-direct-copy-all'),
            title: '跳过挑片，直接全存',
            subtitle: '把当前这一批照片全部存进硬盘',
            trailingText: '全存',
            onTap: onCopyAllDirectly ?? () => _activateType(TaskType.copy),
          ),
        _buildHistoryEntryRow(
          context,
          historySub: historySub,
          legacyRetryCount: retryNeeds.length,
        ),
      ],
    );
  }

  Widget _buildHistoryEntryRow(
    BuildContext context, {
    required String? historySub,
    required int legacyRetryCount,
  }) {
    Widget buildRow(int v1RetryCount) {
      final totalRetryTasks = legacyRetryCount + v1RetryCount;
      final hasRetry = totalRetryTasks > 0;
      final subtitle = hasRetry
          ? (totalRetryTasks == 1 ? '1 个任务有文件未完成' : '$totalRetryTasks 个任务有文件未完成')
          : historySub;
      return TaskV5FlatRow(
        key: const Key('task-history-entry-link'),
        title: '以前的任务',
        subtitle: subtitle,
        trailingText: hasRetry ? '有待重试任务' : '查看记录',
        trailingColor: hasRetry ? TaskUi.danger : null,
        trailingIcon: hasRetry ? Icons.error_rounded : null,
        showBottomDivider: false,
        onTap: () => _openHistoryPage(context),
      );
    }

    final recovery = copyJobRecovery;
    if (recovery == null) return buildRow(pendingRetryCopyCount ?? 0);
    return ListenableBuilder(
      listenable: Listenable.merge([recovery, recovery.store]),
      builder: (_, _) {
        final device = recovery.currentDeviceId();
        final storeCount = device == null
            ? 0
            : recovery.store
                  .forDevice(device)
                  .where(
                    (job) =>
                        !recovery.isFollowChild(device, job.jobId) &&
                        (job.state == CopyJobState.completedWithErrors || job.state == CopyJobState.failed),
                  )
                  .length;
        return buildRow(pendingRetryCopyCount ?? storeCount);
      },
    );
  }

  Widget _extraRunningSection(List<TaskSummary> running) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _SectionLabelRow(label: '其余进行中'),
      for (var i = 0; i < running.length; i++)
        TaskV5FlatRow(
          key: i == 0 ? const Key('task-current-card') : Key('task-running-${running[i].id}'),
          title: _actionLabel(running[i].type),
          subtitle: running[i].total > 0
              ? '已完成 ${formatTaskCount(running[i].processed)} / ${formatTaskCount(running[i].total)} 张'
              : running[i].etaLabel,
          trailingText: '查看',
          showBottomDivider: i != running.length - 1,
          onTap: () => _openTask(running[i]),
        ),
    ],
  );

  Widget _extraNeedsSection(List<_NeedItem> needs) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _SectionLabelRow(label: '需要你处理'),
      for (var i = 0; i < needs.length; i++)
        TaskV5FlatRow(
          key: Key('task-need-${needs[i].taskId}'),
          title: needs[i].title,
          subtitle: needs[i].subtitle,
          trailingText: needs[i].actionLabel,
          statusColor: needs[i].hot ? TaskUi.amber : TaskUi.ink2,
          showBottomDivider: i != needs.length - 1,
          onTap: needs[i].onTap,
        ),
    ],
  );

  Widget _readStateBand({required DateTime? lastConfirmedAt, VoidCallback? onRetry}) => Container(
    key: const Key('task-read-state-notice'),
    padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 12, 8, 12),
    decoration: const BoxDecoration(
      color: TaskUi.amberBand,
      border: Border(bottom: BorderSide(color: TaskUi.sep, width: 1)),
    ),
    child: Row(
      children: [
        const Icon(Icons.cloud_off_rounded, color: TaskUi.amber, size: 19),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '读取失败，下面是上次确认的状态',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: TaskUi.amber),
              ),
              Text(
                lastConfirmedAt == null
                    ? '盒子上的任务可能已经变化，原片安全。'
                    : '${_formatTime(lastConfirmedAt)} 读取的，盒子上的任务可能已经变化。',
                style: const TextStyle(fontSize: 14, color: TaskUi.ink2),
              ),
            ],
          ),
        ),
        TextButton(
          key: const Key('task-read-state-retry'),
          onPressed: onRetry,
          style: TextButton.styleFrom(
            foregroundColor: TaskUi.brandInk,
            minimumSize: const Size(0, TaskUi.minTouch),
            textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
          child: const Text('重新读取'),
        ),
      ],
    ),
  );

  // ---------------------------------------------------------------- 路由与辅助逻辑

  Future<void> _openHistoryPage(BuildContext context) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TaskHistoryV4bPage(
          controller: controller,
          onOpenTask: onOpenTask,
          onOpenCurrentTask: onOpenCurrentTask,
          onOpenCopyJobs: onOpenCopyJobs,
          copyRecoveryBanner: copyRecoveryBanner,
          copyJobRecovery: copyJobRecovery,
        ),
      ),
    );
    unawaited(copyJobRecovery?.recover());
    unawaited(controller.refreshFromBox());
    onHistoryClosed?.call();
  }

  void _openTask(TaskSummary task) {
    final open = onOpenTask;
    if (open != null) {
      open(task.id);
      return;
    }
    if (task.id == controller.currentTaskOrNull?.id) onOpenCurrentTask?.call();
  }

  void _openTaskGallery(TaskSummary task) {
    final openGallery = onOpenGallery;
    final batchId = task.sourceBatchId?.trim();
    if (openGallery == null || batchId == null || batchId.isEmpty) {
      _openTask(task);
      return;
    }
    openGallery(GalleryArgs(batchId, restoreSavedView: false));
  }

  /// 一期优先路由至现有 `/group-review`；未传 `onOpenGroupReview` 时兼容走 `onOpenGallery`；无批次号退回任务详情。
  void _openPendingPhotos(TaskSummary task) {
    final batchId = task.sourceBatchId?.trim();
    if (batchId == null || batchId.isEmpty) {
      _openTask(task);
      return;
    }
    final openGroupReview = onOpenGroupReview;
    if (openGroupReview != null) {
      openGroupReview(GroupReviewArgs(batchId));
      return;
    }
    final openGallery = onOpenGallery;
    if (openGallery != null) {
      openGallery(
        GalleryArgs(
          batchId,
          pendingCount: task.pendingReviewCount,
          initialQuery: const PhotoQuery(keepState: 'pending'),
          restoreSavedView: false,
        ),
      );
      return;
    }
    _openTask(task);
  }

  bool _canShowDirectCopyAll(TaskHomeStageMode mode) {
    if (mode == TaskHomeStageMode.offline ||
        mode == TaskHomeStageMode.organizing ||
        mode == TaskHomeStageMode.copying ||
        mode == TaskHomeStageMode.needsReview ||
        mode == TaskHomeStageMode.readyToCopy) {
      return false;
    }
    final batchId = controller.activeBatchId?.trim();
    if (batchId == null || batchId.isEmpty) return false;
    final copyCap = controller.taskHomeCapabilities.where((item) => item.type == TaskType.copy).firstOrNull;
    return onCopyAllDirectly != null || (copyCap?.enabled == true);
  }

  void _activateType(TaskType type) {
    final capability = controller.taskHomeCapabilities.where((item) => item.type == type).firstOrNull;
    if (capability?.enabled != true) return;
    if (type == TaskType.importIndex && onOpenSdCard != null) {
      onOpenSdCard!();
      return;
    }
    onStartTask?.call(type);
  }

  /// 终态含失败文件的复制/备份任务（含 completed_with_errors 映射为 completed 但 failedCount > 0 的情况）。
  List<_NeedItem> _retryNeeds() {
    final items = <_NeedItem>[];
    for (final task in controller.tasks) {
      final isCopy = task.type == TaskType.copy || task.type == TaskType.fullBackup;
      final failed = task.failedCount ?? 0;
      final isPendingRetry = isCopy && (failed > 0 || task.state == TaskRunState.failed);
      if (!isPendingRetry) continue;
      final done = (task.processed - failed).clamp(0, task.processed);
      final reason = task.failureReason?.trim().isNotEmpty == true
          ? task.failureReason!.trim()
          : (done > 0 ? '其余 $done 个文件已存好，相机卡原片不变' : '相机卡上的原片都在，可只重试失败项');
      items.add(
        _NeedItem(
          taskId: task.id,
          hot: true,
          title: failed > 0 ? '有 $failed 个文件待重试' : '${_actionLabel(task.type)}未完成，待重试',
          subtitle: reason,
          actionLabel: '去重试',
          onTap: () => _openTask(task),
        ),
      );
    }
    return items;
  }

  List<_NeedItem> _needs() {
    final items = <_NeedItem>[];
    final tasks = controller.tasks;
    for (final task in tasks.where((task) => task.state == TaskRunState.failed)) {
      final failed = task.failedCount ?? 0;
      final done = task.processed - failed;
      final reason = task.failureReason ?? '点开看看原因';
      items.add(
        _NeedItem(
          taskId: task.id,
          hot: true,
          title: failed > 0 ? '$failed 张没成功' : '${_actionLabel(task.type)}失败',
          subtitle: done > 0 ? '$reason，已经做完的 $done 张没丢' : reason,
          actionLabel: '查看原因',
          onTap: () => _openTask(task),
        ),
      );
    }
    final pendingReview = tasks.fold<int>(0, (sum, task) => sum + (task.pendingReviewCount ?? 0));
    if (pendingReview > 0) {
      final target = tasks.firstWhere((task) => (task.pendingReviewCount ?? 0) > 0, orElse: () => tasks.first);
      items.add(
        _NeedItem(
          taskId: target.id,
          hot: true,
          title: '$pendingReview 个文件还没定',
          subtitle: '定了才会复制',
          actionLabel: '去挑片',
          onTap: () => _openPendingPhotos(target),
        ),
      );
    }
    for (final task in tasks.where((task) => task.state == TaskRunState.paused)) {
      items.add(
        _NeedItem(
          taskId: task.id,
          hot: false,
          title: '${_actionLabel(task.type)}暂停了',
          subtitle: task.failureReason ?? '继续后会接着做',
          actionLabel: '继续',
          onTap: () {
            final control = onControl;
            if (control != null) {
              unawaited(control(task.id, TaskAction.resume));
            } else {
              controller.performAction(task.id, TaskAction.resume);
            }
          },
        ),
      );
    }
    return items;
  }

  static List<TaskSummary> _runningTasks(List<TaskSummary> tasks) =>
      tasks.where((t) => t.state == TaskRunState.running || t.state == TaskRunState.queued).toList(growable: false);

  static List<TaskSummary> _finishedTasks(List<TaskSummary> tasks) => tasks
      .where((t) => t.state == TaskRunState.completed || t.state == TaskRunState.cancelled || t.state == TaskRunState.failed)
      .toList(growable: false);

  static String _actionLabel(TaskType type) => switch (type) {
    TaskType.importIndex => '导入新照片',
    TaskType.aiAnalysis => '分析照片',
    TaskType.copy => '存进硬盘',
    TaskType.fullBackup => '备份整张卡',
    TaskType.sync => '同步修改',
  };

  static String? _shortReason(String? reason) {
    if (reason == null || reason.trim().isEmpty) return '暂不可用';
    final text = reason.trim();
    if (text.contains('未连接') || text.contains('断开')) return '未连盒子';
    if (text.contains('卡')) return '没插卡';
    if (text.contains('进行中') || text.contains('占用')) return '正忙';
    return text.length <= 6 ? text : '暂不可用';
  }

  static String _formatTime(DateTime value) {
    final local = value.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}

class _SectionLabelRow extends StatelessWidget {
  const _SectionLabelRow({
    required this.label,
    this.trailingLabel,
    this.trailingKey,
    this.onTrailingTap,
  });

  final String label;
  final String? trailingLabel;
  final Key? trailingKey;
  final VoidCallback? onTrailingTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 14, 8, 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: TaskUi.ink3),
          ),
        ),
        if (trailingLabel != null && onTrailingTap != null)
          TextButton(
            key: trailingKey,
            onPressed: onTrailingTap,
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.brandInk,
              minimumSize: const Size(0, TaskUi.minTouch),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(trailingLabel!),
                const Icon(Icons.chevron_right_rounded, size: 17),
              ],
            ),
          ),
      ],
    ),
  );
}

class _NeedItem {
  const _NeedItem({
    required this.taskId,
    required this.hot,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
  });

  final String taskId;
  final bool hot;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;
}
