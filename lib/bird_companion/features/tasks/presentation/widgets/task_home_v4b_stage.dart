import 'dart:async';

import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/copy_v4b_api_helpers.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_help_sheet.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_home_sections.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_stage_bodies.dart';
import 'package:flutter/material.dart';

/// 首页主舞台 10 态映射（V5 纯白去卡片化，沿用原状态机语义）。
enum TaskHomeStageMode {
  offline, // 01 未连接盒子
  idle, // 02 待命
  organizing, // 03 正在整理（导入 / AI 识别）
  paused, // 04 已暂停
  needsReview, // 05 等你挑片
  readyToCopy, // 06 可以存硬盘
  copying, // 07 正在存硬盘 / 备份
  allSaved, // 08 都存好了
  safeEjected, // 09 已安全断开
  failed, // 10 有异常
}

/// 按真实任务状态解析当前首页唯一主焦点状态。
class TaskHomeStageSnapshot {
  const TaskHomeStageSnapshot({
    required this.mode,
    this.primaryTask,
    this.activeBatch,
    this.pendingReviewCount = 0,
  });

  final TaskHomeStageMode mode;
  final TaskSummary? primaryTask;
  final BatchSummary? activeBatch;
  final int pendingReviewCount;
}

TaskHomeStageSnapshot resolveTaskHomeStage(
  TaskExperienceController controller, {
  bool safeEjected = false,
}) {
  if (controller.connectionState != TaskConnectionState.connected) {
    return const TaskHomeStageSnapshot(mode: TaskHomeStageMode.offline);
  }
  final tasks = controller.tasks;
  final batch = controller.activeBatch;
  final running = tasks.where(
    (t) => t.state == TaskRunState.running || t.state == TaskRunState.queued,
  );
  if (running.isNotEmpty) {
    final first = running.first;
    final isCopy = first.type == TaskType.copy || first.type == TaskType.fullBackup;
    return TaskHomeStageSnapshot(
      mode: isCopy ? TaskHomeStageMode.copying : TaskHomeStageMode.organizing,
      primaryTask: first,
      activeBatch: batch,
    );
  }
  final failed = tasks.where((t) => t.state == TaskRunState.failed);
  if (failed.isNotEmpty) {
    return TaskHomeStageSnapshot(mode: TaskHomeStageMode.failed, primaryTask: failed.first, activeBatch: batch);
  }
  final paused = tasks.where((t) => t.state == TaskRunState.paused);
  if (paused.isNotEmpty) {
    return TaskHomeStageSnapshot(mode: TaskHomeStageMode.paused, primaryTask: paused.first, activeBatch: batch);
  }
  final target = tasks.where((t) => (batch == null || t.sourceBatchId == batch.id) && (t.pendingReviewCount ?? 0) > 0).firstOrNull;
  final pendingCount = batch?.reviewCount ?? target?.pendingReviewCount ?? 0;
  if (pendingCount > 0 && target != null) {
    return TaskHomeStageSnapshot(
      mode: TaskHomeStageMode.needsReview,
      primaryTask: target,
      activeBatch: batch,
      pendingReviewCount: pendingCount,
    );
  }
  final latestCompleted = tasks.where((t) => t.state == TaskRunState.completed).firstOrNull;
  if (latestCompleted != null) {
    if (latestCompleted.type == TaskType.copy || latestCompleted.type == TaskType.fullBackup) {
      return TaskHomeStageSnapshot(
        mode: safeEjected ? TaskHomeStageMode.safeEjected : TaskHomeStageMode.allSaved,
        primaryTask: latestCompleted,
        activeBatch: batch,
      );
    }
    if (latestCompleted.type == TaskType.aiAnalysis || latestCompleted.type == TaskType.importIndex) {
      if (batch != null && batch.reviewCount > 0) {
        return TaskHomeStageSnapshot(
          mode: TaskHomeStageMode.needsReview,
          primaryTask: latestCompleted.sourceBatchId == batch.id ? latestCompleted : null,
          activeBatch: batch,
          pendingReviewCount: batch.reviewCount,
        );
      }
      return TaskHomeStageSnapshot(
        mode: TaskHomeStageMode.readyToCopy,
        primaryTask: latestCompleted,
        activeBatch: batch,
      );
    }
  }
  if (batch != null && batch.totalFiles > 0) {
    if (batch.reviewCount > 0) {
      return TaskHomeStageSnapshot(
        mode: TaskHomeStageMode.needsReview,
        activeBatch: batch,
        pendingReviewCount: batch.reviewCount,
      );
    }
    if (batch.analyzedCount > 0) {
      return TaskHomeStageSnapshot(
        mode: TaskHomeStageMode.readyToCopy,
        activeBatch: batch,
      );
    }
  }
  return TaskHomeStageSnapshot(mode: TaskHomeStageMode.idle, activeBatch: batch);
}

