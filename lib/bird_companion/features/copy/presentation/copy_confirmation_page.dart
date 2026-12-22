import 'dart:async';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/core/models/device_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_config_cubit.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/copy_preview_items_sheet.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/copy_scope_card.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/copy_v4b_sheets.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/storage_device_card.dart';
import 'package:aves/bird_companion/features/smart_follow/presentation/entry/smart_follow_entry_section.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_help_sheet.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_home_sections.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// 复制流程：入口 → 配置 → 确认 → 创建（birdbox-copy-v1）。
///
/// 批次复制（复制照片 / 相册多选）与摄影资料全量备份共用本页面，通过
/// [initialScope] 与 [batchId] 区分。提交成功后展示结果并返回，任务进度页
/// 在后端交付后接入（阶段 D）。
class CopyConfirmationPage extends StatefulWidget {
  const CopyConfirmationPage({
    super.key,
    required this.batchId,
    this.initialScope,
    this.selectionId,
    this.selectionPhotoCount,
    this.selectionDiscardedCount,
    this.filter,
    this.sourceDeviceId,
    this.enableSmartFollow = false,
  });

  /// 摄影资料全量备份为 null；批次复制为批次 id。
  final String? batchId;

  /// rc3 wire 值；null 时使用已识别照片这一稳定快捷范围。
  final String? initialScope;
  final String? selectionId;
  final int? selectionPhotoCount;
  final int? selectionDiscardedCount;
  final Map<String, dynamic>? filter;
  final String? sourceDeviceId;
  final bool enableSmartFollow;

  factory CopyConfirmationPage.fromArgs({required Object? args}) {
    if (args is CopyConfirmationArgs) {
      return CopyConfirmationPage(
        batchId: args.batchId,
        initialScope: args.scope,
        selectionId: args.selectionId,
        selectionPhotoCount: args.selectionPhotoCount,
        selectionDiscardedCount: args.selectionDiscardedCount,
        filter: args.filter,
        sourceDeviceId: args.sourceDeviceId,
        enableSmartFollow: args.enableSmartFollow,
      );
    }
    if (args is String) return CopyConfirmationPage(batchId: args);
    return const CopyConfirmationPage(batchId: null, initialScope: 'media_full_backup');
  }

  @override
  State<CopyConfirmationPage> createState() => _CopyConfirmationPageState();
}

class _CopyConfirmationPageState extends State<CopyConfirmationPage> {
  BirdCompanionDependencies? _dependencies;
  Future<DeviceStatus?>? _statusFuture;
  String? _deviceId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dependencies = BirdCompanionScope.of(context);
    if (identical(_dependencies, dependencies)) return;
    _dependencies = dependencies;
    _deviceId ??= widget.sourceDeviceId ?? dependencies.deviceSessionCubit.state.device?.id;
    final preferences = dependencies.settingsStore.read();
    _statusFuture = preferences.lowBatteryReminder ? _readStatus(dependencies) : Future<DeviceStatus?>.value();
  }

  @override
  Widget build(BuildContext context) {
    final dependencies = _dependencies!;
    final preferences = dependencies.settingsStore.read();
    return BlocProvider(
      create: (_) {
        final scope = _initialScope(dependencies);
        return CopyConfigCubit(
          dependencies.copyRepository,
          planRepository: dependencies.copyJobRepository,
          batchId: widget.batchId,
          scope: scope,
          selectionId: widget.selectionId,
          selectionPhotoCount: widget.selectionPhotoCount,
          selectionDiscardedCount: widget.selectionDiscardedCount,
          filter: widget.filter,
          preferredTargetMediaId: widget.batchId == null ? null : preferences.batchTargetPreferences[widget.batchId!.trim()],
          onRememberTarget: widget.batchId == null
              ? null
              : (batchId, mediaId) => dependencies.settingsStore.write(
                  dependencies.settingsStore.read().copyWith(
                    batchTargetPreferences: {
                      ...dependencies.settingsStore.read().batchTargetPreferences,
                      batchId: mediaId,
                    },
                  ),
                ),
          dataChanges: dependencies.dataChangeBus,
          ownerDeviceId: _deviceId,
          sessionChanges: dependencies.deviceSessionCubit.stream.map((_) {}),
          refreshSignals: dependencies.refreshCoordinator.changes.map((_) {}),
          diagnostic: (event) => dependencies.connectionAttempts.record({...event, 'device_id': _deviceId}),
          canUseDevice: () => _deviceId != null && dependencies.copyJobRecovery.canRead(_deviceId!),
          onJobCreated: (job) async {
            final device = _deviceId;
            if (device == null) throw StateError('Missing copy device identity');
            try {
              await dependencies.activeCopyJobs.remember(device, job.copyJobId, CopyJobState.fromWire(job.state));
            } catch (error) {
              dependencies.copyDiagnostics.record('active_task_store', job.copyJobId, deviceId: device, error: error);
              rethrow;
            }
          },
          // rc3 每次新任务默认关闭审阅导出，不能沿用旧 App 本地偏好。
          initialReviewExportEnabled: false,
          initialEmbedReviewMetadata: true,
        )..initialize();
      },
      child: FutureBuilder<DeviceStatus?>(
        future: _statusFuture,
        builder: (context, snapshot) => CopyConfigFlow(
          batchId: widget.batchId,
          deviceId: _deviceId,
          lowBatteryPercent: _lowBatteryPercent(snapshot.data),
          recognizedModeBuilder: widget.enableSmartFollow && widget.batchId != null && widget.selectionId == null && widget.filter == null
              ? (context, onModeChanged) => SmartFollowEntrySection(batchId: widget.batchId!, onModeChanged: onModeChanged)
              : null,
        ),
      ),
    );
  }

  CopyScope _initialScope(BirdCompanionDependencies dependencies) {
    final wire = widget.initialScope;
    if (wire != null && wire.trim().isNotEmpty) {
      return CopyScope.fromWire(wire);
    }
    if (widget.filter != null) return CopyScope.filteredAssets;
    final preferences = dependencies.settingsStore.read();
    return preferences.copyMode == 'batchAllAssets' ? CopyScope.batchAllAssets : CopyScope.recognizedAssets;
  }

  Future<DeviceStatus?> _readStatus(
    BirdCompanionDependencies dependencies,
  ) async {
    try {
      return await dependencies.deviceRepository.fetchStatus();
    } catch (_) {
      return null;
    }
  }

  int? _lowBatteryPercent(DeviceStatus? status) {
    if (status == null || status.isExternalPower) return null;
    final percent = status.batteryPercent;
    return percent != null && percent <= 15 ? percent : null;
  }
}

