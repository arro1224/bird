import 'dart:async';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/core/widgets/error_notice.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_repository.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_timeline.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_presentation.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_job_detail_cubit.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_metadata_page.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/copy_job_timeline.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/copy_v4b_api_helpers.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_design_components.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_help_sheet.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_home_sections.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class CopyJobDetailPage extends StatefulWidget {
  const CopyJobDetailPage({super.key, required this.copyJobId, this.deviceId, this.createdJob, this.repository, this.deviceReader, this.canRead, this.sessionRecovering, this.sessionWrongDevice, this.onReconnect});

  final String copyJobId;
  final String? deviceId;
  final CopyJobSummary? createdJob;
  final CopyJobRepository? repository;
  final Future<CopyDeviceList> Function()? deviceReader;

  /// 测试/嵌入方可注入；生产从 DeviceSessionCubit 推导。
  final bool Function()? canRead;
  final bool Function()? sessionRecovering;
  final bool Function()? sessionWrongDevice;
  final Future<bool> Function()? onReconnect;

  @override
  State<CopyJobDetailPage> createState() => _CopyJobDetailPageState();
}

class _CopyJobDetailPageState extends State<CopyJobDetailPage> {
  String? _deviceId;

  @override
  void didUpdateWidget(CopyJobDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.copyJobId != widget.copyJobId || oldWidget.deviceId != widget.deviceId) _deviceId = null;
  }

  @override
  Widget build(BuildContext context) {
    // Resolve inherited dependencies before provider.create, never inside it.
    final dependencies = widget.repository == null ? BirdCompanionScope.maybeOf(context) : null;
    final repository = widget.repository ?? dependencies!.copyJobRepository;
    _deviceId ??= widget.deviceId ?? dependencies?.deviceSessionCubit.state.device?.id;
    final deviceId = _deviceId;
    final jobId = widget.copyJobId;
    return BlocProvider<CopyJobDetailCubit>(
      key: ValueKey((jobId, deviceId, repository)),
      create: (_) => CopyJobDetailCubit(
        repository,
        copyJobId: jobId,
        deviceId: deviceId,
        deviceReader: widget.deviceReader ?? dependencies?.copyRepository.devices,
        dataChanges: dependencies?.dataChangeBus,
        activeJobs: dependencies?.activeCopyJobs,
        diagnostics: dependencies?.copyDiagnostics,
        detailReader: dependencies == null ? null : (trigger) => dependencies.copyJobRecovery.readJob(deviceId ?? '', jobId, trigger: trigger),
        canRead: widget.canRead ?? (dependencies == null ? null : () => deviceId != null && dependencies.copyJobRecovery.canRead(deviceId)),
        sessionRefreshes: dependencies?.copyJobRecovery.sessionRefreshes,
        sessionRecovering:
            widget.sessionRecovering ??
            (dependencies == null
                ? null
                : () {
                    final session = dependencies.deviceSessionCubit.state;
                    return session.isVerifying && (deviceId == null || session.device?.id == deviceId);
                  }),
        sessionWrongDevice:
            widget.sessionWrongDevice ??
            (dependencies == null
                ? null
                : () {
                    final session = dependencies.deviceSessionCubit.state;
                    return session.isConnected && deviceId != null && session.device?.id != deviceId;
                  }),
        onReconnect: widget.onReconnect ?? (dependencies == null ? null : () => dependencies.deviceSessionCubit.verifySavedSession(expectedDeviceId: deviceId, restart: true, intent: 'copy_retry')),
      ),
      child: _CopyJobDetailView(
        createdJob: widget.createdJob,
        v4bRepository: repository is CopyV4bExtensionRepository ? repository as CopyV4bExtensionRepository : null,
      ),
    );
  }
}

class _CopyJobDetailView extends StatefulWidget {
  const _CopyJobDetailView({this.createdJob, this.v4bRepository});
  final CopyJobSummary? createdJob;
  final CopyV4bExtensionRepository? v4bRepository;

  @override
  State<_CopyJobDetailView> createState() => _CopyJobDetailViewState();
}

class _CopyJobDetailViewState extends State<_CopyJobDetailView> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    context.read<CopyJobDetailCubit>().startPolling(foreground: lifecycle == null || lifecycle == AppLifecycleState.resumed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    context.read<CopyJobDetailCubit>().setForeground(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CopyJobDetailCubit>();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: TaskUi.canvas,
        body: BlocConsumer<CopyJobDetailCubit, CopyJobDetailState>(
          listener: (context, state) {
            final notice = state.notice;
            if (notice != null) {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(notice)));
              cubit.consumeNotice();
            }
          },
          builder: (context, state) {
            final recovering = cubit.recovering;
            if (state.detail == null) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _CopyDetailV5TopBar(
                    title: '存盘进度',
                    onBack: () => Navigator.of(context).maybePop(),
                    onHelp: () => showTaskV5HelpSheet(context, helpContext: TaskV5HelpContext.copy),
                  ),
                  const Divider(height: 1, thickness: 1, color: TaskUi.sep),
                  Expanded(
                    child: state.loading && state.error == null
                        ? const Center(child: CircularProgressIndicator(color: TaskUi.brand))
                        : _FirstLoadErrorView(
                            jobId: cubit.copyJobId,
                            recovering: recovering,
                            title: recovering
                                ? '正在恢复连接/同步任务状态'
                                : !cubit.deviceAvailable
                                ? cubit.wrongDevice
                                      ? '当前连接的是另一个盒子'
                                      : '请连接原盒子'
                                : state.jobMissing
                                ? '任务已不存在或已被清理'
                                : state.error == null
                                ? '正在读取任务'
                                : UserMessageMapper.fromError(state.error!).title,
                            message: recovering
                                ? '复制可能仍在盒子端继续，正在重新连接并同步最新进度。'
                                : !cubit.deviceAvailable
                                ? cubit.wrongDevice
                                      ? '检测到当前连接的不是创建此任务的盒子，请切回原盒子后重试。'
                                      : '连接创建此任务的盒子后，将自动继续读取进度。'
                                : state.error == null
                                ? '正在读取盒子上的任务状态。'
                                : UserMessageMapper.fromError(state.error!).message,
                            automatic: recovering || (!state.jobMissing && cubit.deviceAvailable),
                            onRetry: cubit.retryConnection,
                            createdJob: widget.createdJob,
                          ),
                  ),
                ],
              );
            }
            return _DetailView(
              state: state,
              v4bRepository: widget.v4bRepository,
              deviceAvailable: cubit.deviceAvailable,
              recovering: recovering,
              onRefresh: cubit.load,
              onRetryConnection: cubit.retryConnection,
              onRetrySupplemental: cubit.retrySupplemental,
              onAction: cubit.act,
              onLoadMoreFailed: cubit.loadMoreFailedItems,
              sourceMissing: state.detail!.errorCode == 'COPY_SOURCE_NOT_PRESENT' || _knownOffline(state.detail!.sourceDevice, state.sourceNameSnapshot, state.devices, state.devicesFresh),
              targetMissing: state.detail!.errorCode == 'COPY_TARGET_NOT_PRESENT' || _knownOffline(state.detail!.targetDevice, state.targetNameSnapshot, state.devices, state.devicesFresh),
            );
          },
        ),
      ),
    );
  }
}

/// 安全回到当前 Tab 的任务首页，避免误 pop 根路由导致 `_history.isNotEmpty` 断言失败。
void _returnToTaskHome(BuildContext context) {
  final navigator = Navigator.of(context);
  if (!navigator.canPop()) return;
  navigator.popUntil((route) => route.isFirst);
}

/// Only explicit offline rows certify removal; a storage provider may filter
/// busy devices from an otherwise fresh list.
bool _knownOffline(CopyJobDeviceSnapshot? snapshot, CopyJobDeviceSnapshot? retained, List<StorageDeviceSummary> devices, bool fresh) {
  final id = retained?.mediaId ?? snapshot?.mediaId;
  if (id == null || !fresh) return false;
  return devices.where((device) => device.mediaId == id).firstOrNull?.online == false;
}

