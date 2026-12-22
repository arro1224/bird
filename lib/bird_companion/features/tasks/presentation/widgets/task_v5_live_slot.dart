import 'dart:async';

import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_job_recovery.dart';
import 'package:aves/bird_companion/features/smart_follow/domain/smart_follow_models.dart';
import 'package:aves/bird_companion/features/smart_follow/data/smart_follow_repository.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';

/// V5 任务首页「原照片槽位」的实时进行中任务进度简卡。
///
/// 后台有复制 / 备份 / 边识别边复制任务在跑时，无缝替代 1+3 照片画廊，
/// 让用户在等待任务完成的同时继续操作下方的挑片与其余入口。
class TaskV5LiveTaskCard extends StatelessWidget {
  const TaskV5LiveTaskCard({
    super.key,
    required this.title,
    required this.statusLabel,
    required this.progressText,
    required this.subtitle,
    this.ratio,
    this.percentLabel,
    this.isWarning = false,
    this.extraRunningCount = 0,
    this.onTap,
  });

  final String title;
  final String statusLabel;
  final String progressText;
  final String subtitle;
  final double? ratio;
  final String? percentLabel;
  final bool isWarning;
  final int extraRunningCount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = isWarning ? TaskUi.amber : TaskUi.brandInk;
    final barColor = isWarning ? TaskUi.amber : TaskUi.brand;
    return Material(
      key: const Key('task-v5-live-task-slot'),
      color: TaskUi.band,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TaskUi.sep, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    isWarning ? Icons.pause_circle_outline_rounded : Icons.sync_rounded,
                    size: 18,
                    color: accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: TaskUi.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 19, color: accent),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      progressText,
                      key: const Key('task-v5-live-task-progress'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                        color: TaskUi.ink,
                        height: 1.15,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (percentLabel != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      percentLabel!,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: ratio?.clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: TaskUi.sep,
                  color: barColor,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        color: TaskUi.ink2,
                        height: 1.35,
                      ),
                    ),
                  ),
                  if (extraRunningCount > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      '+$extraRunningCount 个进行中',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: TaskUi.ink2,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 实时监听 RC3 复制任务与边识别边复制会话：
/// 有活跃任务时在「照片画廊槽位」实时展示进度简卡；无活跃任务时原样渲染 [fallback]。
class TaskV5LiveCopySlot extends StatefulWidget {
  const TaskV5LiveCopySlot({
    super.key,
    required this.recovery,
    required this.smartFollowRepository,
    required this.fallback,
    this.onActiveFinished,
    this.onCopyJobFinished,
  });

  final CopyJobRecovery recovery;
  final SmartFollowRepository smartFollowRepository;
  final Widget fallback;
  final VoidCallback? onActiveFinished;
  final ValueChanged<CopyJobDetail>? onCopyJobFinished;

  @override
  State<TaskV5LiveCopySlot> createState() => _TaskV5LiveCopySlotState();
}

class _TaskV5LiveCopySlotState extends State<TaskV5LiveCopySlot> {
  Timer? _pollTimer;
  String? _polledJobId;
  CopyJobDetail? _liveDetail;
  bool _fetching = false;
  bool _hadActiveJob = false;

  @override
  void initState() {
    super.initState();
    widget.recovery.addListener(_onSourceChanged);
    widget.recovery.store.addListener(_onSourceChanged);
    widget.smartFollowRepository.addListener(_onSourceChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncPolling());
  }

  @override
  void didUpdateWidget(TaskV5LiveCopySlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recovery != widget.recovery) {
      oldWidget.recovery.removeListener(_onSourceChanged);
      oldWidget.recovery.store.removeListener(_onSourceChanged);
      widget.recovery.addListener(_onSourceChanged);
      widget.recovery.store.addListener(_onSourceChanged);
    }
    if (oldWidget.smartFollowRepository != widget.smartFollowRepository) {
      oldWidget.smartFollowRepository.removeListener(_onSourceChanged);
      widget.smartFollowRepository.addListener(_onSourceChanged);
    }
    _syncPolling();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    widget.recovery.removeListener(_onSourceChanged);
    widget.recovery.store.removeListener(_onSourceChanged);
    widget.smartFollowRepository.removeListener(_onSourceChanged);
    super.dispose();
  }

  void _onSourceChanged() {
    if (!mounted) return;
    _syncPolling();
    setState(() {});
  }

  ({String device, String jobId})? _primaryActiveCopy() {
    final device = widget.recovery.currentDeviceId();
    if (device == null) return null;
    final active = widget.recovery.store
        .activeForDevice(device)
        .where((job) => !widget.recovery.isFollowChild(device, job.jobId))
        .toList(growable: false);
    if (active.isEmpty) return null;
    return (device: device, jobId: active.first.jobId);
  }

  void _syncPolling() {
    final active = _primaryActiveCopy();
    if (active == null) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _polledJobId = null;
      if (_liveDetail != null) {
        _liveDetail = null;
      }
      if (_hadActiveJob) {
        _hadActiveJob = false;
        widget.onActiveFinished?.call();
      }
      return;
    }
    _hadActiveJob = true;
    if (_polledJobId != active.jobId) {
      _polledJobId = active.jobId;
      _liveDetail = null;
      unawaited(_fetchLiveDetail(active.device, active.jobId));
    }
    _pollTimer ??= Timer.periodic(const Duration(milliseconds: 1500), (_) {
      if (!mounted || !TickerMode.valuesOf(context).enabled) return;
      final current = _primaryActiveCopy();
      if (current == null) {
        _syncPolling();
        return;
      }
      unawaited(_fetchLiveDetail(current.device, current.jobId));
    });
  }

  Future<void> _fetchLiveDetail(String deviceId, String jobId) async {
    if (_fetching || !mounted || !widget.recovery.canRead(deviceId)) return;
    _fetching = true;
    try {
      final detail = await widget.recovery.readJob(deviceId, jobId, trigger: 'task_home_live');
      if (!mounted || _polledJobId != jobId) return;
      await widget.recovery.store.remember(
        deviceId,
        detail.copyJobId,
        detail.state,
        stateVersion: detail.stateVersion,
      );
      if (!mounted) return;
      if (detail.state.isTerminal) {
        _liveDetail = null;
        widget.onCopyJobFinished?.call(detail);
        _syncPolling();
        setState(() {});
      } else {
        setState(() => _liveDetail = detail);
      }
    } catch (_) {
      // 轮询偶发波动静默保留上次进度，不打断用户挑片。
    } finally {
      _fetching = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.recovery.currentDeviceId();
    final activeCopies = device == null
        ? const <dynamic>[]
        : widget.recovery.store
              .activeForDevice(device)
              .where((job) => !widget.recovery.isFollowChild(device, job.jobId))
              .toList(growable: false);
    final activeFollows = widget.smartFollowRepository.knownSessions
        .where((s) => !s.isFinished)
        .toList(growable: false);

    if (activeCopies.isNotEmpty && device != null) {
      final first = activeCopies.first;
      final detail = _liveDetail?.copyJobId == first.jobId ? _liveDetail : null;
      final state = detail?.state ?? first.state;
      final stats = detail?.stats;
      final targetName = detail?.targetDevice?.displayName?.trim();
      final isBackup = detail?.isFullBackup == true;
      final title = isBackup
          ? (targetName != null && targetName.isNotEmpty ? '正在备份整张卡到 $targetName' : '正在备份整张卡')
          : (targetName != null && targetName.isNotEmpty ? '正在复制到 $targetName' : '正在复制到目标盘');

      final total = stats?.totalFiles ?? 0;
      final copied = stats?.copiedFiles ?? 0;
      final skipped = detail?.skippedDuplicateCount ?? stats?.skippedFiles ?? 0;
      final failed = stats?.failedFiles ?? 0;
      final planned = total > 0 ? (total - skipped).clamp(0, total) : 0;
      final isQueuedOrAcquiring = state == CopyJobState.queued || state == CopyJobState.acquiringTarget;
      final ratio = isQueuedOrAcquiring
          ? null
          : (planned > 0 ? ((copied + failed) / planned).clamp(0.0, 1.0) : null);
      final progressText = isQueuedOrAcquiring
          ? (planned > 0 ? '准备复制 $planned 个文件' : state.label)
          : (planned > 0 ? '已复制 $copied / $planned 个文件' : (copied > 0 ? '已复制 $copied 个文件' : state.label));
      final etaSeconds = stats?.etaSeconds;
      final subtitle = state.isWaitingDevice
          ? '请确认相机卡和目标盘已插稳 · 点此查看'
          : state == CopyJobState.paused
          ? '复制已暂停 · 点此继续，下方可照常挑片'
          : isQueuedOrAcquiring
          ? (skipped > 0 ? '跳过 $skipped 个重名 · 存完前先别拔卡，下方可继续挑片' : '正在准备写入 · 存完前先别拔卡，下方可继续挑片')
          : etaSeconds != null && etaSeconds > 0
          ? (skipped > 0
              ? '跳过 $skipped 个重名 · 预计还剩 ${_formatEta(etaSeconds)}，下方可继续挑片'
              : '预计还剩 ${_formatEta(etaSeconds)} · 存完前先别拔卡，下方可继续挑片')
          : (skipped > 0 ? '跳过 $skipped 个重名 · 存完前先别拔卡，下方可继续挑片' : '正在后台写入 · 存完前先别拔卡，下方可继续挑片');

      return TaskV5LiveTaskCard(
        title: title,
        statusLabel: state.label,
        progressText: progressText,
        percentLabel: null,
        ratio: ratio,
        isWarning: state == CopyJobState.paused || state.isWaitingDevice,
        extraRunningCount: (activeCopies.length - 1) + activeFollows.length,
        subtitle: subtitle,
        onTap: () => guardBirdNavigation(
          context,
          () => Navigator.of(context).pushNamed(
            BirdRoutes.copyJobDetail,
            arguments: CopyJobDetailArgs(first.jobId, deviceId: device),
          ),
        ),
      );
    }

    if (activeFollows.isNotEmpty) {
      final session = activeFollows.first;
      return _buildFollowCard(context, session, extraCount: activeFollows.length - 1);
    }

    return widget.fallback;
  }

  Widget _buildFollowCard(BuildContext context, SmartFollowSession session, {required int extraCount}) {
    final total = session.eligibleCount;
    final done = session.copiedAssetCount;
    final ratio = total > 0 ? (done / total).clamp(0.0, 1.0) : null;
    final progressText = total > 0 ? '已存 $done / $total 张' : '已识别 ${session.recognizedCount} 张';
    return TaskV5LiveTaskCard(
      title: '边识别边复制',
      statusLabel: session.state.label,
      progressText: progressText,
      percentLabel: ratio == null ? null : '${(ratio * 100).round()}%',
      ratio: ratio,
      isWarning: session.state.isWaiting,
      extraRunningCount: extraCount,
      subtitle: '后台自动随识别存入 · 下方可继续挑片',
      onTap: () => guardBirdNavigation(
        context,
        () => Navigator.of(context).pushNamed<void>(
          BirdRoutes.smartFollowRun,
          arguments: SmartFollowRunArgs(
            session.sessionId,
            recognitionJobId: session.recognitionJobId,
          ),
        ),
      ),
    );
  }
}

String _formatEta(int seconds) {
  if (seconds < 60) return '$seconds 秒';
  final minutes = (seconds / 60).ceil();
  return '约 $minutes 分钟';
}