/// 仅在存在持久化/偏好保存提醒时弹出的 V5 轻量提示框（正常路径直接进存盘进度页）。
class _CopySubmitResult extends StatelessWidget {
  const _CopySubmitResult({required this.batchId, required this.jobId, required this.fullBackup, this.persistenceNotice, this.preferenceNotice, this.onRetryPreference, this.savingPreferences = false});

  final String? batchId;
  final String jobId;
  final bool fullBackup;
  final String? persistenceNotice;
  final String? preferenceNotice;
  final VoidCallback? onRetryPreference;
  final bool savingPreferences;

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: TaskUi.canvas,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: Text(
      fullBackup ? '已开始备份整张卡' : '已开始存入硬盘',
      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: TaskUi.ink),
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (persistenceNotice != null) ...[
          Text(persistenceNotice!, style: const TextStyle(fontSize: 15, color: TaskUi.ink2, height: 1.45)),
          const SizedBox(height: 8),
        ],
        if (preferenceNotice != null) ...[
          Text(preferenceNotice!, style: const TextStyle(fontSize: 15, color: TaskUi.amber, height: 1.45)),
          if (onRetryPreference != null)
            TextButton(
              onPressed: savingPreferences ? null : onRetryPreference,
              child: Text(savingPreferences ? '正在保存格式偏好…' : '重试保存格式偏好'),
            ),
          const SizedBox(height: 6),
        ],
        Text(
          fullBackup ? '盒子正在后台备份摄影资料，可立即查看实时进度。' : '盒子正在将确认的照片存进硬盘，可立即查看实时进度。',
          style: const TextStyle(fontSize: 14.5, color: TaskUi.ink2, height: 1.45),
        ),
      ],
    ),
    actions: [
      TextButton(
        key: const Key('copy-submit-result-close'),
        onPressed: () => Navigator.of(context).pop(false),
        style: TextButton.styleFrom(foregroundColor: TaskUi.ink2),
        child: const Text('返回'),
      ),
      FilledButton(
        key: const Key('copy-submit-result-open-progress'),
        onPressed: () => Navigator.of(context).pop(true),
        style: FilledButton.styleFrom(
          backgroundColor: TaskUi.brand,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: const Text('查看存盘进度'),
      ),
    ],
  );
}

enum _CopyFlowStep { content, confirmation }

class CopyConfigFlow extends StatefulWidget {
  const CopyConfigFlow({
    super.key,
    required this.batchId,
    this.lowBatteryPercent,
    this.onSubmitted,
    this.deviceId,
    this.recognizedModeBuilder,
  });

  final String? batchId;
  final int? lowBatteryPercent;
  final ValueChanged<String>? onSubmitted;
  final String? deviceId;
  final Widget Function(BuildContext context, ValueChanged<bool> onModeChanged)? recognizedModeBuilder;

  @override
  State<CopyConfigFlow> createState() => _CopyConfigFlowState();
}