/// v10 问题 4：回前台/会话恢复时先显示恢复中，不闪红条。
class _RecoveringNotice extends StatelessWidget {
  const _RecoveringNotice({this.onRetry});

  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('copy-job-recovering'),
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.amberLight,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.warning.withValues(alpha: .4)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2.2, color: AppColors.warning),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '正在恢复连接/同步任务状态',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink),
              ),
              const SizedBox(height: 2),
              const Text('复制可能仍在盒子端继续，恢复后会自动同步最新进度。', style: TextStyle(fontSize: 12, color: AppColors.inkMuted)),
              if (onRetry != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('copy-job-recovering-retry'),
                    onPressed: onRetry,
                    child: const Text('重试连接'),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Scheduling belongs to the Cubit, so loading/error rebuilds cannot reset it.
class _FirstLoadErrorView extends StatelessWidget {
  const _FirstLoadErrorView({required this.jobId, required this.title, required this.message, required this.automatic, required this.onRetry, this.createdJob, this.recovering = false});
  final String jobId, title, message;
  final bool automatic, recovering;
  final Future<void> Function() onRetry;
  final CopyJobSummary? createdJob;

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      if (recovering) _RecoveringNotice(onRetry: onRetry) else ErrorNotice(title: title, message: message, onRetry: onRetry),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Text('任务编号 $jobId', style: const TextStyle(color: AppColors.inkMuted, fontSize: 12.5)),
      ),
      if (createdJob != null)
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Text('任务已创建；创建时状态：${CopyJobState.fromWire(createdJob!.state).label}。当前进度正在读取。'),
        ),
      if (automatic)
        const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: Text('盒子上的任务可能仍在继续，将自动重试读取进度；也可手动重试。', style: TextStyle(color: AppColors.inkMuted, fontSize: 12.5)),
        ),
      TextButton(onPressed: () => Navigator.of(context).pushReplacementNamed(BirdRoutes.copyJobs), child: const Text('查看复制任务列表')),
    ],
  );
}

class _DetailView extends StatelessWidget {
  const _DetailView({
    required this.state,
    this.v4bRepository,
    required this.deviceAvailable,
    required this.recovering,
    required this.onRefresh,
    required this.onRetryConnection,
    required this.onRetrySupplemental,
    required this.onAction,
    required this.onLoadMoreFailed,
    this.sourceMissing = false,
    this.targetMissing = false,
  });
  final CopyJobDetailState state;
  final CopyV4bExtensionRepository? v4bRepository;
  final bool deviceAvailable, recovering, sourceMissing, targetMissing;
  final Future<void> Function() onRefresh, onRetryConnection, onRetrySupplemental;
  final ValueChanged<CopyAllowedAction> onAction;
  final VoidCallback onLoadMoreFailed;

