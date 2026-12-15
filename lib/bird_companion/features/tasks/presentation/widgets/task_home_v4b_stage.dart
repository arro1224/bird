import 'dart:async';

import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/copy_v4b_api_helpers.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:flutter/material.dart';

/// 首页主舞台 10 态映射（V4B 01–10 屏）。
enum TaskHomeStageMode {
  offline,       // 01 未连接盒子
  idle,          // 02 待命
  organizing,    // 03 正在整理（导入 / AI 识别）
  paused,        // 04 已暂停
  needsReview,   // 05 等你挑片
  readyToCopy,   // 06 可以存硬盘
  copying,       // 07 正在存硬盘 / 备份
  allSaved,      // 08 都存好了
  safeEjected,   // 09 已安全断开
  failed,        // 10 有异常
}

/// 按真实任务状态解析当前首页唯一主焦点状态。
class TaskHomeStageSnapshot {
  const TaskHomeStageSnapshot({
    required this.mode,
    this.primaryTask,
    this.pendingReviewCount = 0,
  });

  final TaskHomeStageMode mode;
  final TaskSummary? primaryTask;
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
  final running = tasks.where(
    (t) => t.state == TaskRunState.running || t.state == TaskRunState.queued,
  );
  if (running.isNotEmpty) {
    final first = running.first;
    final isCopy = first.type == TaskType.copy || first.type == TaskType.fullBackup;
    return TaskHomeStageSnapshot(
      mode: isCopy ? TaskHomeStageMode.copying : TaskHomeStageMode.organizing,
      primaryTask: first,
    );
  }
  final failed = tasks.where((t) => t.state == TaskRunState.failed);
  if (failed.isNotEmpty) {
    return TaskHomeStageSnapshot(mode: TaskHomeStageMode.failed, primaryTask: failed.first);
  }
  final paused = tasks.where((t) => t.state == TaskRunState.paused);
  if (paused.isNotEmpty) {
    return TaskHomeStageSnapshot(mode: TaskHomeStageMode.paused, primaryTask: paused.first);
  }
  final pendingCount = tasks.fold<int>(0, (sum, t) => sum + (t.pendingReviewCount ?? 0));
  if (pendingCount > 0) {
    final target = tasks.firstWhere((t) => (t.pendingReviewCount ?? 0) > 0);
    return TaskHomeStageSnapshot(
      mode: TaskHomeStageMode.needsReview,
      primaryTask: target,
      pendingReviewCount: pendingCount,
    );
  }
  final latestCompleted = tasks.where((t) => t.state == TaskRunState.completed).firstOrNull;
  if (latestCompleted != null) {
    if (latestCompleted.type == TaskType.copy || latestCompleted.type == TaskType.fullBackup) {
      return TaskHomeStageSnapshot(
        mode: safeEjected ? TaskHomeStageMode.safeEjected : TaskHomeStageMode.allSaved,
        primaryTask: latestCompleted,
      );
    }
    if (latestCompleted.type == TaskType.aiAnalysis || latestCompleted.type == TaskType.importIndex) {
      return TaskHomeStageSnapshot(
        mode: TaskHomeStageMode.readyToCopy,
        primaryTask: latestCompleted,
      );
    }
  }
  return const TaskHomeStageSnapshot(mode: TaskHomeStageMode.idle);
}

class TaskHomeV4bStage extends StatefulWidget {
  const TaskHomeV4bStage({
    super.key,
    required this.controller,
    this.onReconnect,
    this.onOpenTask,
    this.onOpenPendingPhotos,
    this.onStartCopy,
    this.onCopyAllDirectly,
    this.onOpenGalleryForTask,
    this.onOpenSdCard,
    this.onControl,
    this.onSafeRemoveCompletedJob,
    this.defaultTargetStorage,
  });