class _CopyConfigFlowState extends State<CopyConfigFlow> with WidgetsBindingObserver {
  var _step = _CopyFlowStep.content;
  bool _following = false;
  CopyConfigCubit? _cubit;
  bool _inspectingPreview = false;
  bool _pendingReviewDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cubit = context.read<CopyConfigCubit>();
    _syncVisibility();
  }

  /// 只反映“页面是否被其他路由遮挡/是否处于跟随模式”。App 前后台由
  /// [CopyConfigCubit.setAppLifecycleActive] 单独处理，不能在这里把
  /// inactive/paused 当成路由压栈而失效预检（v10 问题 3）。
  ///
  /// 核对弹窗和预检明细一样，是盖在本页上的临时层：弹窗期间预检必须保持
  /// 有效，否则「仍然复制」回来已经没有预检可提交。
  void _syncVisibility() => _cubit?.setPageActive(!_following && (_inspectingPreview || _pendingReviewDialogOpen || (ModalRoute.of(context)?.isCurrent ?? true)));

  void _selectMode(bool follow) {
    if (_following == follow) return;
    setState(() => _following = follow);
    _syncVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // v10 问题 3：inactive/paused（截图、通知栏、锁屏、短暂切后台）不再销毁
    // 有效预检；回前台后 cubit 静默刷新设备，未变化即恢复原确认页。
    // 只把前后台交给 cubit，_syncVisibility 继续只负责路由遮挡/跟随模式。
    _cubit?.setAppLifecycleActive(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cubit?.setPageActive(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<CopyConfigCubit, CopyConfigState>(
    listenWhen: (before, after) => before.submitted != after.submitted || before.createdJob?.copyJobId != after.createdJob?.copyJobId || before.pendingReviewPrompt != after.pendingReviewPrompt,
    listener: (context, state) {
      final prompt = state.pendingReviewPrompt;
      if (prompt != null) {
        unawaited(_showPendingReviewPrompt(prompt));
        return;
      }
      if (!state.submitted || state.createdJob == null) return;
      final submitted = widget.onSubmitted;
      if (submitted != null) {
        submitted(state.createdJob!.copyJobId);
        return;
      }
      // V5 顺滑主路径：无异常提醒时直接切到 V5 存盘进度页（零多余中间弹窗）。
      final hasNotice = state.persistenceNotice != null || state.preferenceSaveNotice != null || state.preferenceSavePending;
      final detailArgs = CopyJobDetailArgs(
        state.createdJob!.copyJobId,
        deviceId: widget.deviceId,
        createdJob: state.createdJob,
      );
      if (!hasNotice) {
        unawaited(
          Navigator.of(context).pushReplacementNamed(
            BirdRoutes.copyJobDetail,
            arguments: detailArgs,
          ),
        );
        return;
      }
      showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => BlocBuilder<CopyConfigCubit, CopyConfigState>(
          bloc: context.read<CopyConfigCubit>(),
          builder: (_, latest) => _CopySubmitResult(
            batchId: widget.batchId,
            jobId: state.createdJob!.copyJobId,
            fullBackup: state.fullBackup,
            persistenceNotice: state.persistenceNotice,
            preferenceNotice: latest.preferenceSaveNotice,
            savingPreferences: latest.savingPreferences,
            onRetryPreference: latest.preferenceSavePending ? () => context.read<CopyConfigCubit>().retryPreferenceSave() : null,
          ),
        ),
      ).then((openProgress) async {
        if (!mounted) return;
        if (openProgress == true) {
          await Navigator.of(context).pushReplacementNamed(
            BirdRoutes.copyJobDetail,
            arguments: detailArgs,
          );
          return;
        }
        final route = ModalRoute.of(context);
        if (route != null && route.isCurrent && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    },
    builder: (context, state) => PopScope(
      canPop: _step == _CopyFlowStep.content,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !state.loadingPreview && !state.submitting) {
          setState(() => _step = _CopyFlowStep.content);
        }
      },
      child: _step == _CopyFlowStep.content
          ? CopyContentStep(
              state: state,
              following: _following,
              modeSelector: state.scope == CopyScope.recognizedAssets ? widget.recognizedModeBuilder?.call(context, _selectMode) : null,
              onBack: () => Navigator.maybePop(context),
              onScopeSelected: (scope) {
                _selectMode(false);
                context.read<CopyConfigCubit>().setScope(scope);
              },
              onSourceSelected: context.read<CopyConfigCubit>().selectSource,
              onTargetSelected: context.read<CopyConfigCubit>().selectTarget,
              onPairPolicySelected: context.read<CopyConfigCubit>().setPairPolicy,
              onConflictSelected: context.read<CopyConfigCubit>().setConflictStrategy,
              onReviewExportChanged: context.read<CopyConfigCubit>().setReviewExportEnabled,
              onEmbedChanged: context.read<CopyConfigCubit>().setEmbedReviewMetadata,
              onSaveDefaults: () => _saveDefaults(context, state),
              onNext: () async {
                final ok = await context.read<CopyConfigCubit>().fetchPreview();
                if (ok && mounted) setState(() => _step = _CopyFlowStep.confirmation);
              },
            )
          : CopyFinalConfirmationStep(
              state: state,
              lowBatteryPercent: widget.lowBatteryPercent,
              onBack: state.loadingPreview || state.submitting ? null : () => setState(() => _step = _CopyFlowStep.content),
              onRefreshPreview: state.submitting ? null : () => context.read<CopyConfigCubit>().fetchPreview(),
              onPairPolicyChanged: state.fullBackup || state.loadingPreview || state.submitting
                  ? null
                  : (policy) {
                      final cubit = context.read<CopyConfigCubit>();
                      cubit.setPairPolicy(policy);
                      unawaited(cubit.fetchPreview());
                    },
              onSubmit: context.read<CopyConfigCubit>().submit,
              onInspectChanged: (inspecting) {
                _inspectingPreview = inspecting;
                if (mounted) _syncVisibility();
              },
            ),
    ),
  );

  Future<void> _saveDefaults(
    BuildContext context,
    CopyConfigState state,
  ) async {
    final dependencies = BirdCompanionScope.of(context);
    final current = dependencies.settingsStore.read();
    final scopeValue = switch (state.scope) {
      CopyScope.batchAllAssets => 'batchAllAssets',
      _ => 'recognizedAssets',
    };
    await dependencies.settingsStore.write(
      current.copyWith(
        copyMode: scopeValue,
        reviewExportEnabled: state.reviewExport.enabled,
        embedReviewMetadata: state.reviewExport.embedIntoSupportedCopy,
      ),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存为默认复制策略')),
    );
  }

  /// P1：二次预检发现还有文件没人工确认时，先核对再创建任务。
  ///
  /// 「仍然复制当前范围」= 记下这次数量继续；「先去确认」= 进本批次未标记
  /// 相册，回来后重新预检，不自动开始复制。
  Future<void> _showPendingReviewPrompt(CopyPendingReviewPrompt prompt) async {
    if (_pendingReviewDialogOpen || !mounted) return;
    _pendingReviewDialogOpen = true;
    _syncVisibility();
    // 没有批次号就没有「未标记」相册可去，这时只保留「仍然复制」一条路。
    final canReview = widget.batchId?.trim().isNotEmpty == true;
    final choice = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('copy-pending-review-prompt'),
        backgroundColor: TaskUi.canvas,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          '${prompt.count} 张照片还没定',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: TaskUi.ink),
        ),
        content: Text(
          canReview ? '这些照片还没人工确认。现在存入会把它们一起带上，存完后仍可以在相册里补确认。' : '这些照片还没人工确认。现在存入会把它们一起带上。',
          style: const TextStyle(fontSize: 17, color: TaskUi.ink2, height: 1.48),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        actions: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (canReview) ...[
                SizedBox(
                  height: 52,
                  child: FilledButton(
                    key: const Key('copy-pending-review-go-review'),
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    style: FilledButton.styleFrom(
                      backgroundColor: TaskUi.brand,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    child: const Text('先去确认'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 48,
                  child: TextButton(
                    key: const Key('copy-pending-review-keep-copying'),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    style: TextButton.styleFrom(
                      foregroundColor: TaskUi.ink2,
                      textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
                    ),
                    child: const Text('仍然复制当前范围'),
                  ),
                ),
              ] else
                SizedBox(
                  height: 52,
                  child: FilledButton(
                    key: const Key('copy-pending-review-keep-copying'),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: TaskUi.brand,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    child: const Text('仍然复制当前范围'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    _pendingReviewDialogOpen = false;
    if (!mounted) return;
    _syncVisibility();
    if (choice == true) {
      context.read<CopyConfigCubit>().keepPendingReviewAndContinue();
      return;
    }
    context.read<CopyConfigCubit>().dismissPendingReviewPrompt();
    if (choice == false) await _openPendingReviewGallery();
  }

  Future<void> _openPendingReviewGallery() async {
    final batchId = widget.batchId?.trim();
    if (batchId == null || batchId.isEmpty) return;
    // 相册盖在本页上时暂停预检刷新，回来再同步页面可见性。
    _inspectingPreview = true;
    _syncVisibility();
    await Navigator.of(context).pushNamed(
      BirdRoutes.gallery,
      arguments: GalleryArgs(
        batchId,
        initialQuery: const PhotoQuery(keepState: 'pending'),
        restoreSavedView: false,
      ),
    );
    _inspectingPreview = false;
    if (!mounted) return;
    _syncVisibility();
    unawaited(context.read<CopyConfigCubit>().fetchPreview());
  }
}

class CopyContentStep extends StatelessWidget {
  const CopyContentStep({
    super.key,
    required this.state,
    required this.onBack,
    required this.onScopeSelected,
    required this.onSourceSelected,
    required this.onTargetSelected,
    required this.onPairPolicySelected,
    required this.onConflictSelected,
    required this.onReviewExportChanged,
    required this.onEmbedChanged,
    required this.onSaveDefaults,
    required this.onNext,
    this.modeSelector,
    this.following = false,
  });

  final CopyConfigState state;
  final VoidCallback onBack;
  final ValueChanged<CopyScope> onScopeSelected;
  final ValueChanged<String> onSourceSelected;
  final ValueChanged<String> onTargetSelected;
  final ValueChanged<PairPolicy> onPairPolicySelected;
  final ValueChanged<ConflictStrategy> onConflictSelected;
  final ValueChanged<bool> onReviewExportChanged;
  final ValueChanged<bool> onEmbedChanged;
  final VoidCallback onSaveDefaults;
  final VoidCallback onNext;
  final Widget? modeSelector;
  final bool following;

  @override
  Widget build(BuildContext context) {
    final fullBackup = state.fullBackup;
    final logicalCount = state.currentScopeOption?.logicalAssets ?? state.selectionPhotoCount;
    final target = _targetCandidates(state).where((d) => d.mediaId == state.targetMediaId).firstOrNull;
    return _CopyFlowFrame(
      key: const Key('copy-content-step'),
      title: fullBackup ? '备份整张卡' : '复制到目标盘',
      subtitle: fullBackup
          ? '照片视频全留底'
          : following
          ? '持续跟随本轮识别'
          : '选好盘和规则就能开始',
      loading: state.loadingDevices || state.loadingPreview,
      onBack: onBack,
      stageBody: following
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      fullBackup ? '准备备份' : '准备存盘',
                      style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w500, color: TaskUi.brandInk),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (logicalCount != null && logicalCount > 0)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 6,
                    children: [
                      Text(
                        _formatCount(logicalCount),
                        style: const TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w700,
                          color: TaskUi.ink,
                          height: 1.05,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          fullBackup ? '个文件' : '张照片',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500, color: TaskUi.ink2),
                        ),
                      ),
                    ],
                  )
                else
                  Text(
                    fullBackup ? '整张卡原样备份' : '把挑好的存进硬盘',
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: TaskUi.ink, height: 1.25),
                  ),
                const SizedBox(height: 6),
                Text(
                  target != null
                      ? (fullBackup ? '原样存进 ${target.presentationName}' : '准备存进 ${target.presentationName}')
                      : '请先选择一块外置硬盘',
                  style: const TextStyle(fontSize: 18, color: TaskUi.ink2),
                ),
              ],
            ),
      children: [
        if (following) ...[
          ?modeSelector,
        ] else ...[
          _v4bQuickSummary(context),
          if (state.error != null ||
              state.occupiedByRunningJob ||
              state.planNotice != null ||
              state.preflightNotice != null ||
              state.scopeUnavailable ||
              state.targetMediaId == null && state.preferredTargetMediaId != null) ...[
            const SizedBox(height: 16),
            _StateMessages(state: state),
            if (state.occupiedByRunningJob) _OccupiedJobHint(task: state.blockingTask),
            if (state.planNotice != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  state.planNotice!,
                  key: const Key('copy-plan-changed'),
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: TaskUi.amber),
                ),
              ),
          ],
          if (!state.canFetchPreview && !state.loadingDevices) ...[
            const SizedBox(height: 12),
            Text(
              _previewRequirementText(),
              style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: TaskUi.amber, height: 1.4),
            ),
          ],
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            height: TaskUi.primaryButtonHeight,
            child: FilledButton(
              key: const Key('copy-content-next'),
              onPressed: state.canFetchPreview ? onNext : null,
              style: FilledButton.styleFrom(
                backgroundColor: TaskUi.forest,
                foregroundColor: Colors.white,
                disabledBackgroundColor: TaskUi.forest.withValues(alpha: .42),
                disabledForegroundColor: Colors.white.withValues(alpha: .85),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
                textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              child: Text(state.loadingPreview ? '正在核对…' : (fullBackup ? '下一步，核对备份' : '下一步，核对存盘')),
            ),
          ),
          const SizedBox(height: 6),
          if (state.loadingPreview)
            TextButton(
              onPressed: context.read<CopyConfigCubit>().cancelPlanVerification,
              style: TextButton.styleFrom(
                foregroundColor: TaskUi.muted,
                minimumSize: const Size(double.infinity, 48),
                textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
              child: const Text('取消核对'),
            )
          else
            TextButton(
              onPressed: onBack,
              style: TextButton.styleFrom(
                foregroundColor: TaskUi.muted,
                minimumSize: const Size(double.infinity, 48),
                textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
              child: const Text('取消'),
            ),
          const SizedBox(height: 16),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 8, bottom: 16),
              title: const Text(
                '更多选项（范围 / 设备详情 / 审阅文件）',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: TaskUi.muted),
              ),
              children: [
                if (state.scope == CopyScope.selectedAssets) _selectedAssetsNotice(context),
                ?modeSelector,
                if (!state.scopeFixed) _scopeSection(context),
                const SizedBox(height: 12),
                _deviceSections(context),
                const SizedBox(height: 12),
                _reviewExportSection(context),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// V4B 14 / 16 屏：纯宣纸无框发丝线 2–3 行 + 更换按钮弹出底部选层。
  Widget _v4bQuickSummary(BuildContext context) {
    final candidates = _targetCandidates(state);
    final target = candidates.where((d) => d.mediaId == state.targetMediaId).firstOrNull;
    final targetName = target?.presentationName ?? (state.loadingDevices ? '正在查找硬盘…' : '点右侧选择');
    final targetSub = target == null
        ? null
        : target.freeBytes > 0
        ? '可用 ${_formatBytes(target.freeBytes)}'
        : '已连接';
    return Column(
      key: const Key('copy-v4b-quick-summary'),
      children: [
        if (!state.fullBackup && !state.scopeFixed)
          TaskV4bHairlineRow(
            label: '存哪些照片',
            value: copyScopeV4bTitle(state.scope),
            actionLabel: '选择范围',
            onAction: state.loadingDevices
                ? null
                : () async {
                    final picked = await showCopyScopeV4bSheet(
                      context,
                      initial: state.scope,
                      options: state.scopeOptions,
                    );
                    if (picked != null) onScopeSelected(picked);
                  },
          ),
        TaskV4bHairlineRow(
          label: state.fullBackup ? '备份到' : '存到哪块盘',
          value: targetName,
          subtitle: targetSub,
          actionLabel: '选择 U 盘',
          onAction: state.loadingDevices
              ? null
              : () async {
                  final picked = await showCopyTargetDiskV4bSheet(
                    context,
                    candidates: candidates,
                    selectedMediaId: state.targetMediaId,
                  );
                  if (picked != null) onTargetSelected(picked);
                },
        ),
        if (!state.fullBackup)
          TaskV4bHairlineRow(
            label: '拷哪种照片',
            value: copyPairPolicyV4bTitle(state.pairPolicy),
            actionLabel: '选择格式',
            onAction: state.loadingDevices
                ? null
                : () async {
                    final picked = await showCopyPairPolicyV4bSheet(
                      context,
                      initial: state.pairPolicy,
                    );
                    if (picked != null) onPairPolicySelected(picked);
                  },
          ),
        TaskV4bHairlineRow(
          label: '遇到重名',
          value: copyConflictV4bTitle(state.conflictStrategy),
          actionLabel: '处理重名',
          onAction: () async {
            final picked = await showCopyConflictV4bSheet(
              context,
              initial: state.conflictStrategy,
              conflictCount: state.preview?.conflictCount ?? 0,
            );
            if (picked != null) onConflictSelected(picked);
          },
        ),
      ],
    );
  }

  /// 相册多选入口：范围固定为「已选择 N 张」，显示弃选数量提醒（§3.2）。
  Widget _selectedAssetsNotice(BuildContext context) => _SectionCard(
    title: '复制范围',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.photo_library_outlined, color: AppColors.brand),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '已选择 ${state.selectionPhotoCount ?? 0} 张照片',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.forestDeep,
                ),
              ),
            ),
          ],
        ),
        if ((state.selectionDiscardedCount ?? 0) > 0) ...[
          const SizedBox(height: 8),
          Text(
            '其中 ${state.selectionDiscardedCount} 张已标记为不用，复制不会改变其审阅状态。',
            style: const TextStyle(color: AppColors.pending, fontSize: 12.5, height: 1.4),
          ),
        ],
      ],
    ),
  );

  Widget _scopeSection(BuildContext context) => _SectionCard(
    title: '复制范围',
    child: Column(
      children: [
        for (final option in state.scopeOptions.where(
          (item) => item.scope != CopyScope.selectedAssets && item.scope != CopyScope.mediaFullBackup,
        ))
          CopyScopeCard(
            scope: option.scope,
            title: option.scope.label,
            subtitle: _scopeSubtitle(option),
            selected: state.scope == option.scope,
            recommended: option.scope == CopyScope.recognizedAssets,
            onTap: state.loadingDevices || !option.available ? null : () => onScopeSelected(option.scope),
          ),
      ],
    ),
  );

  String _scopeSubtitle(CopyScopeOption option) {
    if (!option.available) {
      return switch (option.unavailableReason) {
        'selection_required' => '请先在相册选择照片',
        'filter_required' => '请先设置相册筛选条件',
        'empty_scope' => '当前范围没有可复制照片',
        _ => '当前不可用',
      };
    }
    final count = option.logicalAssets;
    final suffix = count == null ? '预检后显示数量' : '$count 张逻辑照片';
    return '${option.scope.label} · $suffix';
  }

  Widget _deviceSections(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _SectionTitle('源设备'),
      if (!state.devicesFresh && !state.loadingDevices && state.devices.isNotEmpty) const Text('设备状态待确认，当前显示上次记录。', key: Key('copy-devices-cached')),
      if (state.loadingDevices)
        const _LoadingPlaceholder()
      else if (state.sourceMediaId == null)
        _EmptyDeviceHint(state.devicesFresh ? '没有可用于复制的源设备' : '源设备状态暂时无法确认，请重新检测', occupiedHint: state.occupiedByRunningJob)
      else
        _SectionCard(
          title: '后端自动识别（只读）',
          child: Text(state.sourceDisplayName ?? state.sourceMediaId!),
        ),
      const SizedBox(height: 14),
      const _SectionTitle('目标设备'),
      if (state.loadingDevices)
        const _LoadingPlaceholder()
      else if (_targetCandidates(state).isEmpty)
        _EmptyDeviceHint(state.devicesFresh ? '没有可用的目标设备，请检查盒子外接存储' : '目标设备状态暂时无法确认，请重新检测', occupiedHint: state.occupiedByRunningJob)
      else
        for (final device in _targetCandidates(state))
          StorageDeviceCard(
            device: device,
            role: '目标设备',
            selected: state.targetMediaId == device.mediaId,
            lastUsedForBatch: _isLastUsedForBatch(device.mediaId, context, state.batchId),
            onTap: () => onTargetSelected(device.mediaId),
          ),
      if (state.occupiedByRunningJob) _OccupiedJobHint(task: state.blockingTask),
      if (state.targetMediaId == null && state.preferredTargetMediaId != null) ...[
        const SizedBox(height: 4),
        const Text(
          '上次使用的目标设备当前不可用，请重新选择；不会自动切换到其他设备。',
          style: TextStyle(color: AppColors.danger, fontSize: 12.5),
        ),
      ],
    ],
  );

  /// 目标列表包含在线可选设备与「在场但被禁用」的设备，卡片必须显示不可选
  /// 原因，不得仅灰掉选项（§4.3）。
  static List<StorageDeviceSummary> _targetCandidates(CopyConfigState state) {
    return state.targetCandidates;
  }

  static bool _isLastUsedForBatch(
    String mediaId,
    BuildContext context,
    String? batchId,
  ) {
    final id = batchId?.trim();
    if (id == null || id.isEmpty) return false;
    final dependencies = BirdCompanionScope.maybeOf(context);
    if (dependencies == null) return false;
    return dependencies.settingsStore.read().batchTargetPreferences[id] == mediaId;
  }

  Widget _reviewExportSection(BuildContext context) => _SectionCard(
    title: '随副本保存审阅信息',
    child: Column(
      children: [
        SwitchListTile(
          key: const Key('copy-review-export-toggle'),
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.description_outlined, color: AppColors.brand),
          title: const Text('保存 XMP 与审阅 CSV', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(state.reviewExportReady ? '在目标盘写入评分、标签、鸟种和保留状态' : '当前盒子尚未开放审阅信息导出，仍可正常复制照片'),
          value: state.reviewExport.enabled,
          onChanged: state.loadingDevices || !state.reviewExportReady ? null : onReviewExportChanged,
        ),
        if (state.reviewExport.enabled)
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('写入策略由盒子固定为 safe_embed_first。'),
          ),
      ],
    ),
  );

  String _previewRequirementText() {
    if (state.scope == CopyScope.selectedAssets && state.selectionId == null) {
      return '需要先创建选择快照，请返回相册重新发起。';
    }
    // 设备与策略都齐了却仍不可预检时，唯一残项是 scope 可用性；把盒子的
    // 不可用原因透出，而不是停在含糊的「请选择完整配置」（现场排查发现：
    // 全量备份被 scope-options 判 unavailable 时按钮禁用原因无处显示）。
    if (state.conflictStrategy != null && state.sourceMediaId != null && state.targetMediaId != null) {
      final option = state.currentScopeOption;
      if (option != null && !option.available) {
        return option.unavailableReason == 'unsupported' ? '当前盒子不支持${state.scope.label}，请返回任务中心改用其他复制方式。' : '当前复制范围暂不可用（${option.unavailableReason ?? '盒子未提供原因'}），请稍后重试。';
      }
    }
    if (state.conflictStrategy == null) return '请先选好「遇到重名」怎么处理';
    if (state.sourceMediaId == null || state.targetMediaId == null) {
      return '请先选好相机卡和目标硬盘';
    }
    return '请先补全上方选项后再核对';
  }
}