  @override
  Widget build(BuildContext context) {
    final detail = state.detail!;
    final progress = _progressFor(detail, state.report);
    final retryInCard = detail.state == CopyJobState.failed || (progress.failed ?? 0) > 0
        ? detail.allowedActions.contains(CopyAllowedAction.retryFailed)
        : false;
    final partial = state.report?.isPartialSuccess ?? false;
    final done = detail.state == CopyJobState.completed && !partial;
    final rawTargetLabel = detail.targetDeviceLabel?.trim().isNotEmpty == true
        ? detail.targetDeviceLabel!.trim()
        : (state.report?.targetDeviceLabel?.trim().isNotEmpty == true ? state.report!.targetDeviceLabel!.trim() : null);
    final targetName =
        rawTargetLabel ??
        copyTaskDeviceName(
          source: false,
          snapshot: state.targetNameSnapshot ?? detail.targetDevice,
          reportSnapshot: state.report?.targetDevice,
          devices: state.devices,
          devicesFresh: state.devicesFresh,
        );
    final targetFolderPath = detail.targetFolderPath?.trim().isNotEmpty == true
        ? detail.targetFolderPath!.trim()
        : (state.report?.targetFolderPath?.trim().isNotEmpty == true ? state.report!.targetFolderPath!.trim() : null);
    final skippedDuplicateCount = detail.skippedDuplicateCount ?? state.report?.skippedDuplicateCount;
    final estimatedCopyBytes = detail.estimatedCopyBytes ?? state.report?.estimatedCopyBytes;
    final statsTotalBytes = detail.stats?.totalBytes ?? state.report?.totalBytes;
    final showSelectedTotalBytes = statsTotalBytes != null &&
        statsTotalBytes > 0 &&
        estimatedCopyBytes != null &&
        (statsTotalBytes - estimatedCopyBytes).abs() > 1024 * 1024;
    const unit = '个文件';
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          _StateHeader(
            detail: detail,
            state: state,
            v4bRepository: v4bRepository,
            deviceAvailable: deviceAvailable,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 14, TaskUi.gutter, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _WaitingBanner(
                  state: detail.state,
                  errorMessage: detail.errorMessage,
                  copiedCount: progress.copied,
                  targetName: targetName,
                ),
                if (detail.state.isTerminal)
                  _TerminalOutcomeSummaryCard(
                    detail: detail,
                    progress: progress,
                    skippedDuplicateCount: skippedDuplicateCount,
                    failedItems: state.failedItems,
                    targetName: targetName,
                  ),
                _FailureCard(
                  detail: detail,
                  report: state.report,
                  failedItems: state.failedItems,
                  loadingFailedItems: detail.state.isTerminal && !state.failedItemsLoaded && state.failedItemsError == null && state.failedItems.isEmpty,
                  acting: state.acting || !deviceAvailable || state.jobMissing,
                  onAction: onAction,
                ),
                if (recovering)
                  _RecoveringNotice(onRetry: onRetryConnection)
                else if (state.error != null)
                  ErrorNotice(
                    title: state.jobMissing
                        ? '任务已不存在或已被清理'
                        : deviceAvailable
                        ? '暂时无法读取最新进度'
                        : '请连接原盒子',
                    message: '以上为最后一次读取的状态。连接创建此任务的盒子后可继续读取。',
                    onRetry: deviceAvailable ? onRefresh : onRetryConnection,
                  ),
                if (!done || detail.state.isTerminal) ...[
                  TaskV4bHairlineRow(
                    key: const Key('copy-job-v4b-ledger-target'),
                    label: detail.isFullBackup ? '备份到' : '存到哪块盘',
                    value: targetName,
                    subtitle: targetFolderPath,
                  ),
                  if (skippedDuplicateCount != null)
                    TaskV4bHairlineRow(
                      key: const Key('copy-job-v4b-ledger-skipped'),
                      label: '重名跳过',
                      value: '$skippedDuplicateCount $unit',
                    ),
                  if (estimatedCopyBytes != null && estimatedCopyBytes > 0)
                    TaskV4bHairlineRow(
                      key: const Key('copy-job-v4b-ledger-size'),
                      label: '本次预计写入',
                      value: formatV4bStorageBytes(estimatedCopyBytes),
                      subtitle: showSelectedTotalBytes ? '所选文件总量 ${formatV4bStorageBytes(statsTotalBytes)}' : null,
                    ),
                  if (!done)
                    TaskV4bHairlineRow(
                      label: '任务状态',
                      value: detail.state.label,
                    ),
                  const SizedBox(height: 18),
                ],
                _ActionsSection(
                  detail: detail,
                  targetName: targetName,
                  acting: state.acting || !deviceAvailable || state.jobMissing,
                  onAction: onAction,
                  sourceMissing: sourceMissing,
                  targetMissing: targetMissing,
                  excluded: {
                    if (retryInCard) CopyAllowedAction.retryFailed,
                    // 顶部完成卡片已提供 V5 一键「安全移除 <盘名>」主操作，避免下方重复出现。
                    if (done && v4bRepository != null) ...{
                      CopyAllowedAction.safeRemoveTarget,
                      CopyAllowedAction.safeRemoveSource,
                    },
                  },
                ),
                if (detail.state.isTerminal && !done && !(detail.state == CopyJobState.failed || (progress.failed ?? 0) > 0)) ...[
                  const SizedBox(height: 14),
                  TaskV4bPrimaryButton(
                    key: const Key('copy-job-v4b-finish-home'),
                    label: '返回任务页',
                    onPressed: () => _returnToTaskHome(context),
                  ),
                ],
                if (detail.parentSessionId != null) ...[
                  const SizedBox(height: 10),
                  TaskV4bSecondaryButton(
                    key: const Key('copy-open-parent-session'),
                    label: '查看所属智能复制主任务',
                    onPressed: deviceAvailable ? () => Navigator.of(context).pushNamed(BirdRoutes.smartFollowRun, arguments: detail.parentSessionId) : null,
                  ),
                ],
                if (state.eventsError != null || state.reportError != null || state.failedItemsError != null) ...[
                  const SizedBox(height: 12),
                  ErrorNotice(
                    title: '有一部分信息暂时读不到',
                    message: '任务本身不受影响，稍后会自动重试读取。',
                    onRetry: onRetrySupplemental,
                  ),
                ],
                const SizedBox(height: 16),
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(top: 8, bottom: 16),
                    title: const Text(
                      '查看详细记录',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: TaskUi.muted),
                    ),
                    children: [
                      if (detail.state.isTerminal && deviceAvailable && BirdCompanionScope.maybeOf(context) != null)
                        Builder(
                          builder: (context) {
                            final deps = BirdCompanionScope.of(context);
                            String? contextKey() => deps.deviceSessionCubit.state.isConnected ? '${deps.deviceSessionCubit.state.device?.id}|${deps.apiClient.baseUri}|${deps.smartFollowRepository.deviceGeneration}' : null;
                            final key = contextKey();
                            if (key == null) return const SizedBox.shrink();
                            return CopyMetadataEntry(
                              key: ValueKey(('copy-metadata', detail.copyJobId, key)),
                              createController: () => CopyMetadataController(client: deps.apiClient, storage: deps.cache, copyJobId: detail.copyJobId, deviceKey: key, currentKey: contextKey, expectedTargetMediaId: detail.targetDevice?.mediaId),
                            );
                          },
                        ),
                      _ProgressCard(detail: detail, report: state.report),
                      const SizedBox(height: 12),
                      CopyJobTimeline(
                        timeline: CopyTimeline.compute(state: detail.state, stats: detail.stats, report: state.report, reviewExportEnabled: detail.reviewExportEnabled, events: state.events),
                      ),
                      const SizedBox(height: 12),
                      _DeviceSnapshotCard(detail: detail, report: state.report, devices: state.devices, devicesFresh: state.devicesFresh, sourceSnapshot: state.sourceNameSnapshot, targetSnapshot: state.targetNameSnapshot),
                      if (state.failedItems.isNotEmpty || detail.state.isTerminal) ...[
                        const SizedBox(height: 12),
                        _FailedItemsSection(state: state, onLoadMore: onLoadMoreFailed),
                      ],
                      if (state.report != null) ...[
                        const SizedBox(height: 12),
                        _ReportCard(report: state.report!, taskState: detail.state, timing: CopyTaskTiming.forTask(detail, state.report)),
                      ],
                      const SizedBox(height: 12),
                      _EventsSection(state: state),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WaitingBanner extends StatelessWidget {
  const _WaitingBanner({
    required this.state,
    this.errorMessage,
    this.copiedCount,
    this.targetName,
  });

  final CopyJobState state;
  final String? errorMessage;
  final int? copiedCount;
  final String? targetName;

  /// 等待态是资源可恢复状态，不是任务失败。文案按 `07_状态与错误提示规范` §3 改写：
  /// 说清「为什么停」「插回去会怎样」，不再复述盒子内部的等待语。
  ({String title, String line}) get _copy => switch (state.wire) {
    'waiting_for_source' => (title: '相机卡被拔出来了', line: '插回去会自动接着复制。'),
    'waiting_for_target' => (title: '移动硬盘被拔出来了', line: '插回去会自动接着复制。'),
    'waiting_for_storage' => (title: '盒子暂时读不到存储', line: '正在等它回来，插好以后会自动接着复制。'),
    'pause_requested' => (title: '马上暂停', line: '当前文件完成后就停下来，已存好的副本会保留。'),
    'cancel_requested' => (
      title: '正在停止',
      line: '正在停止，请勿拔出相机卡或${targetName?.trim().isNotEmpty == true ? ' ${targetName!.trim()}' : ' U 盘'}。已复制的副本会保留，最终数量以设备返回为准。',
    ),
    _ => (title: '等待设备', line: '插回去会自动接着复制。'),
  };

  @override
  Widget build(BuildContext context) {
    // 只有等待类状态才出这条横幅；失败态由 `_FailureCard` 自己说清楚。
    final known = {
      'waiting_for_source',
      'waiting_for_target',
      'waiting_for_storage',
      'pause_requested',
      'cancel_requested',
    }.contains(state.wire);
    if (!known) return const SizedBox.shrink();
    final copy = _copy;
    // 停止中不把过程数当最终结果展示，避免与设备最终回报冲突。
    final saved = state.wire == 'cancel_requested'
        ? null
        : ((copiedCount ?? 0) > 0 ? '已经复制好的 $copiedCount 个文件在目标盘里。' : null);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: const BoxDecoration(
        color: TaskUi.amberBand,
        borderRadius: BorderRadius.all(Radius.circular(10)),
        border: Border(left: BorderSide(color: TaskUi.amber, width: 3.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.usb_off_outlined, color: TaskUi.amber, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  copy.title,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: TaskUi.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  copy.line,
                  style: const TextStyle(fontSize: 14.5, height: 1.4, color: TaskUi.ink2),
                ),
                if (saved != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    saved,
                    style: const TextStyle(fontSize: 14, height: 1.4, color: TaskUi.brandInk, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 终态首屏结果明细卡：让用户一眼看懂复制成功、重名跳过、失败/未处理数量。
class _TerminalOutcomeSummaryCard extends StatelessWidget {
  const _TerminalOutcomeSummaryCard({
    required this.detail,
    required this.progress,
    required this.skippedDuplicateCount,
    required this.failedItems,
    required this.targetName,
  });

  final CopyJobDetail detail;
  final CopyTaskProgress progress;
  final int? skippedDuplicateCount;
  final List<CopyJobItem> failedItems;
  final String targetName;

  @override
  Widget build(BuildContext context) {
    final copied = progress.copied ?? 0;
    final skipped = skippedDuplicateCount ?? progress.skipped ?? 0;
    final failed = progress.failed ?? 0;
    final total = progress.total ?? (copied + skipped + failed);
    final unprocessed = progress.unprocessed ?? (total - copied - skipped - failed).clamp(0, total);
    final isCancelled = detail.state == CopyJobState.cancelled;
    final hasHashFailure = failedItems.any(
      (item) => (item.errorCode ?? '').toUpperCase().contains('HASH') || item.failureText.contains('校验'),
    );
    final thirdLabel = isCancelled && failed == 0
        ? '未处理'
        : hasHashFailure
        ? '校验失败'
        : '复制失败';
    final thirdCount = isCancelled && failed == 0 ? unprocessed : failed;
    final thirdColor = failed > 0 ? TaskUi.danger : TaskUi.ink2;

    return Container(
      key: const Key('copy-job-v5-result-summary'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: TaskUi.band,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: TaskUi.sep, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                detail.isFullBackup ? '备份结果' : '复制结果',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: TaskUi.ink),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '目标盘 · $targetName',
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: TaskUi.ink2),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isCancelled
                ? '停止前共检查 $total 个文件，已存好的副本保留在目标盘'
                : '已处理 ${progress.processed ?? total} 个文件',
            style: const TextStyle(fontSize: 15.5, color: TaskUi.ink2),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _statColumn('$copied', '复制成功', TaskUi.brandInk, const Key('copy-summary-copied'))),
              Expanded(child: _statColumn('$skipped', '重名跳过', TaskUi.ink2, const Key('copy-summary-skipped'))),
              Expanded(child: _statColumn('$thirdCount', thirdLabel, thirdColor, const Key('copy-summary-third'))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statColumn(String value, String label, Color color, Key valueKey) => Column(
    children: [
      Text(
        value,
        key: valueKey,
        style: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: color,
          height: 1.1,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      const SizedBox(height: 4),
      Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: TaskUi.ink2),
      ),
    ],
  );
}

/// 错误四段式（`07` 规范 §2）：哪里错 → 为什么 → 数据安全吗 → 怎么办。
///
/// 首屏直接展示具体失败文件名和人话原因，不让用户去翻日志才能决定是否重试。
class _FailureCard extends StatelessWidget {
  const _FailureCard({
    required this.detail,
    this.report,
    this.failedItems = const [],
    this.loadingFailedItems = false,
    required this.acting,
    required this.onAction,
  });

  final CopyJobDetail detail;
  final CopyReport? report;
  final List<CopyJobItem> failedItems;
  final bool loadingFailedItems;
  final bool acting;
  final ValueChanged<CopyAllowedAction> onAction;

  String _itemHeadline(CopyJobItem item) {
    final rawName = (item.targetFilename?.trim().isNotEmpty == true
            ? item.targetFilename!.trim()
            : item.sourceRelativePath?.trim().isNotEmpty == true
            ? item.sourceRelativePath!.trim().split('/').last
            : item.copyItemId);
    final code = (item.errorCode ?? '').toUpperCase();
    if (code.contains('HASH') || item.failureText.contains('校验')) {
      return '$rawName 未通过校验';
    }
    return '$rawName 复制失败';
  }

  String _itemExplain(CopyJobItem item) {
    final code = (item.errorCode ?? '').toUpperCase();
    if (code.contains('HASH') || item.failureText.contains('校验')) {
      return '副本与原片不一致。请保留相机卡上的原片，重新复制这个文件。';
    }
    if (code.contains('SPACE') || code.contains('ENOSPC')) {
      return '目标盘剩余空间不足，腾出空间或换盘后可重试。';
    }
    final text = item.failureText.trim();
    return text.isNotEmpty ? text : '文件未能完整写入，可重新复制。';
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progressFor(detail, report);
    final failed = progress.failed;
    final copied = progress.copied;
    final retryAction = detail.allowedActions.contains(CopyAllowedAction.retryFailed) ? CopyAllowedAction.retryFailed : null;
    final show = detail.state == CopyJobState.failed || (failed ?? 0) > 0;
    if (!show) return const SizedBox.shrink();
    final previewFailed = failedItems.take(3).toList(growable: false);
    final extraFailedCount = loadingFailedItems ? 0 : (failed ?? failedItems.length) - previewFailed.length;
    final title = previewFailed.length == 1
        ? _itemHeadline(previewFailed.first)
        : (failed ?? 0) > 0
        ? '有 $failed 个文件未能复制成功'
        : '这次复制没能全部完成';
    final why = previewFailed.length == 1
        ? _itemExplain(previewFailed.first)
        : previewFailed.isNotEmpty
        ? previewFailed.map((item) => '${_itemHeadline(item)}：${_itemExplain(item)}').join('\n')
        : loadingFailedItems
        ? '正在读取失败文件明细…'
        : _failureReason(detail, failed);
    final saved = (copied ?? 0) > 0 ? '已复制成功的 $copied 个文件在目标盘里，相机卡上的原片未改动。' : '相机卡上的原片都在，没有丢。';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      key: const Key('copy-job-failure-reason'),
      decoration: BoxDecoration(
        color: TaskUi.dangerBand,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TaskV4bLeftAnchorError(title: title, detail: why),
          if (extraFailedCount > 0) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Text(
                '另有 $extraFailedCount 个失败文件，可展开下方「查看详细记录」核对清单。',
                style: const TextStyle(fontSize: 14.5, color: TaskUi.ink2),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Text(
              saved,
              key: const Key('copy-job-failure-safe'),
              style: const TextStyle(fontSize: 15.5, height: 1.4, fontWeight: FontWeight.w600, color: TaskUi.brandInk),
            ),
          ),
          if (retryAction != null) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: TaskUi.primaryButtonHeight,
              child: FilledButton(
                key: const Key('copy-job-failure-retry'),
                onPressed: acting ? null : () => onAction(retryAction),
                style: FilledButton.styleFrom(
                  backgroundColor: TaskUi.brand,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                child: Text((failed ?? 0) > 0 ? '只重试这 $failed 个文件' : '只重试失败的文件'),
              ),
            ),
          ],
          const SizedBox(height: 10),
          TaskV4bSecondaryButton(
            key: const Key('copy-job-v4b-finish-home'),
            label: '稍后处理，返回任务页',
            onPressed: () => _returnToTaskHome(context),
          ),
        ],
      ),
    );
  }
}

/// 为什么失败：优先按错误码给出人话，盒子给的中文说明次之，最后兜底一句。
String _failureReason(CopyJobDetail detail, int? failed) {
  final raw = detail.errorMessage?.trim();
  final serverText = raw != null && raw.isNotEmpty && RegExp(r'[\u4e00-\u9fff]').hasMatch(raw) ? raw : null;
  final code = (detail.errorCode ?? '').toUpperCase();
  bool has(String needle) => code.contains(needle);
  if (has('INSUFFICIENT_SPACE') || has('DISK_FULL') || has('NO_SPACE') || has('ENOSPC')) {
    return failed == null ? '移动硬盘满了，剩下的放不下。' : '移动硬盘满了，剩下的 $failed 张放不下。';
  }
  if (has('TARGET_NOT_PRESENT') || has('TARGET_MISSING')) return '移动硬盘被拔出来了，剩下的没复制进去。';
  if (has('SOURCE_NOT_PRESENT') || has('SOURCE_MISSING')) return '相机卡被拔出来了，剩下的没读到。';
  if (has('STORAGE_UNAVAILABLE') || has('STORAGE_BLOCKED')) return '盒子暂时读不到存储，剩下的没复制。';
  if (serverText != null) return serverText;
  return '盒子没说明具体原因，可以重新复制没成功的部分。';
}

CopyTaskProgress _progressFor(CopyJobDetail detail, CopyReport? report) {
  if (report != null) {
    final reportHasCounts = [report.actualFileCount, report.copiedFiles, report.failedFiles, report.skippedFiles, report.notApplicableFiles].any((value) => value != null);
    if (detail.state.isTerminal && reportHasCounts) return CopyTaskProgress.fromReport(report, state: detail.state);
  }
  return CopyTaskProgress.fromStats(detail.stats, detail.state);
}

class _StateHeader extends StatefulWidget {
  const _StateHeader({
    required this.detail,
    required this.state,
    this.v4bRepository,
    this.deviceAvailable = true,
  });

  final CopyJobDetail detail;
  final CopyJobDetailState state;
  final CopyV4bExtensionRepository? v4bRepository;
  final bool deviceAvailable;

  @override
  State<_StateHeader> createState() => _StateHeaderState();
}

class _StateHeaderState extends State<_StateHeader> {
  bool _safeRemoving = false;
  bool _deletingHistory = false;
  CopySafeRemoval? _safeRemoval;
  String? _safeRemoveError;
  Timer? _safeRemovalExpireTimer;

  bool get _safeEjected {
    final removal = _safeRemoval;
    if (removal == null || !removal.safeToRemove) return false;
    final until = removal.keepUntil;
    if (until != null && !until.isAfter(DateTime.now())) return false;
    return true;
  }

  @override
  void dispose() {
    _safeRemovalExpireTimer?.cancel();
    super.dispose();
  }

  void _scheduleKeepUntilExpiry(DateTime? keepUntil) {
    _safeRemovalExpireTimer?.cancel();
    if (keepUntil == null) return;
    final remaining = keepUntil.difference(DateTime.now());
    if (remaining <= Duration.zero) return;
    _safeRemovalExpireTimer = Timer(remaining, () {
      if (!mounted) return;
      setState(() => _safeRemoval = null);
    });
  }

  Future<void> _handleSafeRemove() async {
    if (_safeRemoving) return;
    final repo = widget.v4bRepository;
    if (repo == null) {
      setState(() => _safeRemoveError = '当前连接暂不支持安全拔卡接口，先别拔卡。');
      return;
    }
    setState(() {
      _safeRemoving = true;
      _safeRemoveError = null;
    });
    try {
      final result = await repo.safeRemoveCompletedJob(widget.detail.copyJobId);
      if (!mounted) return;
      if (result.safeToRemove) {
        _scheduleKeepUntilExpiry(result.keepUntil);
        setState(() {
          _safeRemoval = result;
          _safeRemoving = false;
          _safeRemoveError = null;
        });
      } else {
        setState(() {
          _safeRemoval = null;
          _safeRemoving = false;
          _safeRemoveError = '暂时无法确认所有磁盘都已断开，请先别拔卡，稍后再试。';
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _safeRemoval = null;
        _safeRemoving = false;
        _safeRemoveError = describeV4bSafeRemoveError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final state = widget.state;
    final partial = state.report?.isPartialSuccess ?? false;
    final done = detail.state == CopyJobState.completed && !partial;
    final running = detail.state == CopyJobState.running || detail.state == CopyJobState.queued;
    final progress = _progressFor(detail, state.report);
    final accent = switch (detail.state.wire) {
      'completed' when !partial => TaskUi.brandInk,
      'completed' when partial => TaskUi.amber,
      'completed_with_errors' => TaskUi.amber,
      'failed' => TaskUi.danger,
      'cancelled' => TaskUi.ink2,
      _ => TaskUi.amber,
    };
    final statusText = done && _safeEjected
        ? '已安全断开'
        : detail.state == CopyJobState.completed && partial
        ? '部分完成'
        : detail.state.label;
    const unit = '个文件';
    final total = progress.total;
    final copied = progress.copied ?? 0;
    final failed = progress.failed ?? 0;
    final skipped = detail.skippedDuplicateCount ?? state.report?.skippedDuplicateCount ?? progress.skipped ?? 0;
    final plannedToCopy = total != null ? (total - skipped).clamp(0, total) : null;
    final pendingToCopy = plannedToCopy != null ? (plannedToCopy - copied - failed).clamp(0, plannedToCopy) : null;
    final targetName =
        (detail.targetDeviceLabel?.trim().isNotEmpty == true
            ? detail.targetDeviceLabel!.trim()
            : state.report?.targetDeviceLabel?.trim().isNotEmpty == true
            ? state.report!.targetDeviceLabel!.trim()
            : null) ??
        copyTaskDeviceName(
          source: false,
          snapshot: detail.targetDevice,
          reportSnapshot: state.report?.targetDevice,
          devices: state.devices,
        );
    final targetLabel = targetName.trim().isNotEmpty ? targetName.trim() : null;
    final canDeleteHistory = detail.state.isTerminal && widget.v4bRepository != null && !state.jobMissing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CopyDetailV5TopBar(
          title: detail.isFullBackup
              ? '备份整张卡'
              : (targetLabel != null ? '复制到 $targetLabel' : '复制到目标盘'),
          onBack: () => Navigator.of(context).maybePop(),
          onHelp: () => showTaskV5HelpSheet(context, helpContext: TaskV5HelpContext.copy),
          onDeleteHistory: canDeleteHistory && widget.deviceAvailable && !state.acting && !_deletingHistory
              ? () => unawaited(_confirmAndDeleteHistory())
              : null,
          showDeleteMenu: canDeleteHistory,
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
                  Icon(
                    done ? Icons.check_circle_outline_rounded : Icons.schedule_rounded,
                    size: 17,
                    color: accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    statusText,
                    style: TextStyle(color: accent, fontWeight: FontWeight.w500, fontSize: 18.5),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (running && total != null && total > 0) ...[
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 6,
                  children: [
                    Text(
                      '$copied',
                      style: const TextStyle(
                        fontSize: 44,
                        fontWeight: FontWeight.w700,
                        color: TaskUi.ink,
                        height: 1.0,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '/ ${plannedToCopy ?? total} $unit已复制',
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w500, color: TaskUi.ink2),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  skipped > 0
                      ? '已检查 $total 项 · 重名跳过 $skipped 项 · 待复制 ${pendingToCopy ?? 0} 项'
                      : '还剩 ${pendingToCopy ?? 0} $unit待复制',
                  key: const Key('copy-job-v5-split-counter'),
                  style: const TextStyle(fontSize: 16.5, color: TaskUi.ink2, height: 1.4),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (plannedToCopy != null && plannedToCopy > 0)
                        ? ((copied + failed) / plannedToCopy).clamp(0.0, 1.0)
                        : (progress.percent ?? 0),
                    minHeight: 7,
                    backgroundColor: TaskUi.sep,
                    valueColor: const AlwaysStoppedAnimation<Color>(TaskUi.brand),
                  ),
                ),
                const SizedBox(height: 12),
                TaskV5SafetyAnchor(text: '复制完成前请勿拔出相机卡和${targetLabel ?? '目标盘'}'),
              ] else ...[
                Text(
                  done
                      ? (_safeEjected
                          ? '可以拔出 ${targetLabel ?? '外置盘'}'
                          : (detail.isFullBackup ? '整张卡已备份完成' : '照片已全部复制完成'))
                      : detail.state == CopyJobState.cancelRequested
                      ? '正在等待设备停止'
                      : detail.state == CopyJobState.cancelled
                      ? (detail.isFullBackup ? '备份已停止' : '复制已停止')
                      : detail.state == CopyJobState.completedWithErrors ||
                            (detail.state == CopyJobState.completed && partial) ||
                            detail.state == CopyJobState.failed
                      ? (failed > 0 ? '$failed 个文件未能复制成功' : '部分文件未能复制成功')
                      : (detail.isFullBackup ? '备份整张卡' : '复制到 ${targetLabel ?? '目标盘'}'),
                  style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w700, color: TaskUi.ink, height: 1.25),
                ),
                const SizedBox(height: 6),
                Text(
                  done
                      ? (_safeEjected
                          ? '已收到设备安全断开确认，现在可以直接拔出'
                          : (progress.copied != null ? '${progress.copied} $unit已写入${targetLabel ?? '目标盘'}，相机卡原片不变' : '相机卡原片不变，请先安全移除再拔盘'))
                      : detail.state == CopyJobState.cancelRequested
                      ? '已复制的副本会保留，最终数量以设备返回为准'
                      : (detail.state.isTerminal ? '下方已列出本次成功、跳过与未完成数量' : '复制完成前请勿拔出相机卡和${targetLabel ?? '目标盘'}'),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: done ? TaskUi.brandInk : TaskUi.ink2, height: 1.4),
                ),
              ],
            ],
          ),
        ),
        if (done) ...[
          Padding(
            key: const Key('copy-job-v4b-done-card'),
            padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 16, TaskUi.gutter, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_safeEjected)
                  Container(
                    key: const Key('copy-job-v4b-safe-ejected'),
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
                                '可以拔出 ${targetLabel ?? '外置盘'}',
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: TaskUi.brandInk),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '相机卡与${targetLabel ?? '外置盘'}均已收到设备安全断开确认，现在直接拔下即可',
                                style: const TextStyle(fontSize: 16, color: TaskUi.ink2, height: 1.4),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  TaskV5SafetyAnchor(text: '相机卡原片不变，点下方按钮安全移除 ${targetLabel ?? 'U 盘'} 后再拔出'),
                  const SizedBox(height: 12),
                  if (_safeRemoveError != null) ...[
                    Container(
                      key: const Key('copy-job-v4b-safe-eject-error'),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      decoration: const BoxDecoration(
                        color: TaskUi.dangerBand,
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                        border: Border(left: BorderSide(color: TaskUi.danger, width: 3.5)),
                      ),
                      child: Text(
                        _safeRemoveError!,
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: TaskUi.danger, height: 1.45),
                      ),
                    ),
                  ],
                  TaskV4bPrimaryButton(
                    key: const Key('copy-job-v4b-safe-eject'),
                    label: _safeRemoving ? '正在移除 ${targetLabel ?? 'U 盘'}…' : '安全移除 ${targetLabel ?? 'U 盘'}',
                    loading: _safeRemoving,
                    onPressed: (_safeRemoving || !widget.deviceAvailable) ? null : _handleSafeRemove,
                  ),
                ],
                const SizedBox(height: 10),
                if (_safeEjected)
                  TaskV4bPrimaryButton(
                    key: const Key('copy-job-v4b-finish-home'),
                    label: '完成，返回任务页',
                    onPressed: () => _returnToTaskHome(context),
                  )
                else
                  TaskV4bSecondaryButton(
                    key: const Key('copy-job-v4b-finish-home'),
                    label: '完成，返回任务页',
                    onPressed: () => _returnToTaskHome(context),
                  ),
              ],
            ),
          ),
          const TaskV5BandGap(),
        ],
      ],
    );
  }

