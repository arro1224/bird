import 'dart:async';

import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_help_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// V4B 21 屏：一条记录 / 任务详情（一体式深林绿/深墨头带 + 纯宣纸无框发丝线账本）。
class TaskDetailPage extends StatelessWidget {
  const TaskDetailPage({
    super.key,
    required this.controller,
    this.taskId,
    this.onShowResult,
    this.onTaskCompleted,
    this.onControl,
    this.onExportLog,
    this.allowDemoCompletion = false,
    this.incrementalPanel,
    this.onReconnect,
  });

  final TaskExperienceController controller;
  final String? taskId;
  final VoidCallback? onShowResult;
  final ValueChanged<TaskType>? onTaskCompleted;
  final Future<void> Function(String taskId, TaskAction action)? onControl;
  final Future<String> Function(String taskId)? onExportLog;
  final bool allowDemoCompletion;
  final Widget? incrementalPanel;
  final VoidCallback? onReconnect;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      backgroundColor: TaskUi.canvas,
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final task = taskId == null ? controller.currentTaskOrNull : controller.taskByIdOrNull(taskId!);
          if (task == null) return _missingView(context);
          final workflow = controller.importAnalysisProgress(task.id);
          final progressTask = workflow?.displayTask ?? task;
          final actionTask = workflow?.analysisTask ?? task;
          final done = progressTask.state == TaskRunState.completed;
          final running = progressTask.state == TaskRunState.running || progressTask.state == TaskRunState.queued;
          final headerTitle = progressTask.type == TaskType.fullBackup
              ? '备份整张卡'
              : (progressTask.sourceBatch?.trim().isNotEmpty == true ? progressTask.sourceBatch!.trim() : _typeTitle(progressTask.type));