class CopyFinalConfirmationStep extends StatelessWidget {
  const CopyFinalConfirmationStep({
    super.key,
    required this.state,
    required this.onBack,
    required this.onRefreshPreview,
    required this.onSubmit,
    this.onPairPolicyChanged,
    this.lowBatteryPercent,
    this.onInspectChanged,
  });

  final CopyConfigState state;
  final VoidCallback? onBack;
  final VoidCallback? onRefreshPreview;
  final VoidCallback onSubmit;
  final ValueChanged<PairPolicy>? onPairPolicyChanged;
  final int? lowBatteryPercent;
  final ValueChanged<bool>? onInspectChanged;

  @override
  Widget build(BuildContext context) {
    final preview = state.preview;
    final blockReason = state.submissionBlockReason;
    final canSubmit = blockReason == null && !state.loadingPreview && !state.submitting;
    final insufficient = preview != null && !preview.hasEnoughSpace;
    final skippedCount = preview?.skippedFileCount ?? 0;
    final checkedFiles = preview == null ? 0 : preview.plannedFileCount + skippedCount;
    final stageBody = preview == null
        ? null
        : insufficient
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.error_outline_rounded, size: 16, color: TaskUi.danger),
                  const SizedBox(width: 5),
                  const Text(
                    '空间不够',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: TaskUi.danger),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      preview.target.presentationName,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: TaskUi.ink2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '差 ${_formatBytes((preview.totalBytes + preview.safetyReserveBytes - preview.targetFreeBytes).clamp(0, preview.totalBytes + preview.safetyReserveBytes))} 放不下',
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: TaskUi.danger),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.check_circle_outline_rounded, size: 18, color: TaskUi.brandInk),
                  const SizedBox(width: 6),
                  Text(
                    state.fullBackup ? '核对备份' : '存盘前核对',
                    style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: TaskUi.brandInk),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      preview.target.presentationName,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: TaskUi.ink2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 6,
                children: [
                  Text(
                    _formatCount(preview.plannedFileCount),
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w700,
                      color: TaskUi.ink,
                      height: 1.05,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 3),
                    child: Text(
                      '个文件预计写入',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: TaskUi.ink2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '本次预计写入 ${_formatBytes(preview.totalBytes)}${skippedCount > 0 ? ' · 已跳过 ${_formatCount(skippedCount)} 个重名文件（共检查 ${_formatCount(checkedFiles)} 项）' : ' · 共检查 ${_formatCount(checkedFiles)} 项'}',
                style: const TextStyle(fontSize: 16, color: TaskUi.ink2, height: 1.4),
              ),
            ],
          );

    return _CopyFlowFrame(
      key: const Key('copy-final-confirmation-step'),
      title: state.fullBackup ? '备份整张卡' : '复制到目标盘',
      subtitle: '最后确认',
      loading: state.loadingPreview || state.submitting,
      onBack: onBack,
      stageBody: stageBody,
      stickyFooter: true,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StateMessages(state: state, showRefreshDevices: false),
          if (state.planNotice != null)
            Text(
              state.planNotice!,
              key: const Key('copy-plan-changed'),
              style: const TextStyle(color: TaskUi.amber, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          if (state.loadingPreview || state.checkingPlan)
            TextButton(
              onPressed: context.read<CopyConfigCubit>().cancelPlanVerification,
              child: const Text('取消核对'),
            ),
          if (insufficient) ...[
            TaskV4bPrimaryButton(
              key: const Key('copy-v4b-change-disk'),
              label: '换一块盘',
              onPressed: state.loadingPreview || state.submitting ? null : onBack,
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('copy-return-to-edit'),
              onPressed: state.loadingPreview || state.submitting ? null : onBack,
              style: TextButton.styleFrom(
                foregroundColor: TaskUi.muted,
                minimumSize: const Size(double.infinity, 48),
                textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
              child: Text(state.fullBackup ? '先不备份' : '先不存盘'),
            ),
          ] else ...[
            SizedBox(
              width: double.infinity,
              height: TaskUi.primaryButtonHeight,
              child: FilledButton(
                key: const Key('copy-final-submit'),
                onPressed: canSubmit ? onSubmit : null,
                style: FilledButton.styleFrom(
                  backgroundColor: TaskUi.forest,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
                  textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                child: Text(
                  state.checkingPlan
                      ? '正在核对…'
                      : state.submitting
                      ? '正在开始…'
                      : preview != null
                      ? (state.fullBackup ? '备份到 ${preview.target.presentationName}' : '复制到 ${preview.target.presentationName}')
                      : (state.fullBackup ? '开始备份' : '开始复制'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (blockReason != null) ...[
              const SizedBox(height: 10),
              TaskV4bLeftAnchorError(title: '暂时不能开始', detail: blockReason),
            ],
            const SizedBox(height: 8),
            TextButton(
              key: const Key('copy-return-to-edit'),
              onPressed: state.loadingPreview || state.submitting ? null : onBack,
              style: TextButton.styleFrom(
                foregroundColor: TaskUi.muted,
                minimumSize: const Size(double.infinity, 48),
                textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
              child: const Text('返回修改'),
            ),
          ],
        ],
      ),
      children: [
        if (!state.fullBackup)
          TaskV4bHairlineRow(
            key: const Key('copy-confirm-pair-policy-row'),
            label: '复制策略',
            value: copyPairPolicyV4bTitle(state.pairPolicy),
            subtitle: state.loadingPreview ? '正在重新核对…' : null,
            actionLabel: onPairPolicyChanged != null ? '更改' : null,
            onAction: onPairPolicyChanged == null
                ? null
                : () async {
                    final picked = await showCopyPairPolicyV4bSheet(
                      context,
                      initial: state.pairPolicy,
                    );
                    if (picked != null && picked != state.pairPolicy) {
                      onPairPolicyChanged!(picked);
                    }
                  },
          ),
        if (preview == null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (state.loadingPreview) const LinearProgressIndicator(),
                Text(
                  state.loadingPreview ? '正在核对文件数与硬盘空间…' : (state.preflightNotice ?? '请重新核对后再开始。'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.ink),
                ),
                const SizedBox(height: 12),
                TaskV4bSecondaryButton(
                  key: const Key('copy-recheck-preview'),
                  label: '重新核对',
                  onPressed: state.loadingPreview || state.submitting || !state.sessionAvailable ? null : onRefreshPreview,
                ),
              ],
            ),
          ),
        ] else if (insufficient) ...[
          Container(
            key: const Key('copy-v4b-insufficient-space'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: TaskUi.dangerBand,
              borderRadius: BorderRadius.circular(10),
            ),
            child: TaskV4bLeftAnchorError(
              title: '${preview.target.presentationName}空间不够',
              detail: '需要 ${_formatBytes(preview.totalBytes)}，盘里只剩 ${_formatBytes(preview.targetFreeBytes)}',
              reassurance: state.fullBackup ? '备份还没开始，卡和硬盘里的文件都没动' : '还没开始存入，卡和硬盘里的文件都没动',
            ),
          ),
        ] else ...[
          if (!state.fullBackup)
            TaskV4bHairlineRow(
              key: const Key('copy-confirm-ledger-photos'),
              label: '确认照片',
              value: '${_formatCount(preview.logicalPhotoCount)} 张',
            ),
          TaskV4bHairlineRow(
            key: const Key('copy-confirm-ledger-checked'),
            label: '所选文件总量',
            value: '${_formatCount(checkedFiles)} 个文件',
            subtitle: state.fullBackup ? '照片与视频原样核对' : copyPairPolicyShortLabel(state.pairPolicy),
          ),
          TaskV4bHairlineRow(
            key: const Key('copy-confirm-ledger-write'),
            label: '本次预计写入',
            value: '${_formatCount(preview.plannedFileCount)} 个文件（约 ${_formatBytes(preview.totalBytes)}）',
            subtitle: skippedCount > 0
                ? '重名跳过 ${_formatCount(skippedCount)} 个文件（${copyConflictV4bTitle(state.conflictStrategy)}，注意同名可能不是同一张图）'
                : copyConflictV4bTitle(state.conflictStrategy),
          ),
          TaskV4bHairlineRow(
            key: const Key('copy-confirm-ledger-target'),
            label: state.fullBackup ? '备份到' : '目标硬盘',
            value: preview.target.presentationName,
            subtitle: '余 ${_formatBytes(preview.targetFreeBytes)} · 存完约余 ${_formatBytes((preview.targetFreeBytes - preview.totalBytes).clamp(0, preview.targetFreeBytes))}',
          ),
          const SizedBox(height: 12),
          const Padding(
            key: Key('copy-production-safety-notice'),
            padding: EdgeInsets.symmetric(vertical: 4),
            child: TaskV5SafetyAnchor(
              text: '原片不动，存完前别拔卡',
            ),
          ),
          if (lowBatteryPercent != null) ...[
            const SizedBox(height: 12),
            Container(
              key: const Key('copy-low-battery-warning'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: TaskUi.amberSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '盒子电量仅剩 $lowBatteryPercent%，建议接电源后再继续。',
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: TaskUi.amber),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              key: const Key('copy-preview-items-open'),
              onPressed: () async {
                final repository = BirdCompanionScope.maybeOf(context)?.copyJobRepository;
                if (repository == null) return;
                onInspectChanged?.call(true);
                try {
                  await showCopyPreviewItemsSheet(
                    context,
                    repository: repository,
                    previewToken: preview.previewToken,
                    summaryFileCount: preview.plannedFileCount,
                    verifiedPlan: state.planIntegrity,
                  );
                } finally {
                  onInspectChanged?.call(false);
                }
              },
              icon: const Icon(Icons.list_alt_rounded, size: 19, color: TaskUi.ink2),
              label: Text(
                '查看文件清单（${state.planIntegrity?.verified == true ? '${state.planIntegrity!.items.length} 条' : '${preview.plannedFileCount} 个'}）',
                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: TaskUi.ink2),
              ),
            ),
          ),
          if (preview.isExpired) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.timer_off_outlined, color: AppColors.danger, size: 18),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '预检已过期，请重新获取后再创建任务。',
                    style: TextStyle(color: AppColors.danger, fontSize: 13),
                  ),
                ),
                TextButton(onPressed: onRefreshPreview, child: const Text('重新获取')),
              ],
            ),
          ],
        ],
        if (!state.submitted)
          Center(
            child: TextButton.icon(
              key: const Key('copy-refresh-devices'),
              onPressed: state.refreshingDevices || state.loadingDevices || state.submitting ? null : () => context.read<CopyConfigCubit>().refreshDevices(),
              style: TextButton.styleFrom(
                foregroundColor: TaskUi.brandInk,
                minimumSize: const Size(0, TaskUi.minTouch),
                textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500),
              ),
              icon: const Icon(Icons.refresh_rounded, size: 20),
              label: Text(state.refreshingDevices ? '正在检测设备…' : '重新检测设备'),
            ),
          ),
      ],
    );
  }
}