class TaskHomeV4bStage extends StatefulWidget {
  const TaskHomeV4bStage({
    super.key,
    required this.controller,
    this.onReconnect,
    this.onOpenTask,
    this.onOpenPendingPhotos,
    this.onOpenBatchReview,
    this.onOpenBatchRecommended,
    this.onOpenPreviewPhoto,
    this.onStartCopy,
    this.onCopyAllDirectly,
    this.onOpenGalleryForTask,
    this.onOpenSdCard,
    this.onControl,
    this.onSafeRemoveCompletedJob,
    this.onOpenHelpCenter,
    this.defaultTargetStorage,
    this.previewPhotos = const [],
    this.liveSlotBuilder,
  });

  final TaskExperienceController controller;
  final VoidCallback? onReconnect;
  final ValueChanged<TaskSummary>? onOpenTask;
  final ValueChanged<TaskSummary>? onOpenPendingPhotos;
  final ValueChanged<String>? onOpenBatchReview;
  final ValueChanged<String>? onOpenBatchRecommended;
  final ValueChanged<PhotoSummary>? onOpenPreviewPhoto;
  final VoidCallback? onStartCopy;
  final VoidCallback? onCopyAllDirectly;
  final ValueChanged<TaskSummary>? onOpenGalleryForTask;
  final VoidCallback? onOpenSdCard;
  final Future<void> Function(String taskId, TaskAction action)? onControl;
  final Future<CopySafeRemoval> Function(String copyJobId)? onSafeRemoveCompletedJob;
  final VoidCallback? onOpenHelpCenter;
  final DefaultTargetStorage? defaultTargetStorage;
  final List<PhotoSummary> previewPhotos;
  final Widget Function(BuildContext context, Widget fallback)? liveSlotBuilder;

  @override
  State<TaskHomeV4bStage> createState() => _TaskHomeV4bStageState();
}

class _TaskHomeV4bStageState extends State<TaskHomeV4bStage> {
  bool _safeEjected = false;
  bool _safeRemoving = false;
  String? _safeRemoveError;
  Timer? _safeEjectExpiryTimer;
  String? _lastCompletedTaskId;

  @override
  void dispose() {
    _safeEjectExpiryTimer?.cancel();
    super.dispose();
  }

  /// B1 安全拔卡状态机：409/503 绝不切已安全断开；`keep_until` 到期自动重置。
  Future<void> _handleSafeEject(TaskSummary task) async {
    final handler = widget.onSafeRemoveCompletedJob;
    if (handler == null) {
      setState(() {
        _safeEjected = true;
        _safeRemoveError = null;
      });
      return;
    }
    setState(() {
      _safeRemoving = true;
      _safeRemoveError = null;
    });
    try {
      final result = await handler(task.id);
      if (!mounted) return;
      if (!result.safeToRemove) {
        setState(() {
          _safeRemoving = false;
          _safeEjected = false;
          _safeRemoveError = '尚未确认相机卡和硬盘均可拔下，请重新点击安全拔卡。';
        });
        return;
      }
      _safeEjectExpiryTimer?.cancel();
      final keepUntil = result.keepUntil;
      if (keepUntil != null) {
        final remaining = keepUntil.difference(DateTime.now());
        if (remaining > Duration.zero) {
          _safeEjectExpiryTimer = Timer(remaining, () {
            if (!mounted) return;
            setState(() {
              _safeEjected = false;
              _safeRemoveError = '安全拔卡提示已过期，拔卡前请重新确认。';
            });
          });
        }
      }
      setState(() {
        _safeRemoving = false;
        _safeEjected = true;
        _safeRemoveError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _safeRemoving = false;
        _safeEjected = false;
        _safeRemoveError = describeV4bSafeRemoveError(error);
      });
    }
  }

  void _triggerControl(TaskSummary task, TaskAction action) {
    final control = widget.onControl;
    if (control != null) {
      unawaited(control(task.id, action));
    } else {
      widget.controller.performAction(task.id, action);
    }
  }