  Future<void> _confirmAndDeleteHistory() async {
    final repo = widget.v4bRepository;
    if (repo == null || _deletingHistory) return;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: TaskUi.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '删掉这条记录？',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: TaskUi.ink),
              ),
              const SizedBox(height: 10),
              const Text(
                '只会从以前的任务里隐藏这条记录，绝不会删掉相机卡或目标盘里的任何照片。',
                style: TextStyle(fontSize: 16.5, height: 1.5, color: TaskUi.muted, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 20),
              TaskV4bSecondaryButton(
                key: const Key('copy-job-v4b-delete-history-confirm'),
                label: '确认删记录',
                dangerSoft: true,
                onPressed: () => Navigator.of(sheetContext).pop(true),
              ),
              const SizedBox(height: 10),
              TaskV4bSecondaryButton(
                label: '先留着',
                onPressed: () => Navigator.of(sheetContext).pop(false),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deletingHistory = true);
    try {
      await repo.hideCopyHistory(widget.detail.copyJobId);
      if (!mounted) return;
      final deps = BirdCompanionScope.maybeOf(context);
      final deviceId = deps?.deviceSessionCubit.state.device?.id;
      if (deps != null && deviceId != null) {
        unawaited(deps.copyJobRecovery.store.forget(deviceId, widget.detail.copyJobId));
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('这条记录已删掉，照片都在硬盘里。')));
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final info = describeV4bHideHistoryError(error);
      setState(() => _deletingHistory = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(info.message)));
      if (info.alreadyGone) {
        Navigator.of(context).pop(true);
      }
    }
  }
}