class _CopyFlowFrame extends StatelessWidget {
  const _CopyFlowFrame({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    required this.loading,
    this.footer,
    this.stickyFooter = false,
    this.stageBody,
    this.onBack,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget? footer;
  final bool stickyFooter;
  final Widget? stageBody;
  final bool loading;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      backgroundColor: TaskUi.canvas,
      body: Column(
        children: [
          _CopyFlowHeader(
            title: title,
            subtitle: subtitle,
            stageBody: stageBody,
            onBack: onBack,
          ),
          if (loading)
            const LinearProgressIndicator(
              minHeight: 3,
              backgroundColor: TaskUi.sep,
              color: TaskUi.brand,
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(TaskUi.gutter, 12, TaskUi.gutter, stickyFooter ? 16 : 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...children,
                  if (footer != null && !stickyFooter) ...[
                    const SizedBox(height: 18),
                    footer!,
                  ],
                ],
              ),
            ),
          ),
          if (footer != null && stickyFooter)
            Container(
              decoration: const BoxDecoration(
                color: TaskUi.canvas,
                border: Border(top: BorderSide(color: TaskUi.sep, width: 1)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 10, TaskUi.gutter, 8),
                  child: footer!,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _CopyFlowHeader extends StatelessWidget {
  const _CopyFlowHeader({
    required this.title,
    required this.subtitle,
    this.stageBody,
    this.onBack,
  });

  final String title;
  final String subtitle;
  final Widget? stageBody;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    return Semantics(
      key: const Key('copy-flow-titlebar'),
      container: true,
      header: true,
      label: '$title，$subtitle',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: TaskUi.canvas,
            padding: EdgeInsets.fromLTRB(4, topPad + 4, 4, 4),
            child: SizedBox(
              height: kToolbarHeight,
              child: NavigationToolbar(
                centerMiddle: true,
                middleSpacing: 4,
                leading: TextButton.icon(
                  key: const Key('copy-flow-back'),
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
                  key: const Key('copy-flow-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: TaskUi.ink,
                    fontSize: 21,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                trailing: TextButton.icon(
                  onPressed: () => showTaskV5HelpSheet(context, helpContext: TaskV5HelpContext.copy),
                  icon: const Icon(Icons.help_outline_rounded, size: 21),
                  label: const Text('帮助'),
                  style: TextButton.styleFrom(
                    foregroundColor: TaskUi.ink2,
                    minimumSize: const Size(0, TaskUi.minTouch),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ),
          ),
          if (stageBody != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 12, TaskUi.gutter, 14),
              decoration: const BoxDecoration(
                color: TaskUi.band,
                border: Border(
                  top: BorderSide(color: TaskUi.sep, width: 1),
                  bottom: BorderSide(color: TaskUi.sep, width: 1),
                ),
              ),
              child: stageBody!,
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 4, TaskUi.gutter, 10),
              decoration: const BoxDecoration(
                color: TaskUi.canvas,
                border: Border(bottom: BorderSide(color: TaskUi.sep, width: 1)),
              ),
              child: Text(
                subtitle,
                key: const Key('copy-flow-subtitle'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: TaskUi.ink2,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: TaskUi.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(TaskUi.tileRadius),
      side: const BorderSide(color: TaskUi.hair, width: 1.2),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: TaskUi.ink,
              fontSize: 18.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.forestDeep,
        fontSize: 19,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _StateMessages extends StatelessWidget {
  const _StateMessages({required this.state, this.showRefreshDevices = true});

  final CopyConfigState state;
  final bool showRefreshDevices;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // RC3 能力门控：预检 COPY_SCOPE_UNSUPPORTED（01 文档 §二 P0-2），
      // 不得进入创建流程；琥珀提示而非错误红字。
      if (state.loadingPreview) const Text('正在核对预检…', key: Key('copy-plan-checking')),
      if (state.planIntegrity?.message != null)
        Text(
          state.planIntegrity!.message!,
          key: const Key('copy-plan-integrity-notice'),
          style: const TextStyle(color: AppColors.danger, fontSize: 12.5),
        ),
      if (state.scopeUnavailable) ...[
        const SizedBox(height: 8),
        Container(
          key: const Key('copy-scope-unavailable-notice'),
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.amberLight,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.warning.withValues(alpha: .4)),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, color: AppColors.warning, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '当前盒子不支持全量备份，本次不会创建任务。'
                  '可以使用「复制照片」按批次或按选择复制。',
                  style: TextStyle(fontSize: 13, height: 1.35),
                ),
              ),
            ],
          ),
        ),
      ],
      if (state.devicesError != null) ...[
        const SizedBox(height: 8),
        Text(
          _errorText(state.devicesError!),
          style: const TextStyle(color: AppColors.danger, fontSize: 12.5),
        ),
      ],
      if (state.preflightNotice != null) ...[
        const SizedBox(height: 8),
        Container(
          key: const Key('copy-preflight-notice'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: const BoxDecoration(
            color: TaskUi.amberBand,
            borderRadius: BorderRadius.all(Radius.circular(10)),
            border: Border(left: BorderSide(color: TaskUi.amber, width: 3.5)),
          ),
          child: Text(
            state.preflightNotice!,
            style: const TextStyle(color: TaskUi.ink, fontSize: 16.5, fontWeight: FontWeight.w500, height: 1.45),
          ),
        ),
      ],
      if (showRefreshDevices && !state.submitted)
        Center(
          child: TextButton.icon(
            key: const Key('copy-refresh-devices'),
            onPressed: state.refreshingDevices || state.loadingDevices || state.submitting ? null : () => context.read<CopyConfigCubit>().refreshDevices(),
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.brandInk,
              minimumSize: const Size(0, TaskUi.minTouch),
              textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500),
            ),
            icon: const Icon(Icons.refresh_rounded, size: 20),
            label: Text(state.refreshingDevices ? '正在检测设备…' : '重新检测设备'),
          ),
        ),
      if (state.error != null && !state.scopeUnavailable) ...[
        const SizedBox(height: 8),
        TaskV4bLeftAnchorError(
          title: '暂时无法继续',
          detail: _errorText(state.error!),
          reassurance: '还没开始存盘，相机卡和硬盘里的文件都没动',
        ),
      ],
    ],
  );

  static String _errorText(Object error) {
    final message = UserMessageMapper.fromCopyConfigurationError(error);
    return '${message.title}：${message.message}';
  }
}

class _LoadingPlaceholder extends StatelessWidget {
  const _LoadingPlaceholder();

  @override
  Widget build(BuildContext context) => const Card(
    child: SizedBox(height: 96, child: Center(child: CircularProgressIndicator())),
  );
}

/// v10 返修问题 6：占用态提供"查看当前任务"入口，不再诱导反复检测设备。
class _OccupiedJobHint extends StatelessWidget {
  const _OccupiedJobHint({this.task});
  final BlockingCopyTask? task;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        const Icon(Icons.schedule_rounded, size: 16, color: AppColors.pending),
        const SizedBox(width: 6),
        const Expanded(
          child: Text('设备正被进行中的复制任务占用，任务结束后自动恢复。', style: TextStyle(color: AppColors.pending, fontSize: 12.5)),
        ),
        _ViewCurrentJobButton(task: task),
      ],
    ),
  );
}

class _EmptyDeviceHint extends StatelessWidget {
  const _EmptyDeviceHint(this.text, {this.occupiedHint = false});

