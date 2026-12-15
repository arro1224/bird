import 'package:aves/bird_companion/features/copy/domain/copy_job_presentation.dart';
import 'dart:async';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/core/widgets/empty_state.dart';
import 'package:aves/bird_companion/core/widgets/error_notice.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_repository.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:flutter/material.dart';
import 'package:aves/bird_companion/features/smart_follow/presentation/run/grouped_copy_history_page.dart';

/// 复制任务列表页（RC3，审计 P0-3）。
///
/// 通用任务中心不含 copy_jobs_v1 任务，不能复用，
/// 故独立成页（阶段 D 实施计划 §2.1）。
class CopyJobListPage extends StatefulWidget {
  const CopyJobListPage({super.key, this.repository});

  /// 测试注入；生产从 [BirdCompanionScope] 取 `copyJobRepository`。
  final CopyJobRepository? repository;

  @override
  State<CopyJobListPage> createState() => _CopyJobListPageState();
}

class _CopyJobListPageState extends State<CopyJobListPage> {
  final List<CopyJobListItem> _jobs = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _loadMoreFailed = false;
  String? _cursor;
  Object? _error;
  BirdCompanionDependencies? _dependencies;
  StreamSubscription<void>? _sessionSubscription;
  String? _deviceId;
  int _generation = 0;
  bool _continuousHistory = false;

  CopyJobRepository? get _repository => widget.repository ?? BirdCompanionScope.maybeOf(context)?.copyJobRepository;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.repository != null || _dependencies != null) return;
    final dependencies = BirdCompanionScope.maybeOf(context);
    if (dependencies == null) return;
    _dependencies = dependencies;
    _deviceId = dependencies.deviceSessionCubit.state.device?.id;
    _sessionSubscription = dependencies.copyJobRecovery.sessionRefreshes.listen((_) {
      if (!mounted) return;
      final device = dependencies.deviceSessionCubit.state.device?.id;
      if (device != _deviceId) {
        _continuousHistory = false;
        _jobs.clear();
        _hasMore = false;
        _deviceId = device;
      }
      if (_continuousHistory) {
        setState(() {}); // Keep the mounted grouped list across reconnects.
        return;
      }
      unawaited(_reload());
    });
  }

  @override
  void dispose() {
    ++_generation;
    unawaited(_sessionSubscription?.cancel());
    super.dispose();
  }

  bool get _readable => _dependencies == null || (_deviceId != null && _dependencies!.copyJobRecovery.canRead(_deviceId!));

  Future<void> _reload() async {
    final repository = _repository;
    final generation = ++_generation;
    if (!_readable) {
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = StateError('连接盒子后可继续读取复制任务。');
      });
      return;
    }
    if (repository == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _loadMoreFailed = false;
      _loadingMore = false;
    });
    try {
      final smartFollow = _dependencies?.smartFollowRepository;
      if (smartFollow != null) {
        final capabilities = await smartFollow.capabilities();
        if (!mounted || generation != _generation || !_readable) return;
        _continuousHistory = capabilities.copy.continuousQueueAvailable;
        if (_continuousHistory) {
          setState(() => _loading = false);
          return;
        }
      }
      final page = await repository.listJobs();
      if (!mounted || generation != _generation || !_readable) return;
      setState(() {
        _jobs
          ..clear()
          ..addAll(page.items);
        _hasMore = page.hasMore;
        _cursor = page.nextCursor;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final repository = _repository;
    if (repository == null || _loading || _loadingMore || !_hasMore || !_readable) return;
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
    });
    try {
      final page = await repository.listJobs(cursor: _cursor);
      if (!mounted || generation != _generation || !_readable) return;
      setState(() {
        _jobs.addAll(page.items);
        _hasMore = page.hasMore;
        _cursor = page.nextCursor;
        _loadingMore = false;
      });
    } catch (error) {
      // 失败置错误态、不自动重试：footer 重建循环会反复打后端（死循环）。
      if (!mounted || generation != _generation) return;
      setState(() {
        _loadingMore = false;
        _loadMoreFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = _repository;
    if (_continuousHistory && _dependencies != null) {
      return GroupedCopyHistoryPageView(
        key: ValueKey('grouped-history-$_deviceId'),
        repository: _dependencies!.smartFollowRepository,
        canRead: _readable,
        onOpenCopy: (id) async {
          await Navigator.of(context).pushNamed(BirdRoutes.copyJobDetail, arguments: CopyJobDetailArgs(id, deviceId: _deviceId));
        },
        onOpenSession: (id) async {
          await Navigator.of(context).pushNamed(BirdRoutes.smartFollowRun, arguments: SmartFollowRunArgs(id));
        },
      );
    }
    return Scaffold(
      backgroundColor: TaskUi.paper,
      appBar: AppBar(
        backgroundColor: TaskUi.paper,
        foregroundColor: TaskUi.ink,
        elevation: 0,
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: TaskUi.hair),
        ),
        title: const Text(
          '复制任务',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: TaskUi.ink),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: OutlinedButton.icon(
                onPressed: () => showTaskV4bHelpSheet(context),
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
      body: RefreshIndicator(
        onRefresh: _reload,
        child: _loading
            ? ListView(
                children: const [
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 64),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
              )
            : _error != null
            ? ListView(
                children: [
                  ErrorNotice(
                    title: UserMessageMapper.fromError(_error!).title,
                    message: UserMessageMapper.fromError(_error!).message,
                    onRetry: _reload,
                  ),
                ],
              )
            : repository == null
            ? ListView(
                children: const [
                  EmptyState(
                    icon: Icons.usb_off_outlined,
                    title: '未连接盒子',
                    message: '连接盒子后即可查看复制任务进度与结果。',
                  ),
                ],
              )
            : _jobs.isEmpty
            ? ListView(
                children: const [
                  EmptyState(
                    key: Key('copy-job-list-empty'),
                    icon: Icons.task_alt_outlined,
                    title: '还没有复制任务',
                    message: '在相册多选「复制所选」或任务首页发起复制后，进度会显示在这里。',
                  ),
                ],
              )
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: _jobs.length + (_hasMore ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index >= _jobs.length) {
                    if (_loadMoreFailed) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Center(
                          child: TextButton.icon(
                            key: const Key('copy-job-list-load-more-retry'),
                            onPressed: _loadMore,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('加载失败，点击重试'),
                          ),
                        ),
                      );
                    }
                    // 不得在 build 期同步触发：_loadMore 首行 setState 会
                    // 撞 "setState called during build"（任务超一页时必现）。
                    scheduleMicrotask(() {
                      if (mounted) unawaited(_loadMore());
                    });
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        ),
                      ),
                    );
                  }
                  final job = _jobs[index];
                  return _JobListTile(
                    job: job,
                    onTap: () async {
                      await Navigator.of(context).pushNamed(
                        BirdRoutes.copyJobDetail,
                        arguments: CopyJobDetailArgs(job.copyJobId, deviceId: _deviceId),
                      );
                      // 详情页可能已执行动作（取消/重试），返回后刷新列表。
                      if (mounted) await _reload();
                    },
                  );
                },
              ),
      ),
    );
  }
}