          return SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _stageHeader(
                  context,
                  task: progressTask,
                  actionTask: actionTask,
                  title: headerTitle,
                  done: done,
                  running: running,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 12, TaskUi.gutter, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (controller.connectionState == TaskConnectionState.disconnected) ...[
                        _offlineNotice(),
                        const SizedBox(height: 16),
                      ] else if (controller.connectionState == TaskConnectionState.reconnecting) ...[
                        _reconnectingNotice(),
                        const SizedBox(height: 16),
                      ],
                      _ledger(progressTask),
                      if (actionTask.roundCancellationState != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          key: const Key('task-detail-round-cancel-notice'),
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          decoration: const BoxDecoration(
                            color: TaskUi.amberSoft,
                            borderRadius: BorderRadius.all(Radius.circular(12)),
                            border: Border(left: BorderSide(color: TaskUi.amber, width: 4)),
                          ),
                          child: Text(
                            actionTask.roundCancellationState!.description,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: TaskUi.amber, height: 1.45),
                          ),
                        ),
                      ],
                      if (progressTask.failureReason != null) ...[
                        const SizedBox(height: 18),
                        _failureNotice(progressTask),
                      ],
                      const SizedBox(height: 24),
                      _actions(context, actionTask),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

  Widget _missingView(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _taskDetailTopBar(context, title: '任务详情'),
      const Divider(height: 1, thickness: 1, color: TaskUi.sep),
      Padding(
        padding: const EdgeInsets.all(TaskUi.gutter),
        child: Text(
          taskId == null ? '当前没有可显示的任务。' : '该任务已不在当前任务列表（可能已被删除或属于其他盒子）。请返回任务列表刷新。',
          style: const TextStyle(fontSize: 15.5, color: TaskUi.ink2, height: 1.5),
        ),
      ),
    ],
  );

  Widget _taskDetailTopBar(BuildContext context, {required String title, VoidCallback? onHelp}) {
    final topPad = MediaQuery.paddingOf(context).top;
    return Container(
      color: TaskUi.canvas,
      padding: EdgeInsets.fromLTRB(4, topPad + 2, 4, 2),
      child: SizedBox(
        height: kToolbarHeight,
        child: NavigationToolbar(
          centerMiddle: true,
          middleSpacing: 4,
          leading: TextButton.icon(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.chevron_left_rounded, size: 26),
            label: const Text('返回'),
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.ink,
              minimumSize: const Size(0, TaskUi.minTouch),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
            ),
          ),
          middle: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: TaskUi.ink),
          ),
          trailing: onHelp == null
              ? const SizedBox(width: 48)
              : TextButton.icon(
                  onPressed: onHelp,
                  icon: const Icon(Icons.help_outline_rounded, size: 21),
                  label: const Text('帮助'),
                  style: TextButton.styleFrom(
                    foregroundColor: TaskUi.ink2,
                    minimumSize: const Size(0, TaskUi.minTouch),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _stageHeader(
    BuildContext context, {
    required TaskSummary task,
    required TaskSummary actionTask,
    required String title,
    required bool done,
    required bool running,
  }) {
    final accent = done
        ? TaskUi.brandInk
        : task.state == TaskRunState.failed
        ? TaskUi.danger
        : TaskUi.amber;
    final unit = task.type == TaskType.fullBackup ? '个文件' : '张';
    final ratio = task.total > 0
        ? (task.processed / task.total).clamp(0.0, 1.0)
        : (task.progressPercent / 100.0).clamp(0.0, 1.0);
    final timeStr = task.finishedAt != null ? _formatTime(task.finishedAt!) : null;
    final countText = _count(task.processed > 0 ? task.processed : task.total);
    final suffix = done
        ? (task.type == TaskType.copy || task.type == TaskType.fullBackup ? '$unit已进硬盘' : '$unit已整理好')
        : running && task.total > 0
        ? '/ ${_count(task.total)} $unit'
        : '$unit已处理';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _taskDetailTopBar(
          context,
          title: title,
          onHelp: () => showTaskV5HelpSheet(
            context,
            helpContext: task.type == TaskType.copy || task.type == TaskType.fullBackup
                ? TaskV5HelpContext.copy
                : TaskV5HelpContext.connected,
            onViewFiles: actionTask.availableActions.contains(TaskAction.exportLog)
                ? () => unawaited(_exportLog(context, actionTask))
                : null,
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 16, TaskUi.gutter, 18),
          decoration: const BoxDecoration(
            color: TaskUi.band,
            border: Border(
              top: BorderSide(color: TaskUi.sep, width: 1),
              bottom: BorderSide(color: TaskUi.sep, width: 1),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    _stateLabel(task),
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: accent),
                  ),
                  if (timeStr != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        timeStr,
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: TaskUi.ink2),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 6,
                children: [
                  Text(
                    countText,
                    style: const TextStyle(
                      fontSize: 38,
                      fontWeight: FontWeight.w700,
                      color: TaskUi.ink,
                      height: 1.0,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      suffix,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: TaskUi.ink2),
                    ),
                  ),
                ],
              ),
              if (running && task.total > 0) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                    backgroundColor: TaskUi.sep,
                    valueColor: const AlwaysStoppedAnimation<Color>(TaskUi.brand),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// V4B 21 屏：纯宣纸无外框四行发丝线账本。
  Widget _ledger(TaskSummary task) {
    final unit = task.type == TaskType.fullBackup ? '个文件' : '张';
    final total = task.total > 0 ? task.total : task.processed;
    final kept = task.reviewedCount ?? task.processed;
    final discarded = (total - kept).clamp(0, total);
    final failed = task.failedCount ?? 0;
    return Column(
      key: const Key('task-detail-v4b-ledger'),
      children: [
        TaskV4bHairlineRow(
          label: '相机卡拍了',
          value: '${_count(total)} $unit',
        ),
        TaskV4bHairlineRow(
          label: '挑完留下',
          value: '${_count(kept)} $unit',
          subtitle: discarded > 0 ? '${_count(discarded)} $unit选择不要' : null,
        ),
        TaskV4bHairlineRow(
          label: failed > 0 ? '未完成' : '本次完成',
          value: failed > 0 ? '${_count(failed)} $unit' : '${_count(task.processed)} $unit',
        ),
        TaskV4bHairlineRow(
          label: '来源批次',
          value: task.sourceBatch?.trim().isNotEmpty == true ? task.sourceBatch!.trim() : _typeTitle(task.type),
          showDivider: true,
        ),
      ],
    );
  }

  Widget _failureNotice(TaskSummary task) {
    final failed = task.failedCount ?? 0;
    final done = (task.processed - failed).clamp(0, task.processed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TaskV4bLeftAnchorError(
          title: failed > 0 ? '有 $failed 张没成功' : '这次没能全部完成',
          detail: task.failureReason!,
        ),
        if (done > 0) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Text(
              '已经做完的 $done 张没丢。',
              key: const Key('task-failure-safe'),
              style: const TextStyle(fontSize: 16.5, color: TaskUi.forest, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ],
    );
  }

  Widget _offlineNotice() => const TaskV4bLeftAnchorError(
    title: '还没连上盒子',
    detail: '当前展示上次同步的记录，连上盒子后可继续操作。',
    reassurance: '照片都在盒子里，没有丢',
  );

  Widget _reconnectingNotice() => const Padding(
    padding: EdgeInsets.symmetric(vertical: 4),
    child: Text(
      '正在重新连上盒子，任务进度保持不变。',
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: TaskUi.forest),
    ),
  );

  Widget _actions(BuildContext context, TaskSummary task) {
    final actions = task.photoPreparation ? const <TaskAction>{} : task.availableActions;
    final enabled = controller.canSubmitTaskWrites;
    final widgets = <Widget>[];

    if (_canShowResult(task)) {
      widgets.add(TaskV4bPrimaryButton(label: '看这批照片', onPressed: onShowResult));
    }
    if (task.type == TaskType.aiAnalysis && task.state == TaskRunState.queued && actions.contains(TaskAction.resume)) {
      widgets.add(TaskV4bPrimaryButton(label: '开始整理', onPressed: enabled ? () => _performAction(task, TaskAction.resume) : null));
    }
    if (allowDemoCompletion && task.state == TaskRunState.running && task.type != TaskType.sync) {
      widgets.add(
        TaskV4bPrimaryButton(
          label: '完成当前任务',
          onPressed: enabled
              ? () {
                  controller.completeTask(task.id);
                  onTaskCompleted?.call(task.type);
                }
              : null,
        ),
      );
    }
    if (actions.contains(TaskAction.resume) && task.state != TaskRunState.queued) {
      widgets.add(TaskV4bPrimaryButton(label: '继续整理', onPressed: enabled ? () => _performAction(task, TaskAction.resume) : null));
    }
    if (actions.contains(TaskAction.retry)) {
      widgets.add(TaskV4bPrimaryButton(label: '重试失败项', onPressed: enabled ? () => _performAction(task, TaskAction.retry) : null));
    }
    if (actions.contains(TaskAction.pause)) {
      widgets.add(TaskV4bSecondaryButton(label: '暂停任务', onPressed: enabled ? () => _performAction(task, TaskAction.pause) : null));
    }
    if (actions.contains(TaskAction.skipFailed)) {
      widgets.add(TaskV4bSecondaryButton(label: '跳过失败项', onPressed: enabled ? () => _performAction(task, TaskAction.skipFailed) : null));
    }
    if (actions.contains(TaskAction.cancel) || task.pendingCancellation) {
      widgets.add(
        TaskV4bSecondaryButton(
          label: task.pendingCancellation ? '核对取消结果' : '取消任务',
          dangerSoft: true,
          onPressed: enabled
              ? () => task.pendingCancellation ? _performAction(task, TaskAction.cancel) : _confirmCancel(context, task)
              : null,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < widgets.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          widgets[i],
        ],
      ],
    );
  }

  bool _canShowResult(TaskSummary task) =>
      onShowResult != null && task.state == TaskRunState.completed && (task.type == TaskType.copy || task.type == TaskType.sync || task.type == TaskType.aiAnalysis || task.type == TaskType.importIndex);

  void _performAction(TaskSummary task, TaskAction action) {
    if (!controller.canSubmitTaskWrites) return;
    final productionControl = onControl;
    if (productionControl != null) {
      unawaited(productionControl(task.id, action));
      return;
    }
    controller.performAction(task.id, action);
  }

  Future<void> _exportLog(BuildContext context, TaskSummary task) async {
    final export = onExportLog;
    if (export == null) return;
    try {
      final path = await export(task.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('日志已保存：$path')));
    } catch (error) {
      if (!context.mounted) return;
      final message = UserMessageMapper.fromError(error);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${message.title}：${message.message}')));
    }
  }

  Future<void> _confirmCancel(BuildContext context, TaskSummary task) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('取消任务？'),
        content: const Text('盒子会停止当前任务，已经完成的文件不会被删除。'),
        actions: [
          TextButton(
            key: const Key('task-cancel-continue'),
            onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(false),
            child: const Text('继续任务'),
          ),
          FilledButton(
            key: const Key('task-cancel-confirm'),
            onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(true),
            child: const Text('确认取消'),
          ),
        ],
      ),
    );
    if (approved == true) _performAction(task, TaskAction.cancel);
  }

  String _stateLabel(TaskSummary task) => task.pendingCancellation
      ? (task.roundCancellationState?.label ?? (task.roundStopping ? '正在停止' : '待确认'))
      : switch (task.state) {
          TaskRunState.running => '正在整理',
          TaskRunState.queued => '排队中',
          TaskRunState.paused => '已暂停',
          TaskRunState.completed => '已完成',
          TaskRunState.failed => '失败',
          TaskRunState.cancelled => '已取消',
        };

  static String _typeTitle(TaskType type) => switch (type) {
    TaskType.importIndex => '导入新照片',
    TaskType.aiAnalysis => '整理与认鸟',
    TaskType.copy => '存进硬盘',
    TaskType.fullBackup => '备份整张卡',
    TaskType.sync => '同步',
  };

  static String _formatTime(DateTime value) {
    final local = value.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.month}月${local.day}日 ${two(local.hour)}:${two(local.minute)}';
  }

  static String _count(int value) => value.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
}
