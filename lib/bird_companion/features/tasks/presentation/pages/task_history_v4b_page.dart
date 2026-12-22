import 'dart:async';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_repository.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_job_recovery.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_help_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum _HistoryFilter { all, retry, completed }

/// V5 以前的任务：统一收纳常规任务与复制任务，按「全部 / 待重试 / 已完成」清晰区分状态。
class TaskHistoryV4bPage extends StatefulWidget {
  const TaskHistoryV4bPage({
    super.key,
    required this.controller,
    this.onOpenTask,
    this.onOpenCurrentTask,
    this.onOpenCopyJobs,
    this.copyRecoveryBanner,
    this.copyJobRecovery,
    this.copyJobRepository,
  });

  final TaskExperienceController controller;
  final ValueChanged<String>? onOpenTask;
  final VoidCallback? onOpenCurrentTask;
  final VoidCallback? onOpenCopyJobs;
  final Widget? copyRecoveryBanner;
  final CopyJobRecovery? copyJobRecovery;
  final CopyJobRepository? copyJobRepository;

  @override
  State<TaskHistoryV4bPage> createState() => _TaskHistoryV4bPageState();
}

class _TaskHistoryV4bPageState extends State<TaskHistoryV4bPage> {
  _HistoryFilter _filter = _HistoryFilter.all;
  List<CopyJobListItem> _copyJobs = const [];
  bool _loadingCopyJobs = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_loadCopyJobs()));
  }

  CopyJobRepository? _resolveCopyRepository() =>
      widget.copyJobRepository ?? widget.copyJobRecovery?.repository ?? BirdCompanionScope.maybeOf(context)?.copyJobRepository;

  String? _resolveDeviceId() =>
      widget.copyJobRecovery?.currentDeviceId() ?? BirdCompanionScope.maybeOf(context)?.deviceSessionCubit.state.device?.id;

  Future<void> _loadCopyJobs() async {
    final repo = _resolveCopyRepository();
    if (repo == null || !mounted) return;
    final deviceId = _resolveDeviceId();
    final recovery = widget.copyJobRecovery;
    if (recovery != null && deviceId != null && !recovery.canRead(deviceId)) return;
    setState(() => _loadingCopyJobs = true);
    try {
      final page = await repo.listJobs();
      if (!mounted) return;
      final terminal = page.items.where((item) => !item.isFollowChild && item.state.isTerminal).toList(growable: false);
      setState(() => _copyJobs = terminal);
    } catch (_) {
      // 复制记录临时不可读时不阻断常规任务历史展示。
    } finally {
      if (mounted) setState(() => _loadingCopyJobs = false);
    }
  }

  Future<void> _openCopyJob(CopyJobListItem job) async {
    final deviceId = _resolveDeviceId();
    await guardBirdNavigation<void>(
      context,
      () => Navigator.of(context).pushNamed<void>(
        BirdRoutes.copyJobDetail,
        arguments: CopyJobDetailArgs(job.copyJobId, deviceId: deviceId),
      ),
    );
    if (!mounted) return;
    unawaited(_loadCopyJobs());
    unawaited(widget.copyJobRecovery?.recover());
  }

  List<_HistoryEntry> _buildEntries() {
    final entries = <_HistoryEntry>[];
    for (final job in _copyJobs) {
      final failed = job.stats?.failedFiles ?? 0;
      final copied = job.stats?.copiedFiles ?? 0;
      final skipped = job.stats?.skippedFiles ?? 0;
      final total = job.stats?.totalFiles ?? 0;
      final isRetry = job.state == CopyJobState.completedWithErrors || job.state == CopyJobState.failed;
      final isCancelled = job.state == CopyJobState.cancelled;
      final title = job.isFullBackup
          ? '备份整张卡'
          : (job.scopeWire == 'selected_assets' || job.scopeWire == 'filtered_assets' ? '复制精选照片' : '复制到目标盘');
      final timeText = job.createdAt != null ? _fmtTime(job.createdAt!) : null;
      final countParts = <String>[
        if (copied > 0) '已存 ${_fmtNum(copied)} 个文件' else if (total > 0) '共 ${_fmtNum(total)} 个文件',
        if (skipped > 0) '跳过 ${_fmtNum(skipped)} 个重名',
      ];
      final countLine = countParts.join(' · ');
      final subtitle = [
        if (timeText != null && timeText.isNotEmpty) timeText,
        if (countLine.isNotEmpty) countLine,
      ].join('\n');
      entries.add(
        _HistoryEntry(
          key: Key('task-record-copy-${job.copyJobId}'),
          title: title,
          subtitle: subtitle.isEmpty ? job.state.label : subtitle,
          timestamp: job.createdAt,
          isRetry: isRetry,
          isCancelled: isCancelled,
          statusLabel: isRetry ? (failed > 0 ? '$failed 个待重试' : '待重试') : (isCancelled ? '已取消' : '已完成'),
          onTap: () => unawaited(_openCopyJob(job)),
        ),
      );
    }
    final finishedTasks = widget.controller.tasks.where(
      (t) => t.state == TaskRunState.completed || t.state == TaskRunState.cancelled || t.state == TaskRunState.failed,
    );
    for (final task in finishedTasks) {
      final failed = task.failedCount ?? 0;
      final isRetry = failed > 0 || task.failureReason != null || task.state == TaskRunState.failed;
      final isCancelled = task.state == TaskRunState.cancelled;
      final title = task.type == TaskType.fullBackup
          ? '备份整张卡'
          : (task.sourceBatch?.trim().isNotEmpty == true ? task.sourceBatch!.trim() : _typeName(task.type));
      final unit = task.type == TaskType.fullBackup ? '个文件' : '张';
      final time = task.finishedAt == null ? null : _fmtTime(task.finishedAt!);
      final sub = [?time, '${_fmtNum(task.processed > 0 ? task.processed : task.total)} $unit'].join(' · ');
      entries.add(
        _HistoryEntry(
          key: Key('task-record-${task.id}'),
          title: title,
          subtitle: sub,
          timestamp: task.finishedAt,
          isRetry: isRetry,
          isCancelled: isCancelled,
          statusLabel: isRetry ? (failed > 0 ? '$failed 个待重试' : '待重试') : (isCancelled ? '已取消' : '已完成'),
          onTap: () {
            final open = widget.onOpenTask;
            if (open != null) {
              open(task.id);
              return;
            }
            widget.onOpenCurrentTask?.call();
          },
        ),
      );
    }
    entries.sort((a, b) {
      final at = a.timestamp?.millisecondsSinceEpoch ?? 0;
      final bt = b.timestamp?.millisecondsSinceEpoch ?? 0;
      return bt.compareTo(at);
    });
    return entries;
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      key: const Key('task-history-v4b-page'),
      backgroundColor: TaskUi.canvas,
      appBar: AppBar(
        backgroundColor: TaskUi.canvas,
        foregroundColor: TaskUi.ink,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        leadingWidth: 100,
        leading: TextButton.icon(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.chevron_left_rounded, size: 26),
          label: const Text('返回'),
          style: TextButton.styleFrom(
            foregroundColor: TaskUi.ink,
            minimumSize: const Size(0, TaskUi.minTouch),
            padding: const EdgeInsets.only(left: 4),
            textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
          ),
        ),
        centerTitle: true,
        title: const Text('以前的任务', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: TaskUi.ink)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              onPressed: () => showTaskV5HelpSheet(context, helpContext: TaskV5HelpContext.connected, onViewFiles: widget.onOpenCopyJobs),
              icon: const Icon(Icons.help_outline_rounded, size: 21, color: TaskUi.ink2),
              label: const Text('帮助'),
              style: TextButton.styleFrom(
                foregroundColor: TaskUi.ink2,
                minimumSize: const Size(0, TaskUi.minTouch),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
              ),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final all = _buildEntries();
          final retryItems = all.where((e) => e.isRetry).toList(growable: false);
          final finishedItems = all.where((e) => !e.isRetry).toList(growable: false);
          final completedItems = finishedItems.where((e) => !e.isCancelled).toList(growable: false);
          final cancelledItems = finishedItems.where((e) => e.isCancelled).toList(growable: false);
          final now = DateTime.now();
          bool isToday(_HistoryEntry e) {
            final ts = e.timestamp?.toLocal();
            return ts != null && ts.year == now.year && ts.month == now.month && ts.day == now.day;
          }

          final completedToday = completedItems.where(isToday).toList(growable: false);
          final completedEarlier = completedItems.where((e) => !isToday(e)).toList(growable: false);
          final isEmpty = switch (_filter) {
            _HistoryFilter.all => all.isEmpty,
            _HistoryFilter.retry => retryItems.isEmpty,
            _HistoryFilter.completed => finishedItems.isEmpty,
          };

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _HistoryStatusTabs(
                active: _filter,
                allCount: all.length,
                retryCount: retryItems.length,
                completedCount: finishedItems.length,
                hasCancelledOnly: completedItems.isEmpty && cancelledItems.isNotEmpty,
                hasCancelled: cancelledItems.isNotEmpty,
                onSelect: (next) => setState(() => _filter = next),
              ),
              if (_loadingCopyJobs) const LinearProgressIndicator(minHeight: 2, color: TaskUi.brand, backgroundColor: TaskUi.sep),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 4, TaskUi.gutter, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isEmpty)
                        _emptyState(_filter)
                      else if (_filter == _HistoryFilter.retry) ...[
                        _SectionHeading('待重试 · ${retryItems.length} 项', icon: Icons.error_rounded, color: TaskUi.danger),
                        for (final item in retryItems) _buildRow(item),
                      ] else ...[
                        if (_filter == _HistoryFilter.all && retryItems.isNotEmpty) ...[
                          _SectionHeading('待重试 · ${retryItems.length} 项', icon: Icons.error_rounded, color: TaskUi.danger),
                          for (final item in retryItems) _buildRow(item),
                        ],
                        if (completedToday.isNotEmpty) ...[
                          _SectionHeading('今天已完成 · ${now.month}月${now.day}日', icon: Icons.check_circle_outline_rounded, color: TaskUi.forest),
                          for (final item in completedToday) _buildRow(item),
                        ],
                        if (completedEarlier.isNotEmpty) ...[
                          _SectionHeading(
                            completedToday.isNotEmpty ? '更早已完成' : '已完成 · ${completedEarlier.length} 项',
                            icon: Icons.check_circle_outline_rounded,
                            color: TaskUi.forest,
                          ),
                          for (final item in completedEarlier) _buildRow(item),
                        ],
                        if (cancelledItems.isNotEmpty) ...[
                          _SectionHeading('已取消 · ${cancelledItems.length} 项', icon: Icons.cancel_outlined, color: TaskUi.muted),
                          for (final item in cancelledItems) _buildRow(item),
                        ],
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
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _emptyState(_HistoryFilter filter) {
    final (title, sub) = switch (filter) {
      _HistoryFilter.retry => ('没有待重试的任务', '全部任务记录均正常，无需重试'),
      _HistoryFilter.completed => ('还没有已完成的任务', '照片复制到目标盘后，记录会留在这里'),
      _HistoryFilter.all => ('还没有完成过任务', '挑完照片复制到目标盘后，记录会留在这里'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 72, 16, 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(color: TaskUi.band, shape: BoxShape.circle),
            child: const Icon(Icons.history_rounded, size: 32, color: TaskUi.ink3),
          ),
          const SizedBox(height: 16),
          Text(title, key: const Key('task-list-empty'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: TaskUi.ink)),
          const SizedBox(height: 8),
          Text(sub, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16.5, color: TaskUi.ink2, height: 1.45)),
        ],
      ),
    );
  }

  Widget _buildRow(_HistoryEntry item) {
    final statusColor = item.isRetry ? TaskUi.danger : (item.isCancelled ? TaskUi.muted : TaskUi.forest);
    final statusIcon = item.isRetry
        ? Icons.error_rounded
        : (item.isCancelled ? Icons.cancel_outlined : Icons.check_circle_outline_rounded);
    return Column(
      children: [
        InkWell(
          key: item.key,
          onTap: item.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: TaskUi.rowMinHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: TaskUi.ink)),
                        const SizedBox(height: 4),
                        Text(item.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, color: TaskUi.ink2, height: 1.35)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(statusIcon, size: 17, color: statusColor),
                      const SizedBox(width: 4),
                      Text(item.statusLabel, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: statusColor)),
                      const SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 20, color: item.isRetry ? TaskUi.danger : TaskUi.ink3),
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
    TaskType.copy => '复制到目标盘',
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
    return '${local.month}月${local.day}日 ${two(local.hour)}:${two(local.minute)}';
  }

  static String _fmtNum(int value) => value.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
}