class _CopyDetailV5TopBar extends StatelessWidget {
  const _CopyDetailV5TopBar({
    required this.title,
    required this.onBack,
    required this.onHelp,
    this.onDeleteHistory,
    this.showDeleteMenu = false,
  });

  final String title;
  final VoidCallback onBack;
  final VoidCallback onHelp;
  final VoidCallback? onDeleteHistory;
  final bool showDeleteMenu;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    return Container(
      color: TaskUi.canvas,
      padding: EdgeInsets.fromLTRB(4, topPad + 2, 4, 2),
      child: SizedBox(
        height: 58,
        child: NavigationToolbar(
          centerMiddle: true,
          middleSpacing: 4,
          leading: TextButton.icon(
            onPressed: onBack,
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
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: TaskUi.ink),
          ),
          trailing: showDeleteMenu
              ? PopupMenuButton<String>(
                  key: const Key('copy-job-v4b-more-menu'),
                  tooltip: '更多操作',
                  icon: const Icon(Icons.more_horiz_rounded, color: TaskUi.ink, size: 24),
                  color: TaskUi.canvas,
                  surfaceTintColor: Colors.transparent,
                  onSelected: (value) {
                    if (value == 'help') {
                      onHelp();
                    } else if (value == 'delete') {
                      onDeleteHistory?.call();
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem<String>(
                      value: 'help',
                      height: 48,
                      child: Row(
                        children: [
                          Icon(Icons.help_outline_rounded, size: 20, color: TaskUi.ink2),
                          SizedBox(width: 10),
                          Text('使用帮助', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: TaskUi.ink)),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      key: const Key('copy-job-v4b-delete-history'),
                      value: 'delete',
                      enabled: onDeleteHistory != null,
                      height: 48,
                      child: const Row(
                        children: [
                          Icon(Icons.delete_outline_rounded, size: 20, color: TaskUi.danger),
                          SizedBox(width: 10),
                          Text('删这条记录', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.danger)),
                        ],
                      ),
                    ),
                  ],
                )
              : TextButton.icon(
                  onPressed: onHelp,
                  icon: const Icon(Icons.help_outline_rounded, size: 21),
                  label: const Text('帮助'),
                  style: TextButton.styleFrom(
                    foregroundColor: TaskUi.ink2,
                    minimumSize: const Size(0, TaskUi.minTouch),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Outcomes, byte counts and box timing remain distinct from job completion.
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.detail, this.report});
  final CopyJobDetail detail;
  final CopyReport? report;

  @override
  Widget build(BuildContext context) {
    final terminal = detail.state.isTerminal;
    final progress = _progressFor(detail, report);
    final timing = CopyTaskTiming.forTask(detail, terminal ? report : null);
    // 终态且有计数时改用四格结果，不再把「处理完成 93 项（复制 81，跳过 0，失败 12，不适用 0）」
    // 这种审计口吻扔给用户（`07` 规范 §2）。取消态保留「取消时已处理 30%」，那是有信息量的。
    final showOutcomes = terminal && detail.state != CopyJobState.cancelled && (progress.copied != null || progress.failed != null || progress.skipped != null);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TaskSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TaskSectionTitle(showOutcomes ? '这次的结果' : '任务处理情况'),
            if (showOutcomes)
              _OutcomeGrid(progress: progress)
            else ...[
              if (progress.percent != null) ...[
                LinearProgressIndicator(key: const Key('copy-job-progress-bar'), value: progress.percent, minHeight: 9, color: AppColors.forestPrimary, backgroundColor: AppColors.forestSoft),
                Text('${detail.state.wire == 'cancelled' ? '取消时已处理 ' : ''}${(progress.percent! * 100).toStringAsFixed(0)}%', key: const Key('copy-job-progress-percent')),
              ] else
                const Text('进度百分比暂不可用', style: TextStyle(fontSize: 12, color: AppColors.inkMuted)),
              const SizedBox(height: 6),
              Text(
                progress.summary(detail.state),
                key: const Key('copy-job-outcomes'),
                style: const TextStyle(fontSize: 12.5, color: AppColors.inkMuted),
              ),
            ],
            if (!showOutcomes && progress.total != null) Text('盒子文件总数：${progress.total}', style: const TextStyle(fontSize: 12, color: AppColors.inkMuted)),
            if (progress.hasUnexpectedRemainder(detail.state))
              Text(
                progress.unprocessed! > 0 ? '统计未守恒：${progress.unprocessed} 项未归类（已处理 ${progress.processed} / 总数 ${progress.total}）' : '统计异常：已处理数超过盒子文件总数',
                key: const Key('copy-job-unclassified'),
                style: const TextStyle(fontSize: 12, color: AppColors.danger),
              ),
            if ((!terminal || report == null) && progress.copiedBytes != null) Text('已复制字节：${formatBytes(progress.copiedBytes!)}'),
            const SizedBox(height: 6),
            Text('${timing.elapsedTitle}：${timing.elapsedLabel}', key: const Key('copy-job-elapsed')),
            Text('${timing.speedTitle}：${timing.speedLabel}', key: const Key('copy-job-speed')),
            Text('统计来源：${timing.source}', style: const TextStyle(fontSize: 11, color: AppColors.inkMuted)),
            if (!detail.state.isTerminal && detail.stats?.currentFile?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 4),
              Text(
                '当前：${detail.stats!.currentFile}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 终态四格结果：已复制 / 跳过 / 失败 / 一共。
///
/// 用大字分开摆，替代「处理完成 93 项（复制 81，跳过 0，失败 12，不适用 0）」这种审计口吻。
class _OutcomeGrid extends StatelessWidget {
  const _OutcomeGrid({required this.progress});

  final CopyTaskProgress progress;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final columns = scale >= 1.3 || MediaQuery.sizeOf(context).width < 360 ? 2 : 4;
    final cells = <({String label, int? count, Color color, Key key})>[
      (label: '已复制', count: progress.copied, color: AppColors.forestDeep, key: const Key('copy-outcome-copied')),
      (label: '跳过', count: progress.skipped, color: AppColors.inkMuted, key: const Key('copy-outcome-skipped')),
      (label: '失败', count: progress.failed, color: AppColors.danger, key: const Key('copy-outcome-failed')),
      (label: '一共', count: progress.total, color: AppColors.forestDeep, key: const Key('copy-outcome-total')),
    ];
    return Column(
      key: const Key('copy-job-outcomes'),
      children: [
        for (var start = 0; start < cells.length; start += columns)
          Row(
            children: [
              for (var index = start; index < start + columns && index < cells.length; index++) Expanded(child: _outcomeCell(cells[index])),
            ],
          ),
      ],
    );
  }

  Widget _outcomeCell(({String label, int? count, Color color, Key key}) cell) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
    child: Column(
      children: [
        Text(
          cell.count == null ? '—' : '${cell.count}',
          key: cell.key,
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: cell.color, height: 1.15),
        ),
        const SizedBox(height: 4),
        Text(cell.label, style: const TextStyle(fontSize: 14, color: AppColors.inkMuted)),
      ],
    ),
  );
}

class _DeviceSnapshotCard extends StatelessWidget {
  const _DeviceSnapshotCard({required this.detail, this.report, this.devices = const [], this.devicesFresh = false, this.sourceSnapshot, this.targetSnapshot});

  final CopyJobDetail detail;
  final CopyReport? report;
  final List<StorageDeviceSummary> devices;
  final bool devicesFresh;
  final CopyJobDeviceSnapshot? sourceSnapshot, targetSnapshot;

  @override
  Widget build(BuildContext context) => TaskSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const TaskSectionTitle('存储设备'),
        _deviceRow('源设备', copyTaskDeviceName(source: true, snapshot: sourceSnapshot ?? detail.sourceDevice, reportSnapshot: report?.sourceDevice, devices: devices, devicesFresh: devicesFresh)),
        const Divider(height: 20),
        _deviceRow('目标设备', copyTaskDeviceName(source: false, snapshot: targetSnapshot ?? detail.targetDevice, reportSnapshot: report?.targetDevice, devices: devices, devicesFresh: devicesFresh)),
      ],
    ),
  );