class _JobListTile extends StatelessWidget {
  const _JobListTile({required this.job, required this.onTap});

  final CopyJobListItem job;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stats = job.stats;
    final progress = stats == null ? null : CopyTaskProgress.fromStats(stats, job.state).summary(job.state);
    final isCancelled = job.state == CopyJobState.cancelled;
    final statusColor = _stateColor(job.state);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: TaskUi.gutter),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          job.isFullBackup ? '全量备份' : '照片复制',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: TaskUi.ink),
                        ),
                        if (progress != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            progress,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.muted),
                          ),
                        ],
                        if (job.createdAt != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            _formatDate(job.createdAt!),
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: TaskUi.muted),
                          ),
                        ],
                        if (job.state == CopyJobState.waitingForTarget || job.state == CopyJobState.waitingForSource) ...[
                          const SizedBox(height: 4),
                          Text(
                            job.state == CopyJobState.waitingForTarget ? '目标 U 盘已断开，请插回原目标盘。' : '相机卡已断开，请插回原相机卡。',
                            key: const Key('copy-job-list-waiting-hint'),
                            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: TaskUi.amber),
                          ),
                        ],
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
                        job.state.label,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: statusColor),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: TaskUi.hair),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime time) {
    final local = time.toLocal();
    return '${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}

Color _stateColor(CopyJobState state) => switch (state.wire) {
  'completed' => TaskUi.forest,
  'completed_with_errors' => TaskUi.amber,
  'failed' => TaskUi.danger,
  'waiting_for_source' || 'waiting_for_target' => TaskUi.amber,
  'cancelled' => TaskUi.muted,
  _ => TaskUi.forest,
};
