import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// V4B 20 屏：以前的任务（纯宣纸发丝线台账 + 今天/更早日期分组）。
class TaskHistoryV4bPage extends StatefulWidget {
  const TaskHistoryV4bPage({
    super.key,
    required this.controller,
    this.onOpenTask,
    this.onOpenCurrentTask,
    this.onOpenCopyJobs,
    this.copyRecoveryBanner,
  });

  final TaskExperienceController controller;
  final ValueChanged<String>? onOpenTask;
  final VoidCallback? onOpenCurrentTask;
  final VoidCallback? onOpenCopyJobs;
  final Widget? copyRecoveryBanner;

  @override
  State<TaskHistoryV4bPage> createState() => _TaskHistoryV4bPageState();
}

class _TaskHistoryV4bPageState extends State<TaskHistoryV4bPage> {
  bool _onlyProblems = false;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      key: const Key('task-history-v4b-page'),
      backgroundColor: TaskUi.paper,
      appBar: AppBar(
        backgroundColor: TaskUi.paper,
        foregroundColor: TaskUi.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leadingWidth: 92,
        leading: TextButton.icon(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.chevron_left_rounded, size: 22),
          label: const Text('返回'),
          style: TextButton.styleFrom(
            foregroundColor: TaskUi.ink,
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.only(left: 6),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        centerTitle: true,
        title: const Text(
          '以前的任务',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: TaskUi.ink),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: TaskUi.hair),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: OutlinedButton.icon(
                onPressed: () => showTaskV4bHelpSheet(
                  context,
                  onViewFiles: widget.onOpenCopyJobs,
                ),
                icon: const Icon(Icons.help_outline_rounded, size: 18, color: TaskUi.ink),
                label: const Text('帮助'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: TaskUi.ink,
                  backgroundColor: TaskUi.surface,
                  side: const BorderSide(color: TaskUi.line, width: 1.2),
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final finished = widget.controller.tasks
              .where((t) => t.state == TaskRunState.completed || t.state == TaskRunState.cancelled || t.state == TaskRunState.failed)
              .toList(growable: false);
          final hasProblems = finished.any((t) => (t.failedCount ?? 0) > 0 || t.failureReason != null || t.state == TaskRunState.failed);
          final visible = _onlyProblems
              ? finished.where((t) => (t.failedCount ?? 0) > 0 || t.failureReason != null || t.state == TaskRunState.failed).toList(growable: false)
              : finished;
          final now = DateTime.now();
          final today = <TaskSummary>[];
          final earlier = <TaskSummary>[];
          for (final item in visible) {
            final ts = item.finishedAt?.toLocal();
            final isToday = ts != null && ts.year == now.year && ts.month == now.month && ts.day == now.day;
            if (isToday) {
              today.add(item);
            } else {
              earlier.add(item);
            }
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 4, TaskUi.gutter, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 48),
                    child: Center(
                      child: Text(
                        _onlyProblems ? '没有出过问题的任务' : '还没有完成过任务',
                        key: const Key('task-list-empty'),
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: TaskUi.muted),
                      ),
                    ),
                  )
                else ...[
                  if (today.isNotEmpty) ...[
                    _DateHeading('今天 · ${now.month}月${now.day}日'),
                    for (final item in today) _buildRow(item),
                  ],
                  if (earlier.isNotEmpty) ...[
                    _DateHeading(today.isNotEmpty ? '更早' : '全部记录'),
                    for (final item in earlier) _buildRow(item),
                  ],
                ],
                if (hasProblems) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _HistoryFilterChip(
                          key: const Key('task-history-all'),
                          label: '全部',
                          selected: !_onlyProblems,
                          onTap: () => setState(() => _onlyProblems = false),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _HistoryFilterChip(
                          key: const Key('task-history-problems'),
                          label: '只看有问题的',
                          selected: _onlyProblems,
                          onTap: () => setState(() => _onlyProblems = true),
                        ),
                      ),
                    ],
                  ),
                ],
                if (widget.controller.hasMoreTasks) ...[
                  const SizedBox(height: 12),
                  Center(
                    child: widget.controller.loadingMoreTasks
                        ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())
                        : TextButton.icon(
                            onPressed: widget.controller.loadMoreTasks,
                            icon: const Icon(Icons.expand_more_rounded),
                            label: const Text('加载更多任务', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    ),
  );

  Widget _buildRow(TaskSummary task) {
    final failed = task.failedCount ?? 0;
    final hasProblem = failed > 0 || task.failureReason != null || task.state == TaskRunState.failed;
    final isCancelled = task.state == TaskRunState.cancelled;
    final statusLabel = failed > 0
        ? '$failed 张没存'
        : task.state == TaskRunState.failed
        ? '失败'
        : isCancelled
        ? '已取消'
        : '已完成';
    final statusColor = hasProblem
        ? TaskUi.danger
        : isCancelled
        ? TaskUi.muted
        : TaskUi.forest;
    final title = task.type == TaskType.fullBackup
        ? '备份整张卡'
        : (task.sourceBatch?.trim().isNotEmpty == true ? task.sourceBatch!.trim() : _typeName(task.type));
    final unit = task.type == TaskType.fullBackup ? '个文件' : '张';
    final time = task.finishedAt == null ? null : _fmtTime(task.finishedAt!);
    final sub = [
      ?time,
      '${_fmtNum(task.processed > 0 ? task.processed : task.total)} $unit',
    ].join(' · ');

    return Column(
      children: [
        InkWell(
          key: Key('task-record-${task.id}'),
          onTap: () {
            final open = widget.onOpenTask;
            if (open != null) {
              open(task.id);
              return;
            }
            widget.onOpenCurrentTask?.call();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: TaskUi.rowMinHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: TaskUi.ink),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isCancelled ? Colors.transparent : statusColor,
                          border: isCancelled ? Border.all(color: TaskUi.muted, width: 1.5) : null,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        statusLabel,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: statusColor),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const Divider(height: 1, thickness: 1, color: TaskUi.hair),
      ],
    );
  }

  static String _typeName(TaskType type) => switch (type) {
    TaskType.importIndex => '导入新照片',
    TaskType.aiAnalysis => '整理与认鸟',
    TaskType.copy => '存进硬盘',
    TaskType.fullBackup => '备份整张卡',
    TaskType.sync => '同步',
  };

  static String _fmtTime(DateTime value) {
    final local = value.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final now = DateTime.now();
    if (local.year == now.year && local.month == now.month && local.day == now.day) {
      return '${two(local.hour)}:${two(local.minute)}';
    }
    return '${local.month}月${local.day}日';
  }

  static String _fmtNum(int value) => value.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
}

class _DateHeading extends StatelessWidget {
  const _DateHeading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: TaskUi.muted),
    ),
  );
}

class _HistoryFilterChip extends StatelessWidget {
  const _HistoryFilterChip({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Material(
      color: selected ? TaskUi.stage : TaskUi.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TaskUi.buttonRadius),
        side: BorderSide(color: selected ? TaskUi.stage : TaskUi.hair, width: 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(TaskUi.buttonRadius),
        onTap: onTap,
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: selected ? TaskUi.stageText : TaskUi.ink,
            ),
          ),
        ),
      ),
    ),
  );
}