  Widget _deviceRow(String label, String name) => Row(
    children: [
      SizedBox(
        width: 72,
        child: Text(label, style: const TextStyle(color: AppColors.inkMuted, fontSize: 13)),
      ),
      Expanded(
        child: Text(
          name,
          style: const TextStyle(fontWeight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}

/// 动作区：只渲染后端 `allowed_actions` 返回的按钮（迁移对照 §3.5）。
class _ActionsSection extends StatelessWidget {
  const _ActionsSection({
    required this.detail,
    required this.acting,
    required this.onAction,
    this.targetName,
    this.sourceMissing = false,
    this.targetMissing = false,
    this.excluded = const {},
  });

  final CopyJobDetail detail;
  final bool acting;
  final String? targetName;
  final bool sourceMissing, targetMissing;
  final Set<CopyAllowedAction> excluded;
  final ValueChanged<CopyAllowedAction> onAction;

  /// P1-7 回执：严格按 allowed_actions 提供动作，不因本地猜测禁用后端允许的
  /// resume；盘未回时 resume 只是立即重试，不会改绑其他盘。
  bool get _actionsEnabled => !acting && detail.stateVersionKnown;

  String? get _missingHint {
    if (sourceMissing) return '等待原相机卡：插回后可点“继续”立即重试，当前任务不会改用其他源设备。';
    if (targetMissing) return '等待原目标盘：插回后可点“继续”立即重试，不会自动更换其他目标盘。';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final actions = detail.allowedActions.where((action) => !excluded.contains(action)).toList(growable: false);
    if (actions.isEmpty) return const SizedBox.shrink();
    final primaryActions = actions
        .where((a) => a == CopyAllowedAction.resume || a == CopyAllowedAction.retryFailed)
        .toList(growable: false);
    final secondaryActions = actions
        .where((a) => a != CopyAllowedAction.resume && a != CopyAllowedAction.retryFailed)
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!detail.stateVersionKnown)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              '任务状态正在同步，请稍后操作。',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.muted),
            ),
          ),
        for (var i = 0; i < primaryActions.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _ActionButton(
            action: primaryActions[i],
            fullBackup: detail.isFullBackup,
            targetName: targetName,
            primary: true,
            enabled: _actionsEnabled,
            onAction: onAction,
          ),
        ],
        if (primaryActions.isNotEmpty && secondaryActions.isNotEmpty) const SizedBox(height: 12),
        if (secondaryActions.length == 2)
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  action: secondaryActions[0],
                  fullBackup: detail.isFullBackup,
                  targetName: targetName,
                  primary: false,
                  enabled: _actionsEnabled,
                  onAction: onAction,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _ActionButton(
                  action: secondaryActions[1],
                  fullBackup: detail.isFullBackup,
                  targetName: targetName,
                  primary: false,
                  enabled: _actionsEnabled,
                  onAction: onAction,
                ),
              ),
            ],
          )
        else
          for (var i = 0; i < secondaryActions.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _ActionButton(
              action: secondaryActions[i],
              fullBackup: detail.isFullBackup,
              targetName: targetName,
              primary: false,
              enabled: _actionsEnabled,
              onAction: onAction,
            ),
          ],
        if (acting) ...[
          const SizedBox(height: 10),
          const Text('正在发送指令…', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: TaskUi.muted)),
        ],
        if (_missingHint != null) ...[
          const SizedBox(height: 12),
          Container(
            key: const Key('copy-job-missing-device-hint'),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: const BoxDecoration(
              color: TaskUi.amberSoft,
              borderRadius: BorderRadius.all(Radius.circular(12)),
              border: Border(left: BorderSide(color: TaskUi.amber, width: 4)),
            ),
            child: Text(
              _missingHint!,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: TaskUi.amber, height: 1.4),
            ),
          ),
        ],
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.action,
    required this.fullBackup,
    this.targetName,
    required this.primary,
    required this.enabled,
    required this.onAction,
  });

  final CopyAllowedAction action;
  final bool fullBackup;
  final String? targetName;
  final bool primary;
  final bool enabled;
  final ValueChanged<CopyAllowedAction> onAction;

  String get _resolvedTarget => targetName?.trim().isNotEmpty == true ? targetName!.trim() : '目标盘';

  String get _v4bLabel => switch (action.wire) {
    'pause' => fullBackup ? '暂停备份' : '暂停复制',
    'resume' => fullBackup ? '继续备份' : '继续复制',
    'cancel' => fullBackup ? '停止备份' : '停止复制',
    'retry_failed' => '只重试失败的文件',
    'safe_remove_target' => '安全移除 $_resolvedTarget',
    'safe_remove_source' => '安全移除相机卡',
    _ => action.label,
  };

  @override
  Widget build(BuildContext context) {
    final destructive = action == CopyAllowedAction.cancel;
    if (primary) {
      return TaskV4bPrimaryButton(
        key: Key('copy-job-action-${action.wire}'),
        label: _v4bLabel,
        onPressed: enabled ? () => _run(context) : null,
      );
    }
    return TaskV4bSecondaryButton(
      key: Key('copy-job-action-${action.wire}'),
      label: _v4bLabel,
      dangerSoft: destructive,
      onPressed: enabled ? () => _run(context) : null,
    );
  }

  Future<void> _run(BuildContext context) async {
    switch (action.wire) {
      case 'pause':
        unawaited(
          _confirm(
            context,
            title: fullBackup ? '暂停备份？' : '暂停复制？',
            message: '当前文件完成后会暂停。已复制好的副本会保留在$_resolvedTarget中，随时可以继续。',
            cancelLabel: fullBackup ? '继续备份' : '继续复制',
            confirmLabel: fullBackup ? '暂停备份' : '暂停复制',
            onConfirm: () => onAction(action),
          ),
        );
      case 'cancel':
        unawaited(
          _confirm(
            context,
            title: fullBackup ? '停止整卡备份？' : '停止本次复制？',
            message: '已经复制到$_resolvedTarget的副本会保留，不会删除；尚未复制的文件将不再继续。',
            cancelLabel: fullBackup ? '继续备份' : '继续复制',
            confirmLabel: fullBackup ? '停止备份' : '停止复制',
            destructive: true,
            onConfirm: () => onAction(action),
          ),
        );
      case 'safe_remove_source' || 'safe_remove_target':
        final devName = action.wire == 'safe_remove_source' ? '相机卡' : _resolvedTarget;
        unawaited(
          _confirm(
            context,
            title: '安全移除 $devName？',
            message: '盒子会先确认没有任务正在写入 $devName，收到设备确认后再提示你可以拔出。',
            cancelLabel: '先不移除',
            confirmLabel: '安全移除 $devName',
            onConfirm: () => onAction(action),
          ),
        );
      default:
        onAction(action);
    }
  }

  Future<void> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    required VoidCallback onConfirm,
    String cancelLabel = '返回',
    String confirmLabel = '确定',
    bool destructive = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message, style: const TextStyle(fontSize: 16, height: 1.45)),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, TaskUi.minTouch),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
            ),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(cancelLabel),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: destructive ? TaskUi.danger : TaskUi.brand,
              minimumSize: const Size(0, TaskUi.minTouch),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    if (confirmed == true) onConfirm();
  }
}