class _HistoryEntry {
  const _HistoryEntry({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.timestamp,
    required this.isRetry,
    required this.isCancelled,
    required this.statusLabel,
    required this.onTap,
  });

  final Key key;
  final String title;
  final String subtitle;
  final DateTime? timestamp;
  final bool isRetry;
  final bool isCancelled;
  final String statusLabel;
  final VoidCallback onTap;
}

class _HistoryStatusTabs extends StatelessWidget {
  const _HistoryStatusTabs({
    required this.active,
    required this.allCount,
    required this.retryCount,
    required this.completedCount,
    this.hasCancelled = false,
    this.hasCancelledOnly = false,
    required this.onSelect,
  });

  final _HistoryFilter active;
  final int allCount;
  final int retryCount;
  final int completedCount;
  final bool hasCancelled;
  final bool hasCancelledOnly;
  final ValueChanged<_HistoryFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    final thirdBase = hasCancelledOnly ? '已取消' : (hasCancelled ? '已结束' : '已完成');
    return Container(
      decoration: const BoxDecoration(
        color: TaskUi.canvas,
        border: Border(top: BorderSide(color: TaskUi.sep), bottom: BorderSide(color: TaskUi.sep)),
      ),
      child: Row(
        children: [
          _tab(key: const Key('task-history-all'), label: allCount > 0 ? '全部 $allCount' : '全部', selected: active == _HistoryFilter.all, onTap: () => onSelect(_HistoryFilter.all)),
          _tab(
            key: const Key('task-history-problems'),
            label: retryCount > 0 ? '待重试 $retryCount' : '待重试',
            selected: active == _HistoryFilter.retry,
            alert: retryCount > 0,
            onTap: () => onSelect(_HistoryFilter.retry),
          ),
          _tab(
            key: const Key('task-history-completed'),
            label: completedCount > 0 ? '$thirdBase $completedCount' : thirdBase,
            selected: active == _HistoryFilter.completed,
            onTap: () => onSelect(_HistoryFilter.completed),
          ),
        ],
      ),
    );
  }

  Widget _tab({
    required Key key,
    required String label,
    required bool selected,
    bool alert = false,
    required VoidCallback onTap,
  }) {
    final activeColor = alert ? TaskUi.danger : TaskUi.brand;
    final textColor = selected ? (alert ? TaskUi.danger : TaskUi.ink) : (alert ? TaskUi.danger : TaskUi.ink2);
    return Expanded(
      child: InkWell(
        key: key,
        onTap: onTap,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: selected ? activeColor : Colors.transparent, width: 2.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (alert) ...[
                const Icon(Icons.error_rounded, size: 16, color: TaskUi.danger),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: selected || alert ? FontWeight.w700 : FontWeight.w500,
                    color: textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text, {this.icon, this.color});
  final String text;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 6),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 17, color: color ?? TaskUi.ink2),
          const SizedBox(width: 5),
        ],
        Text(text, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: color ?? TaskUi.ink2)),
      ],
    ),
  );
}