  @override
  Widget build(BuildContext context) {
    final latest = widget.controller.tasks.where((t) => t.state == TaskRunState.completed).firstOrNull;
    if (latest?.id != _lastCompletedTaskId) {
      _lastCompletedTaskId = latest?.id;
      _safeEjected = false;
      _safeRemoveError = null;
      _safeEjectExpiryTimer?.cancel();
    }
    final snap = resolveTaskHomeStage(widget.controller, safeEjected: _safeEjected);
    final isOffline = snap.mode == TaskHomeStageMode.offline;
    final active = snap.primaryTask;

    return ColoredBox(
      color: TaskUi.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TaskV5TopBar(
            title: '任务',
            backgroundColor: isOffline ? TaskUi.band : TaskUi.canvas,
            onHelp: () => showTaskV5HelpSheet(
              context,
              helpContext: isOffline ? TaskV5HelpContext.offline : TaskV5HelpContext.connected,
              onViewFiles: active != null && widget.onOpenTask != null ? () => widget.onOpenTask!(active) : null,
              onRestartBatch: isOffline ? null : widget.onOpenSdCard,
              onOpenHelpCenter: widget.onOpenHelpCenter,
            ),
          ),
          if (isOffline)
            TaskV5OfflineShowcase(
              reconnecting: widget.controller.connectionState == TaskConnectionState.reconnecting,
              hasCachedTasks: widget.controller.tasks.isNotEmpty,
              onReconnect: widget.onReconnect,
            )
          else ...[
            TaskV5TelemetryStrip(
              connectedLabel: 'K7 已连',
              connectedOk: true,
              middleText: () {
                final card = widget.controller.sdCard;
                return switch (card.state) {
                  SdCardReadState.missing => '未插入相机卡',
                  SdCardReadState.scanning => '正在读卡',
                  SdCardReadState.readFailed => '读卡失败',
                  SdCardReadState.empty => '空卡',
                  SdCardReadState.detected => card.photoCount > 0 ? '卡 ${formatTaskCount(card.photoCount)} 张' : '已插卡',
                };
              }(),
              storageText: formatV5StorageTelemetry(widget.defaultTargetStorage),
              storageAlert: widget.defaultTargetStorage != null && !widget.defaultTargetStorage!.online,
            ),
            _connectedBody(snap),
          ],
        ],
      ),
    );
  }

  Widget _connectedBody(TaskHomeStageSnapshot snap) {
    final task = snap.primaryTask;
    return switch (snap.mode) {
      TaskHomeStageMode.idle => _idleBody(),
      TaskHomeStageMode.organizing || TaskHomeStageMode.copying => _runningBody(
        task!,
        isCopy: snap.mode == TaskHomeStageMode.copying,
      ),
      TaskHomeStageMode.paused => _pausedBody(task!),
      TaskHomeStageMode.needsReview => TaskV5NeedsReviewBody(
        task: task,
        activeBatch: snap.activeBatch,
        pendingCount: snap.pendingReviewCount,
        previewPhotos: widget.previewPhotos,
        onOpenReview: task != null
            ? (widget.onOpenPendingPhotos != null ? () => widget.onOpenPendingPhotos!(task) : (widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null))
            : (snap.activeBatch != null && widget.onOpenBatchReview != null ? () => widget.onOpenBatchReview!(snap.activeBatch!.id) : null),
        onOpenRecommended: () {
          final bid = snap.activeBatch?.id ?? task?.sourceBatchId?.trim();
          if (bid == null || bid.isEmpty || widget.onOpenBatchRecommended == null) return null;
          return () => widget.onOpenBatchRecommended!(bid);
        }(),
        onOpenPreviewPhoto: widget.onOpenPreviewPhoto,
        onCopyAllDirectly: widget.onCopyAllDirectly ?? widget.onStartCopy,
        liveSlotBuilder: widget.liveSlotBuilder,
      ),
      TaskHomeStageMode.readyToCopy => _readyToCopyBody(task, snap.activeBatch),
      TaskHomeStageMode.allSaved => _doneBody(task!, ejected: false),
      TaskHomeStageMode.safeEjected => _doneBody(task!, ejected: true),
      TaskHomeStageMode.failed => _failedBody(task!),
      TaskHomeStageMode.offline => const SizedBox.shrink(),
    };
  }

  Widget _idleBody() {
    final storage = widget.defaultTargetStorage;
    // 顶部三方状态细带已展示目标盘余量，正文不重复复读同一容量数值。
    final storageLine = storage != null && storage.online ? '${storage.label} 已就绪，插卡整理后随时可存' : '现在没有在运行的任务，插上相机卡就能开始';
    return Padding(
      key: const Key('task-empty-current'),
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 20, TaskUi.gutter, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.sd_card_outlined, size: 18, color: TaskUi.brandInk),
              SizedBox(width: 6),
              Text(
                '等你插卡',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: TaskUi.brandInk),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '插上相机卡，自动整理',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: TaskUi.ink, height: 1.25),
          ),
          const SizedBox(height: 6),
          Text(
            storageLine,
            key: const Key('task-v4b-idle-storage-note'),
            style: const TextStyle(fontSize: 15, color: TaskUi.ink2, height: 1.45),
          ),
          if (widget.onOpenSdCard != null) ...[
            const SizedBox(height: 16),
            TaskV4bPrimaryButton(label: '扫描相机卡', onPressed: widget.onOpenSdCard),
          ],
          const SizedBox(height: 10),
          const TaskV5SafetyAnchor(text: '只读不删改，相机卡原片不动'),
        ],
      ),
    );
  }

  Widget _runningBody(TaskSummary task, {required bool isCopy}) {
    final waiting = task.waitingForImport;
    final finishing = task.isFinishing;
    final stopping = task.pendingCancellation;
    final activelyAdvancing = !waiting && !finishing && !stopping;
    final remaining = (task.total - task.processed).clamp(0, task.total);
    final ratio = task.total > 0 ? (task.processed / task.total).clamp(0.0, 1.0) : (task.progressPercent / 100.0).clamp(0.0, 1.0);
    final canPause = task.availableActions.contains(TaskAction.pause) && !finishing && !stopping;
    final canCancel = task.availableActions.contains(TaskAction.cancel) && !stopping;
    final batchName = task.sourceBatch?.trim().isNotEmpty == true ? task.sourceBatch!.trim() : (isCopy ? '存进硬盘' : '整理照片');

    return InkWell(
      key: Key('task-running-stage-${task.id}'),
      onTap: widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 18, TaskUi.gutter, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    batchName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: TaskUi.ink),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.schedule_rounded, size: 16, color: isCopy ? TaskUi.amber : TaskUi.brandInk),
                const SizedBox(width: 4),
                Text(
                  isCopy ? '正在存硬盘' : '正在整理',
                  key: const Key('task-current-title'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: isCopy ? TaskUi.amber : TaskUi.brandInk,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (activelyAdvancing) ...[
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 6,
                children: [
                  Text(
                    formatTaskCount(task.processed),
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      color: TaskUi.ink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    task.total > 0 ? '/ ${formatTaskCount(task.total)} 张' : '张已完成',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.ink2),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                task.total > 0 ? '还剩 ${formatTaskCount(remaining)} 张${task.remainingMinutes != null ? ' · 约 ${task.remainingMinutes} 分钟' : ''}' : task.etaLabel,
                key: const Key('task-current-status'),
                style: const TextStyle(fontSize: 14.5, color: TaskUi.ink2),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 6,
                  backgroundColor: TaskUi.sep,
                  color: TaskUi.brand,
                ),
              ),
            ] else
              Text(
                waiting
                    ? '等盒子把照片导入完，会自动开始识别'
                    : stopping
                    ? (task.roundCancellationState?.description ?? '正在安全停止，请等盒子回话')
                    : '都处理完了，等盒子核对一遍',
                key: const Key('task-current-status'),
                style: const TextStyle(fontSize: 15.5, color: TaskUi.ink2, height: 1.45),
              ),
            if (canPause || canCancel) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  if (canPause)
                    Expanded(
                      child: TaskV4bSecondaryButton(
                        key: Key('task-pause-${task.id}'),
                        label: isCopy ? '暂停存入' : '暂停整理',
                        onPressed: () => _triggerControl(task, TaskAction.pause),
                      ),
                    ),
                  if (canPause && canCancel) const SizedBox(width: 10),
                  if (canCancel)
                    Expanded(
                      child: TaskV4bSecondaryButton(
                        key: Key('task-cancel-${task.id}'),
                        label: isCopy ? '取消存入' : '取消整理',
                        dangerSoft: true,
                        onPressed: () => _triggerControl(task, TaskAction.cancel),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TaskV5SafetyAnchor(
              text: isCopy ? '可以离开页面，存完前先别拔卡和硬盘' : '整理只做分析标记，绝不修改相机卡原片',
            ),
          ],
        ),
      ),
    );
  }

  Widget _pausedBody(TaskSummary task) {
    final isCopy = task.type == TaskType.copy || task.type == TaskType.fullBackup;
    return Padding(
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 18, TaskUi.gutter, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.pause_circle_outline_rounded, size: 17, color: TaskUi.amber),
              SizedBox(width: 6),
              Text(
                '已暂停',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: TaskUi.amber),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isCopy ? '存入已暂停' : '整理已暂停',
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: TaskUi.ink),
          ),
          const SizedBox(height: 4),
          Text(
            task.failureReason ?? '已完成 ${formatTaskCount(task.processed)} 张都留着，继续后会接着做',
            style: const TextStyle(fontSize: 15, color: TaskUi.ink2, height: 1.45),
          ),
          const SizedBox(height: 16),
          TaskV4bPrimaryButton(
            key: Key('task-resume-${task.id}'),
            label: isCopy ? '继续存入' : '继续整理',
            onPressed: task.availableActions.contains(TaskAction.resume) ? () => _triggerControl(task, TaskAction.resume) : (widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null),
          ),
          if (task.availableActions.contains(TaskAction.cancel)) ...[
            const SizedBox(height: 10),
            TaskV4bSecondaryButton(
              key: Key('task-cancel-${task.id}'),
              label: isCopy ? '取消存入' : '取消整理',
              dangerSoft: true,
              onPressed: () => _triggerControl(task, TaskAction.cancel),
            ),
          ],
        ],
      ),
    );
  }

  Widget _readyToCopyBody(TaskSummary? task, BatchSummary? batch) {
    final storage = widget.defaultTargetStorage;
    final sub = storage != null && storage.online ? '准备存进 ${storage.label}${storage.availableBytes != null ? ' · 剩 ${formatV4bStorageBytes(storage.availableBytes!)}' : ''}' : '可以一键存进外置硬盘';
    final title = (batch?.name.trim().isNotEmpty == true) ? batch!.name.trim() : (task?.sourceBatch?.trim().isNotEmpty == true ? task!.sourceBatch!.trim() : '当前拍摄批次');
    final readyCount = batch != null && batch.totalFiles > 0 ? (batch.keepCount > 0 ? batch.keepCount : batch.analyzedCount) : ((task?.processed ?? 0) > 0 ? task!.processed : (task?.total ?? 0));
    final batchId = batch?.id ?? task?.sourceBatchId?.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 14, TaskUi.gutter, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: TaskUi.ink),
                ),
              ),
              const Icon(Icons.check_circle_outline_rounded, size: 15, color: TaskUi.brandInk),
              const SizedBox(width: 4),
              const Text(
                '可以存硬盘',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: TaskUi.brandInk),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 6,
            children: [
              Text(
                formatTaskCount(readyCount),
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: TaskUi.ink,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const Text(
                '张已整理好',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: TaskUi.ink2),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            key: const Key('task-v4b-ready-storage-sub'),
            style: const TextStyle(fontSize: 14.5, color: TaskUi.ink2),
          ),
          if (widget.previewPhotos.isNotEmpty) ...[
            const SizedBox(height: 10),
            TaskV5PhotoMosaic(
              photos: widget.previewPhotos,
              totalCount: readyCount > 0 ? readyCount : null,
              onTapPhoto: widget.onOpenPreviewPhoto,
              onTapMore: batchId != null && batchId.isNotEmpty && widget.onOpenBatchReview != null ? () => widget.onOpenBatchReview!(batchId) : null,
            ),
          ],
          const SizedBox(height: 14),
          TaskV4bPrimaryButton(
            key: const Key('task-v4b-start-copy'),
            label: '存进硬盘',
            onPressed: widget.onStartCopy ?? (widget.onOpenTask != null && task != null ? () => widget.onOpenTask!(task) : null),
          ),
          if ((task != null && widget.onOpenGalleryForTask != null) || (batchId != null && batchId.isNotEmpty && widget.onOpenBatchRecommended != null) || widget.onCopyAllDirectly != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (task != null && widget.onOpenGalleryForTask != null)
                  Expanded(
                    child: TaskV4bSecondaryButton(
                      label: '看挑好的',
                      onPressed: () => widget.onOpenGalleryForTask!(task),
                    ),
                  )
                else if (batchId != null && batchId.isNotEmpty && widget.onOpenBatchRecommended != null)
                  Expanded(
                    child: TaskV4bSecondaryButton(
                      label: '看挑好的',
                      onPressed: () => widget.onOpenBatchRecommended!(batchId),
                    ),
                  ),
                if (((task != null && widget.onOpenGalleryForTask != null) || (batchId != null && batchId.isNotEmpty && widget.onOpenBatchRecommended != null)) && widget.onCopyAllDirectly != null) const SizedBox(width: 10),
                if (widget.onCopyAllDirectly != null)
                  Expanded(
                    child: TaskV4bSecondaryButton(
                      key: const Key('task-v4b-copy-all-directly'),
                      label: '本批全存',
                      onPressed: widget.onCopyAllDirectly,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          const TaskV5SafetyAnchor(text: '相机卡原片不动，重名文件默认跳过'),
        ],
      ),
    );
  }

  Widget _doneBody(TaskSummary task, {required bool ejected}) {
    final total = task.total > 0 ? task.total : task.processed;
    final kept = task.reviewedCount ?? task.processed;
    final saved = task.processed;
    final targetName = widget.defaultTargetStorage?.label ?? '外置盘';
    return Padding(
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 18, TaskUi.gutter, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_outline_rounded, size: 17, color: TaskUi.brandInk),
              const SizedBox(width: 6),
              Text(
                ejected ? '已安全断开' : '已完成',
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: TaskUi.brandInk),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            ejected ? '现在可以拔卡了' : '都存进硬盘了',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: TaskUi.ink),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              children: [
                _ledgerCell('拍了', formatTaskCount(total)),
                const VerticalDivider(width: 20, thickness: 1, color: TaskUi.sep),
                _ledgerCell('留下', formatTaskCount(kept)),
                const VerticalDivider(width: 20, thickness: 1, color: TaskUi.sep),
                _ledgerCell('进硬盘', formatTaskCount(saved)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (!ejected) ...[
            if (_safeRemoveError != null) ...[
              TaskV4bLeftAnchorError(title: '先别拔卡', detail: _safeRemoveError!),
              const SizedBox(height: 12),
            ],
            TaskV4bPrimaryButton(
              key: const Key('task-v4b-safe-eject'),
              label: _safeRemoving ? '正在安全断开…' : '安全拔卡',
              loading: _safeRemoving,
              onPressed: _safeRemoving ? null : () => unawaited(_handleSafeEject(task)),
            ),
          ] else
            Container(
              key: const Key('task-v4b-safe-ejected-banner'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: TaskUi.brandSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, size: 22, color: TaskUi.brand),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '相机卡和$targetName已断开',
                          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: TaskUi.brandInk),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          '现在直接拔下即可，放心离开',
                          style: TextStyle(fontSize: 14.5, color: TaskUi.ink2),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TaskV4bSecondaryButton(
                  label: '看照片',
                  onPressed: widget.onOpenGalleryForTask != null ? () => widget.onOpenGalleryForTask!(task) : (widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TaskV4bSecondaryButton(label: '整理新卡', onPressed: widget.onOpenSdCard),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _ledgerCell(String label, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 14, color: TaskUi.ink3)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: TaskUi.ink,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );

  Widget _failedBody(TaskSummary task) {
    final failed = task.failedCount ?? 0;
    final done = (task.processed - failed).clamp(0, task.processed);
    final canRetry = task.availableActions.contains(TaskAction.retry);
    final title = task.failureReason?.trim().isNotEmpty == true ? task.failureReason! : '读取或写入时暂时中断了';
    final detail = task.total > 0 ? (failed > 0 ? '共 ${formatTaskCount(task.total)} 张，仅这 ${formatTaskCount(failed)} 张没完成。' : '共 ${formatTaskCount(task.total)} 张，本次未能完成。') : '点下方查看详情或重试。';
    final reassurance = done > 0 ? '其余 ${formatTaskCount(done)} 张都在硬盘里，原片没丢' : '相机卡上的原片都在，没有丢';
    return Padding(
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 18, TaskUi.gutter, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: TaskUi.dangerBand,
              borderRadius: BorderRadius.circular(10),
            ),
            child: TaskV4bLeftAnchorError(title: title, detail: detail, reassurance: reassurance),
          ),
          const SizedBox(height: 14),
          TaskV4bPrimaryButton(
            key: Key('task-need-${task.id}'),
            label: canRetry ? (failed > 0 ? '重试这 ${formatTaskCount(failed)} 张' : '再试一次') : '查看原因',
            onPressed: canRetry ? () => _triggerControl(task, TaskAction.retry) : (widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null),
          ),
          const SizedBox(height: 10),
          TaskV4bSecondaryButton(
            label: '查看详情',
            onPressed: widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null,
          ),
        ],
      ),
    );
  }
}