  final String text;

  /// v10 问题 6：占用不是断线，图标与语义与"设备拔出"区分。
  final bool occupiedHint;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Icon(occupiedHint ? Icons.schedule_rounded : Icons.usb_off_rounded, color: occupiedHint ? AppColors.pending : AppColors.inkMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(occupiedHint ? '设备正被进行中的复制任务占用，任务结束后自动恢复。' : text, style: const TextStyle(color: AppColors.inkMuted, fontSize: 13)),
          ),
          if (occupiedHint) const _ViewCurrentJobButton(),
        ],
      ),
    ),
  );
}

/// v10 返修问题 6：占用态提供"查看当前任务"入口，不再诱导反复检测设备。
class _ViewCurrentJobButton extends StatelessWidget {
  const _ViewCurrentJobButton({this.task});
  final BlockingCopyTask? task;

  @override
  Widget build(BuildContext context) => TextButton(
    key: const Key('copy-view-current-job'),
    onPressed: () {
      final blocking = task;
      if (blocking?.kind == 'copy') {
        Navigator.of(context).pushNamed(BirdRoutes.copyJobDetail, arguments: CopyJobDetailArgs(blocking!.id));
      } else if (blocking?.kind == 'smart_follow') {
        Navigator.of(context).pushNamed(BirdRoutes.smartFollowRun, arguments: SmartFollowRunArgs(blocking!.id));
      } else {
        Navigator.of(context).pushNamed(BirdRoutes.copyJobs);
      }
    },
    child: const Text('查看当前任务'),
  );
}

String _formatBytes(int bytes) => bytes >= 1024 * 1024 * 1024 ? '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB' : '${(bytes / 1024 / 1024).toStringAsFixed(0)} MB';

String _formatCount(int value) => value.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (match) => '${match[1]},',
);