/// 失败项列表（cursor 分页加载更多，不前端去重）。
class _FailedItemsSection extends StatelessWidget {
  const _FailedItemsSection({required this.state, required this.onLoadMore});

  final CopyJobDetailState state;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) => TaskSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TaskSectionTitle(state.failedItems.isEmpty ? '失败项' : '哪 ${state.failedItems.length} 张没成功'),
        if (state.failedItems.isEmpty)
          Text(state.failedItemsError == null ? '没有失败项。' : '失败项尚未读取，请重试。', style: const TextStyle(fontSize: 13, color: AppColors.inkMuted))
        else
          for (final (index, item) in state.failedItems.indexed)
            Padding(
              padding: EdgeInsets.only(bottom: index == state.failedItems.length - 1 ? 0 : 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline, size: 18, color: AppColors.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.sourceRelativePath ?? item.copyItemId,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          item.failureText,
                          style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        if (state.failedHasMore)
          TextButton(
            key: const Key('copy-job-failed-load-more'),
            onPressed: onLoadMore,
            child: const Text('加载更多失败项'),
          ),
      ],
    ),
  );
}

/// 终态报告卡：部分成功不得显示成成功（迁移对照 §3.6）。
/// 审阅导出结果（XMP/CSV/嵌入）有数据时必须展示，CSV 失败计为部分完成。
class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report, required this.taskState, required this.timing});

  final CopyReport report;
  final CopyJobState taskState;
  final CopyTaskTiming timing;

  @override
  Widget build(BuildContext context) {
    final partial = report.isPartialSuccess || taskState == CopyJobState.completedWithErrors;
    final unsuccessful = taskState == CopyJobState.failed || taskState == CopyJobState.cancelled;
    final accent = unsuccessful
        ? AppColors.danger
        : partial
        ? AppColors.warning
        : AppColors.success;
    final title = taskState == CopyJobState.failed
        ? '任务失败报告'
        : taskState == CopyJobState.cancelled
        ? '任务取消报告'
        : partial
        ? '部分完成（有失败或降级）'
        : '复制完成';
    return TaskSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: TaskSectionTitle(title)),
              Icon(
                unsuccessful
                    ? Icons.cancel_outlined
                    : partial
                    ? Icons.report
                    : Icons.verified_outlined,
                color: accent,
              ),
            ],
          ),
          Text(CopyTaskProgress.fromReport(report, state: taskState).summary(taskState), key: const Key('copy-report-outcomes')),
          _metric('实际文件数', '${report.actualFileCount ?? '—'}'),
          _metric('已复制', '${report.copiedFiles ?? '—'}'),
          _metric('失败', '${report.failedFiles ?? '—'}', danger: (report.failedFiles ?? 0) > 0),
          if (report.skippedDuplicateCount != null)
            _metric('重名跳过', report.skippedDuplicateCount.toString())
          else
            _metric('已跳过', (report.skippedFiles ?? '—').toString()),
          _metric('不适用', (report.notApplicableFiles ?? '—').toString()),
          if (report.targetDeviceLabel != null)
            _metric('目标硬盘', report.targetDeviceLabel!),
          if (report.targetFolderPath != null)
            _metric('保存文件夹', report.targetFolderPath!),
          if (report.estimatedCopyBytes != null)
            _metric('预估复制大小', _bytes(report.estimatedCopyBytes!))
          else if (report.totalBytes != null)
            _metric('计划总字节', _bytes(report.totalBytes!)),
          if (report.copiedBytes != null || taskState.wire == 'cancelled') _metric('实际已复制字节', report.copiedBytes == null ? '暂不可用' : formatBytes(report.copiedBytes!)),
          _metric(timing.elapsedTitle, timing.elapsedLabel),
          _metric(timing.speedTitle, timing.speedLabel),
          Text('统计来源：${timing.source}', style: const TextStyle(fontSize: 11, color: AppColors.inkMuted)),
          if (_hasReviewExportMetrics) ...[
            const Divider(height: 20),
            _metric('审阅 XMP', '${report.xmpCount ?? '—'}'),
            _metric(
              '审阅 CSV',
              switch (report.csvStatus) {
                'success' => '已导出',
                'failed' => '导出失败',
                'pending' => '等待导出',
                'not_requested' => '未开启',
                _ => '状态未确认',
              },
              danger: report.csvStatus == 'failed',
            ),
            if ((report.exportFailedCount ?? 0) > 0) _metric('审阅导出失败', '${report.exportFailedCount}', danger: true),
            if (report.embedSuccessCount != null || report.embedDegradedCount != null)
              _metric(
                '嵌入副本',
                '${report.embedSuccessCount ?? '—'} 成功${(report.embedDegradedCount ?? 0) > 0 ? ' · ${report.embedDegradedCount} 降级外置' : ''}',
                danger: (report.embedDegradedCount ?? 0) > 0,
              ),
          ],
        ],
      ),
    );
  }

  /// 后端返回了任一审阅导出字段才渲染导出区（字段缺失不占位）。
  bool get _hasReviewExportMetrics => report.xmpCount != null || report.csvStatus != null || report.embedSuccessCount != null || report.embedDegradedCount != null;

  Widget _metric(String label, String value, {bool danger = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.inkMuted)),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: danger ? AppColors.danger : AppColors.forestDeep,
            ),
          ),
        ),
      ],
    ),
  );

  String _bytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
}

/// 事件流（倒序，上限 50 条）。
class _EventsSection extends StatelessWidget {
  const _EventsSection({required this.state});

  final CopyJobDetailState state;

  @override
  Widget build(BuildContext context) {
    final events = state.events.reversed.take(50).toList(growable: false);
    return TaskSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TaskSectionTitle('任务动态'),
          if (events.isEmpty)
            const Text('暂无事件。', style: TextStyle(fontSize: 13, color: AppColors.inkMuted))
          else
            for (final (index, event) in events.indexed)
              Padding(
                padding: EdgeInsets.only(bottom: index == events.length - 1 ? 0 : 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _time(event.createdAt),
                      style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(event.message ?? event.type ?? '—', style: const TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  String _time(DateTime? time) {
    if (time == null) return '—';
    // 后端时间为 ISO-8601 UTC（返修 P1-4）：展示层统一转手机本地时区。
    final local = time.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}:${local.second.toString().padLeft(2, '0')}';
  }
}