  final TaskExperienceController controller;
  final VoidCallback? onReconnect;
  final ValueChanged<TaskSummary>? onOpenTask;
  final ValueChanged<TaskSummary>? onOpenPendingPhotos;
  final VoidCallback? onStartCopy;
  final VoidCallback? onCopyAllDirectly;
  final ValueChanged<TaskSummary>? onOpenGalleryForTask;
  final VoidCallback? onOpenSdCard;
  final Future<void> Function(String taskId, TaskAction action)? onControl;
  final Future<CopySafeRemoval> Function(String copyJobId)? onSafeRemoveCompletedJob;
  final DefaultTargetStorage? defaultTargetStorage;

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
    final hasFocusCard = switch (snap.mode) {
      TaskHomeStageMode.offline => widget.onReconnect != null,
      TaskHomeStageMode.paused ||
      TaskHomeStageMode.needsReview ||
      TaskHomeStageMode.readyToCopy ||
      TaskHomeStageMode.allSaved ||
      TaskHomeStageMode.safeEjected ||
      TaskHomeStageMode.failed => true,
      TaskHomeStageMode.idle ||
      TaskHomeStageMode.organizing ||
      TaskHomeStageMode.copying => false,
    };
    final doneBg = snap.mode == TaskHomeStageMode.allSaved || snap.mode == TaskHomeStageMode.safeEjected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TaskV4bStageHeader(
          done: doneBg,
          overlapBottom: hasFocusCard,
          includeStatusBar: true,
          heroBird: snap.mode == TaskHomeStageMode.idle,
          showBird: snap.mode != TaskHomeStageMode.offline && snap.mode != TaskHomeStageMode.failed,
          topBanner: snap.mode == TaskHomeStageMode.offline ? _offlineBanner(context) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _topBar(context),
              const SizedBox(height: 14),
              _stageBody(context, snap),
            ],
          ),
        ),
        if (hasFocusCard) _focusCard(context, snap),
      ],
    );
  }

  Widget _offlineBanner(BuildContext context) {
    final reconnecting = widget.controller.connectionState == TaskConnectionState.reconnecting;
    final topPad = MediaQuery.paddingOf(context).top;
    return Container(
      key: const Key('task-v4b-offline-banner'),
      color: TaskUi.offlineBanner,
      padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline_rounded, size: 19, color: TaskUi.stageText),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              reconnecting ? '正在重新连上盒子' : '还没连上盒子',
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: TaskUi.stageText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topBar(BuildContext context) {
    final snap = resolveTaskHomeStage(widget.controller, safeEjected: _safeEjected);
    final active = snap.primaryTask;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Text(
          '任务',
          style: TextStyle(
            fontSize: TaskUi.pageTitle,
            fontWeight: FontWeight.w800,
            color: TaskUi.stageText,
            height: 1.1,
          ),
        ),
        TaskV4bStagePillButton(
          key: const Key('task-help-button'),
          icon: Icons.help_outline_rounded,
          label: '帮助',
          onPressed: () => showTaskV4bHelpSheet(
            context,
            onViewFiles: active != null && widget.onOpenTask != null
                ? () => widget.onOpenTask!(active)
                : null,
            onRestartBatch: widget.onOpenSdCard,
          ),
        ),
      ],
    );
  }

  Widget _eyebrow({
    required String label,
    required Color color,
    IconData? icon,
    String? rightText,
    Key? labelKey,
  }) => Row(
    children: [
      if (icon != null) ...[
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
      ],
      Text(
        label,
        key: labelKey,
        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: color),
      ),
      if (rightText != null && rightText.isNotEmpty) ...[
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            rightText,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: TaskUi.stageSub,
            ),
          ),
        ),
      ],
    ],
  );

  Widget _stageBody(BuildContext context, TaskHomeStageSnapshot snap) {
    final task = snap.primaryTask;
    final batchName = task?.sourceBatch?.trim();
    final rightLabel = (batchName != null && batchName.isNotEmpty) ? batchName : '拍鸟盒子';

    return switch (snap.mode) {
      TaskHomeStageMode.offline => _offlineStageBody(),
      TaskHomeStageMode.idle => _idleStageBody(),
      TaskHomeStageMode.organizing || TaskHomeStageMode.copying => _runningStageBody(
        task!,
        isCopy: snap.mode == TaskHomeStageMode.copying,
        rightLabel: rightLabel,
      ),
      TaskHomeStageMode.paused => _pausedStageBody(task!, rightLabel: rightLabel),
      TaskHomeStageMode.needsReview => _needsReviewStageBody(snap.pendingReviewCount, rightLabel: rightLabel),
      TaskHomeStageMode.readyToCopy => _readyToCopyStageBody(task!, rightLabel: rightLabel),
      TaskHomeStageMode.allSaved => _doneStageBody(task!, ejected: false, rightLabel: rightLabel),
      TaskHomeStageMode.safeEjected => _doneStageBody(task!, ejected: true, rightLabel: rightLabel),
      TaskHomeStageMode.failed => _failedStageBody(task!, rightLabel: rightLabel),
    };
  }

  Widget _offlineStageBody() {
    final reconnecting = widget.controller.connectionState == TaskConnectionState.reconnecting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow(
          label: reconnecting ? '重连中' : '已断开',
          labelKey: const Key('task-connection-chip'),
          color: TaskUi.stageRose,
          rightText: '照片都在盒子里，没有丢',
        ),
        const SizedBox(height: 10),
        Text(
          reconnecting ? '正在重新连上盒子' : '请先连上盒子再整理',
          style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800, color: TaskUi.stageText, height: 1.2),
        ),
        const SizedBox(height: 8),
        const Text(
          '打开盒子电源，连上盒子无线网即可恢复',
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: TaskUi.stageSub, height: 1.4),
        ),
      ],
    );
  }

  Widget _idleStageBody() {
    final storage = widget.defaultTargetStorage;
    final rightLabel = storage == null
        ? '盒子已连好'
        : storage.online
        ? '${storage.label} 已连好'
        : '${storage.label} 未连接';
    final statusLine = storage != null && storage.online
        ? (storage.availableBytes != null
            ? '${storage.label} 剩 ${formatV4bStorageBytes(storage.availableBytes!)}，随时可存'
            : '${storage.label} 已就绪，随时可存')
        : '现在没有在运行的任务，随时可以开始';
    return Column(
      key: const Key('task-empty-current'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow(
          label: '等你插卡',
          labelKey: const Key('task-connection-chip'),
          color: TaskUi.stageSub,
          rightText: rightLabel,
        ),
        const SizedBox(height: 10),
        const Text(
          '插上相机卡，自动整理',
          style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, color: TaskUi.stageText, height: 1.2),
        ),
        const SizedBox(height: 6),
        const Text(
          '读卡、认鸟，盒子自己跑完',
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: TaskUi.stageSub),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1, color: TaskUi.stageLine),
        ),
        Row(
          children: [
            const Icon(Icons.check_rounded, size: 19, color: TaskUi.stageMint),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                statusLine,
                key: const Key('task-v4b-idle-storage-note'),
                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: TaskUi.stageText),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _runningStageBody(
    TaskSummary task, {
    required bool isCopy,
    required String rightLabel,
  }) {
    final remaining = (task.total - task.processed).clamp(0, task.total);
    final ratio = task.total > 0
        ? (task.processed / task.total).clamp(0.0, 1.0)
        : (task.progressPercent / 100.0).clamp(0.0, 1.0);
    final canPause = task.availableActions.contains(TaskAction.pause);
    final canCancel = task.availableActions.contains(TaskAction.cancel);
    final accent = isCopy ? TaskUi.stageGold : TaskUi.stageMint;

    return InkWell(
      key: Key('task-running-stage-${task.id}'),
      onTap: widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _eyebrow(
            label: isCopy ? '正在存硬盘' : '正在整理',
            labelKey: const Key('task-current-title'),
            color: accent,
            icon: Icons.schedule_rounded,
            rightText: rightLabel,
          ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 6,
            children: [
              Text(
                _fmtCount(task.processed),
                style: const TextStyle(
                  fontSize: 46,
                  fontWeight: FontWeight.w800,
                  color: TaskUi.stageText,
                  height: 1.05,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  task.total > 0 ? '/ ${_fmtCount(task.total)} 张' : '张已完成',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: TaskUi.stageSub,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            task.waitingForImport
                ? '等待导入完成，盒子会自动接着认鸟'
                : task.total > 0
                ? '还剩 ${_fmtCount(remaining)} 张${task.remainingMinutes != null ? ' · 约 ${task.remainingMinutes} 分钟' : ''}'
                : task.etaLabel,
            key: const Key('task-current-status'),
            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: TaskUi.stageSub),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 7,
              backgroundColor: Colors.white.withValues(alpha: .16),
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: TaskUi.stageLine),
          ),
          Row(
            children: [
              Icon(
                isCopy ? Icons.error_outline_rounded : Icons.check_rounded,
                size: 19,
                color: accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isCopy ? '不用盯着，但先别拔卡和硬盘' : '现在不用管，离开也会继续',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: isCopy ? TaskUi.stageGold : TaskUi.stageText,
                  ),
                ),
              ),
            ],
          ),
          if (canPause || canCancel) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                if (canPause)
                  Expanded(
                    child: TaskV4bStageActionButton(
                      key: Key('task-pause-${task.id}'),
                      label: isCopy ? '暂停存入' : '暂停整理',
                      onPressed: () => _triggerControl(task, TaskAction.pause),
                    ),
                  ),
                if (canPause && canCancel) const SizedBox(width: 10),
                if (canCancel)
                  Expanded(
                    child: TaskV4bStageActionButton(
                      key: Key('task-cancel-${task.id}'),
                      label: isCopy ? '取消存入' : '取消整理',
                      onPressed: () => _triggerControl(task, TaskAction.cancel),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _pausedStageBody(TaskSummary task, {required String rightLabel}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _eyebrow(
        label: '已暂停',
        labelKey: const Key('task-connection-chip'),
        color: TaskUi.stageGold,
        icon: Icons.pause_rounded,
        rightText: rightLabel,
      ),
      const SizedBox(height: 10),
      Text(
        task.type == TaskType.copy || task.type == TaskType.fullBackup ? '存入已暂停' : '整理已暂停',
        style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800, color: TaskUi.stageText),
      ),
      const SizedBox(height: 6),
      Text(
        task.failureReason ?? '已完成 ${_fmtCount(task.processed)} 张都留着，接着跑不重来',
        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: TaskUi.stageSub, height: 1.4),
      ),
    ],
  );

  Widget _needsReviewStageBody(int count, {required String rightLabel}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _eyebrow(
        label: '要你动手',
        labelKey: const Key('task-connection-chip'),
        color: TaskUi.stageGold,
        icon: Icons.error_outline_rounded,
        rightText: rightLabel,
      ),
      const SizedBox(height: 8),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 8,
        children: [
          Text(
            _fmtCount(count),
            style: const TextStyle(
              fontSize: 52,
              fontWeight: FontWeight.w800,
              color: TaskUi.stageGold,
              height: 1.0,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text(
              '张拿不准',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: TaskUi.stageText),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      const Text(
        '挑完这批就能存进硬盘',
        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: TaskUi.stageSub),
      ),
    ],
  );

  Widget _readyToCopyStageBody(TaskSummary task, {required String rightLabel}) {
    final storage = widget.defaultTargetStorage;
    final sub = storage != null && storage.online
        ? '准备存进 ${storage.label}${storage.availableBytes != null ? ' · 剩 ${formatV4bStorageBytes(storage.availableBytes!)}' : ''}'
        : '可以一键存进外置硬盘';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow(
          label: '可以存硬盘',
          labelKey: const Key('task-connection-chip'),
          color: TaskUi.stageMint,
          icon: Icons.check_rounded,
          rightText: storage != null && storage.online ? '$rightLabel · ${storage.label}' : rightLabel,
        ),
        const SizedBox(height: 8),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 8,
          children: [
            Text(
              _fmtCount(task.processed > 0 ? task.processed : task.total),
              style: const TextStyle(
                fontSize: 48,
                fontWeight: FontWeight.w800,
                color: TaskUi.stageText,
                height: 1.0,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                '张已整理好',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: TaskUi.stageSub),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          sub,
          key: const Key('task-v4b-ready-storage-sub'),
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: TaskUi.stageSub),
        ),
      ],
    );
  }

  Widget _doneStageBody(
    TaskSummary task, {
    required bool ejected,
    required String rightLabel,
  }) {
    final total = task.total > 0 ? task.total : task.processed;
    final kept = task.reviewedCount ?? task.processed;
    final saved = task.processed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow(
          label: ejected ? '已安全断开' : '已完成',
          labelKey: const Key('task-connection-chip'),
          color: TaskUi.stageMint,
          icon: Icons.check_rounded,
          rightText: rightLabel,
        ),
        const SizedBox(height: 10),
        Text(
          ejected ? '现在可以拔卡了' : '都存进硬盘了',
          style: const TextStyle(fontSize: 29, fontWeight: FontWeight.w800, color: TaskUi.stageText),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1, color: TaskUi.stageLine),
        ),
        Row(
          children: [
            _ledgerCell('拍了', _fmtCount(total), showBorder: false),
            _ledgerCell('留下', _fmtCount(kept), showBorder: true),
            _ledgerCell('进硬盘', _fmtCount(saved), showBorder: true),
          ],
        ),
      ],
    );
  }

  Widget _ledgerCell(String label, String value, {required bool showBorder}) => Expanded(
    child: Container(
      padding: EdgeInsets.only(left: showBorder ? 12 : 0),
      decoration: showBorder
          ? const BoxDecoration(border: Border(left: BorderSide(color: TaskUi.stageLine)))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.stageSub)),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: TaskUi.stageText,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _failedStageBody(TaskSummary task, {required String rightLabel}) {
    final failed = task.failedCount ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow(
          label: '需要重试',
          labelKey: const Key('task-connection-chip'),
          color: TaskUi.stageGold,
          icon: Icons.error_outline_rounded,
          rightText: rightLabel,
        ),
        const SizedBox(height: 10),
        Text(
          failed > 0 ? '有 ${_fmtCount(failed)} 张没存进去' : '任务没能完成',
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: TaskUi.stageText),
        ),
      ],
    );
  }

  Widget _focusCard(BuildContext context, TaskHomeStageSnapshot snap) {
    final task = snap.primaryTask;
    final Widget content = switch (snap.mode) {
      TaskHomeStageMode.offline => TaskV4bPrimaryButton(
        key: const Key('task-reconnect-button'),
        label: '重新连接',
        onPressed: widget.onReconnect,
      ),
      TaskHomeStageMode.paused => Column(
        children: [
          TaskV4bPrimaryButton(
            key: Key('task-resume-${task!.id}'),
            label: task.type == TaskType.copy || task.type == TaskType.fullBackup ? '继续存入' : '继续整理',
            onPressed: task.availableActions.contains(TaskAction.resume)
                ? () => _triggerControl(task, TaskAction.resume)
                : (widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null),
          ),
          if (task.availableActions.contains(TaskAction.cancel)) ...[
            const SizedBox(height: 10),
            TaskV4bSecondaryButton(
              key: Key('task-cancel-${task.id}'),
              label: task.type == TaskType.copy || task.type == TaskType.fullBackup ? '取消存入' : '取消整理',
              dangerSoft: true,
              onPressed: () => _triggerControl(task, TaskAction.cancel),
            ),
          ],
        ],
      ),
      TaskHomeStageMode.needsReview => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '可逐张挑片，也可以跳过直接全存',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: TaskUi.ink),
          ),
          const SizedBox(height: 12),
          TaskV4bPrimaryButton(
            key: Key('task-need-${task!.id}'),
            label: '挑这 ${_fmtCount(snap.pendingReviewCount)} 张',
            onPressed: widget.onOpenPendingPhotos != null
                ? () => widget.onOpenPendingPhotos!(task)
                : (widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null),
          ),
          if (widget.onCopyAllDirectly != null || widget.onStartCopy != null) ...[
            const SizedBox(height: 10),
            TaskV4bSecondaryButton(
              key: const Key('task-v4b-skip-review-copy-all'),
              label: '跳过挑片，直接全存',
              onPressed: widget.onCopyAllDirectly ?? widget.onStartCopy,
            ),
          ],
        ],
      ),
      TaskHomeStageMode.readyToCopy => Column(
        children: [
          TaskV4bPrimaryButton(
            key: const Key('task-v4b-start-copy'),
            label: '存进硬盘',
            onPressed: widget.onStartCopy ?? (widget.onOpenTask != null && task != null ? () => widget.onOpenTask!(task) : null),
          ),
          if ((task != null && widget.onOpenGalleryForTask != null) || widget.onCopyAllDirectly != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (task != null && widget.onOpenGalleryForTask != null)
                  Expanded(
                    child: TaskV4bSecondaryButton(
                      label: '看挑好的',
                      onPressed: () => widget.onOpenGalleryForTask!(task),
                    ),
                  ),
                if (task != null && widget.onOpenGalleryForTask != null && widget.onCopyAllDirectly != null)
                  const SizedBox(width: 10),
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
        ],
      ),
      TaskHomeStageMode.allSaved => _doneFocusCard(task!, ejected: false),
      TaskHomeStageMode.safeEjected => _doneFocusCard(task!, ejected: true),
      TaskHomeStageMode.failed => _failedFocusCard(task!),
      _ => const SizedBox.shrink(),
    };
    return TaskV4bFocusCard(child: content);
  }

  Widget _doneFocusCard(TaskSummary task, {required bool ejected}) {
    final targetName = widget.defaultTargetStorage?.label ?? '外置盘';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!ejected) ...[
          const Row(
            children: [
              Icon(Icons.check_rounded, size: 19, color: TaskUi.forest),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  '核对过没少，点下方就能拔卡',
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: TaskUi.ink),
                ),
              ),
            ],
          ),
          if (_safeRemoveError != null) ...[
            const SizedBox(height: 10),
            TaskV4bLeftAnchorError(
              title: '先别拔卡',
              detail: _safeRemoveError!,
            ),
          ],
          const SizedBox(height: 12),
          TaskV4bPrimaryButton(
            key: const Key('task-v4b-safe-eject'),
            label: _safeRemoving ? '正在安全断开…' : '安全拔卡',
            loading: _safeRemoving,
            onPressed: _safeRemoving ? null : () => unawaited(_handleSafeEject(task)),
          ),
        ] else ...[
          Container(
            key: const Key('task-v4b-safe-ejected-banner'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: TaskUi.forestSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: TaskUi.forestBorder, width: 1.2),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 17,
                  backgroundColor: TaskUi.forest,
                  child: Icon(Icons.check_rounded, size: 20, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '相机卡和$targetName已断开',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: TaskUi.forest),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        '现在直接拔下即可，放心离开',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.ink),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TaskV4bSecondaryButton(
                label: '看照片',
                onPressed: widget.onOpenGalleryForTask != null
                    ? () => widget.onOpenGalleryForTask!(task)
                    : (widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TaskV4bSecondaryButton(
                label: '整理新卡',
                onPressed: widget.onOpenSdCard,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _failedFocusCard(TaskSummary task) {
    final failed = task.failedCount ?? 0;
    final done = (task.processed - failed).clamp(0, task.processed);
    final canRetry = task.availableActions.contains(TaskAction.retry);
    final title = task.failureReason?.trim().isNotEmpty == true ? task.failureReason! : '读取或写入时暂时中断了';
    final detail = task.total > 0
        ? (failed > 0 ? '共 ${_fmtCount(task.total)} 张，仅这 ${_fmtCount(failed)} 张没完成。' : '共 ${_fmtCount(task.total)} 张，本次未能完成。')
        : '点下方查看详情或重试。';
    final reassurance = done > 0 ? '其余 ${_fmtCount(done)} 张都在硬盘里，原片没丢' : '相机卡上的原片都在，没有丢';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TaskV4bLeftAnchorError(title: title, detail: detail, reassurance: reassurance),
        const SizedBox(height: 14),
        TaskV4bPrimaryButton(
          key: Key('task-need-${task.id}'),
          label: canRetry ? (failed > 0 ? '重试这 ${_fmtCount(failed)} 张' : '再试一次') : '查看原因',
          onPressed: canRetry
              ? () => _triggerControl(task, TaskAction.retry)
              : (widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null),
        ),
        const SizedBox(height: 10),
        TaskV4bSecondaryButton(
          label: '查看详情',
          onPressed: widget.onOpenTask != null ? () => widget.onOpenTask!(task) : null,
        ),
      ],
    );
  }
}

String _fmtCount(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}
