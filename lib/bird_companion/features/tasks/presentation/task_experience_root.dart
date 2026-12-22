import 'dart:async';
import 'package:aves/bird_companion/core/widgets/bird_feedback.dart';
import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/models/job_models.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/jobs/domain/import_analysis_models.dart';
import 'package:aves/bird_companion/features/recognition/recognition_widgets.dart';
import 'package:aves/bird_companion/features/smart_follow/presentation/entry/smart_follow_task_tile.dart';
import 'package:aves/bird_companion/features/smart_follow/presentation/entry/smart_follow_entry_section.dart';
import 'package:aves/bird_companion/features/smart_follow/presentation/entry/smart_follow_configuration_controller.dart';
import 'package:aves/bird_companion/features/smart_follow/presentation/entry/smart_follow_creation_service.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_repository.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/active_copy_jobs_banner.dart';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/core/sync/pending_operation.dart';
import 'package:aves/bird_companion/features/gallery/domain/gallery_copy_scope.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_destination_resolver.dart';
import 'package:aves/bird_companion/features/jobs/domain/job_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/batch_setup_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/sd_card_flow_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_detail_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_home_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/production_task_result_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_sync_result_sheet.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_sync_job_summary_sheet.dart';
import 'package:aves/bird_companion/features/tasks/presentation/repository_task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_live_slot.dart';
import 'package:flutter/material.dart';

/// Production task tab backed by the box storage, project and job APIs.
class TaskExperienceRoot extends StatefulWidget {
  const TaskExperienceRoot({
    super.key,
    required this.onOpenGallery,
    this.onAnalysisCompleted,
  });

  final ValueChanged<GalleryArgs> onOpenGallery;
  final ValueChanged<String>? onAnalysisCompleted;

  @override
  State<TaskExperienceRoot> createState() => _TaskExperienceRootState();
}

class _TaskExperienceRootState extends State<TaskExperienceRoot> with WidgetsBindingObserver {
  RepositoryTaskExperienceController? _controller;
  StreamSubscription<BirdJobStatus>? _analysisSubscription;
  StreamSubscription<String>? _copySubscription;
  var _autoOpeningReport = false;
  final Set<String> _openingReportJobs = {};
  var _syncing = false;
  bool _openingTask = false;
  bool _openingCopy = false;
  bool _openingHistory = false;
  bool _visible = false;
  Timer? _copyDiscovery;
  int? _followDiscoveryGeneration;
  DefaultTargetStorage? _defaultTargetStorage;
  DateTime? _defaultTargetFetchedAt;
  String? _defaultTargetDeviceId;
  bool _fetchingDefaultTarget = false;
  List<PhotoSummary> _previewPhotos = const [];
  List<PhotoSummary> _batchPhotosPool = const [];
  Map<String, SubjectBox> _previewFocusBoxes = const {};
  String? _previewBatchId;
  bool _fetchingPreviewPhotos = false;
  int? _pendingRetryCopyCount;
  bool _fetchingRetryCopyCount = false;
  static const _defaultTargetCacheTtl = Duration(seconds: 15);
  bool get _canAutoNavigate => mounted && _visible && !_openingTask && !_openingCopy && !_openingHistory && !_syncing && _controller?.acting != true && (ModalRoute.isCurrentOf(context) ?? true);
  bool _stillCompleted(String jobId) => _controller?.jobs.any((job) => job.id == jobId && job.state == BirdJobState.completed) == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _copyDiscovery = Timer.periodic(const Duration(seconds: 12), (_) => _discoverCopies());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _followDiscoveryGeneration = null;
      _discoverFollow();
      _discoverCopies();
      unawaited(_refreshDefaultTargetStorage(force: true));
    }
  }

  void _discoverCopies() {
    if (!mounted || !_visible) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
    unawaited(BirdCompanionScope.of(context).copyJobRecovery.recover());
    unawaited(_refreshDefaultTargetStorage());
    unawaited(_refreshPreviewPhotos());
    unawaited(_refreshPendingRetryCopyCount());
  }

  Future<void> _refreshPendingRetryCopyCount() async {
    if (!mounted || _fetchingRetryCopyCount) return;
    final controller = _controller;
    if (controller == null || controller.connectionState != TaskConnectionState.connected) {
      if (_pendingRetryCopyCount != null) setState(() => _pendingRetryCopyCount = null);
      return;
    }
    final deps = BirdCompanionScope.of(context);
    final deviceId = deps.deviceSessionCubit.state.device?.id;
    if (deviceId == null || !deps.copyJobRecovery.canRead(deviceId)) return;
    _fetchingRetryCopyCount = true;
    try {
      final page = await deps.copyJobRepository.listJobs();
      if (!mounted) return;
      final count = page.items
          .where(
            (item) =>
                !item.isFollowChild &&
                (item.state == CopyJobState.completedWithErrors || item.state == CopyJobState.failed),
          )
          .length;
      if (_pendingRetryCopyCount != count) setState(() => _pendingRetryCopyCount = count);
    } catch (_) {
      // 读取失败时自动回退至本地缓存计数，不阻断首页。
    } finally {
      _fetchingRetryCopyCount = false;
    }
  }

  /// V5 屏 2 1+3 真图画廊：轻量读取活跃批次前 16 张照片，选 4 张展示并保留整池供点图直达暗室挑片。
  Future<void> _refreshPreviewPhotos({bool force = false}) async {
    if (!mounted) return;
    final controller = _controller;
    final batchId = controller?.activeBatchId?.trim();
    if (controller == null || controller.connectionState != TaskConnectionState.connected || batchId == null || batchId.isEmpty) {
      if (_previewPhotos.isNotEmpty || _batchPhotosPool.isNotEmpty || _previewBatchId != null) {
        setState(() {
          _previewPhotos = const [];
          _batchPhotosPool = const [];
          _previewFocusBoxes = const {};
          _previewBatchId = null;
        });
      }
      return;
    }
    if (!force && _previewBatchId == batchId && _previewPhotos.isNotEmpty) return;
    if (_fetchingPreviewPhotos) return;
    final repo = BirdCompanionScope.of(context).photoRepository;
    const query = PhotoQuery(pageSize: 16);
    if (!force && _previewPhotos.isEmpty && repo is PhotoCachedQueryRepository) {
      final cached = (repo as PhotoCachedQueryRepository).cachedPage(batchId, query);
      if (cached != null && cached.items.isNotEmpty) {
        setState(() {
          _previewBatchId = batchId;
          _batchPhotosPool = cached.items;
          _previewPhotos = _pickDiversePreviewPhotos(cached.items);
        });
      }
    }
    _fetchingPreviewPhotos = true;
    try {
      final page = await repo.page(batchId, query);
      if (!mounted) return;
      if (_controller?.connectionState != TaskConnectionState.connected || _controller?.activeBatchId?.trim() != batchId) return;
      final picked = _pickDiversePreviewPhotos(page.items);
      setState(() {
        _previewBatchId = batchId;
        _batchPhotosPool = page.items;
        _previewPhotos = picked;
      });
      unawaited(_refreshPreviewFocusBoxes(batchId, picked));
    } catch (_) {
      // 可选画廊预览失败时不报错、不占位、不造假图。
    } finally {
      _fetchingPreviewPhotos = false;
    }
  }

  /// 轻量读取首页 4 张叠层卡片的主鸟检测框，用于智能对准鸟头与上半躯干。
  Future<void> _refreshPreviewFocusBoxes(String batchId, List<PhotoSummary> photos) async {
    if (!mounted || photos.isEmpty) return;
    final repo = BirdCompanionScope.of(context).reviewRepository;
    final next = Map<String, SubjectBox>.of(_previewFocusBoxes);
    var changed = false;
    for (final photo in photos.take(4)) {
      if (next.containsKey(photo.id)) continue;
      try {
        final detail = await repo.detail(photo.id);
        if (!mounted || _previewBatchId != batchId) return;
        if (detail.photo.subjects.isNotEmpty) {
          next[photo.id] = detail.photo.subjects.first;
          changed = true;
        }
      } catch (_) {
        // 单张详情读取失败时保留默认偏上构图，不阻断首页。
      }
    }
    if (changed && mounted && _previewBatchId == batchId) {
      setState(() => _previewFocusBoxes = next);
    }
  }

  /// 点首页 1+3 画廊中的任意鸟片，直接进屏 4 暗室放大与挑片，返回后同步刷新首页数据。
  Future<void> _openPreviewPhoto(PhotoSummary photo) async {
    final controller = _controller;
    final batchId = controller?.activeBatchId?.trim();
    if (batchId == null || batchId.isEmpty || !mounted) return;
    final ordered = <PhotoSummary>[];
    final seen = <String>{};
    for (final item in [..._previewPhotos, ..._batchPhotosPool]) {
      if (seen.add(item.id)) ordered.add(item);
    }
    if (seen.add(photo.id)) ordered.insert(0, photo);
    final index = ordered.indexWhere((item) => item.id == photo.id).clamp(0, ordered.length - 1);
    final ids = ordered.map((item) => item.id).toList(growable: false);
    final batchName = controller?.activeBatch?.name.trim();
    await Navigator.of(context).pushNamed<void>(
      BirdRoutes.photoDetail,
      arguments: PhotoDetailArgs(
        photo.id,
        displayIndex: index + 1,
        totalCount: ordered.length,
        sequence: ids,
        groupMembers: ordered,
        reviewContext: ReviewContext(
          batchId: batchId,
          groupName: batchName?.isNotEmpty == true ? batchName : null,
          photoIds: ids,
          currentIndex: index,
        ),
      ),
    );
    if (!mounted) return;
    unawaited(controller?.refreshFromBox());
    unawaited(_refreshPreviewPhotos(force: true));
  }

  /// 优先挑选最多 4 张不同鸟种（且带有效缩略图、非失败态）的照片供首页预览与直达暗室。
  static List<PhotoSummary> _pickDiversePreviewPhotos(List<PhotoSummary> items) {
    final allWithThumb = items
        .where((p) => p.preview.thumbnailUri != null && p.preview.thumbnailUri.toString().isNotEmpty)
        .toList(growable: false);
    int rank(PhotoSummary p) => switch (p.preview.thumbnailStatus) {
      MediaAssetStatus.ready || MediaAssetStatus.legacy => 0,
      MediaAssetStatus.failed => 2,
      _ => 1,
    };
    final withThumb = [...allWithThumb]..sort((a, b) => rank(a).compareTo(rank(b)));
    final picked = <PhotoSummary>[];
    final seenSpecies = <String>{};
    for (final photo in withThumb) {
      final sp = photo.displaySpecies?.trim();
      if (sp != null && sp.isNotEmpty && !seenSpecies.contains(sp)) {
        seenSpecies.add(sp);
        picked.add(photo);
        if (picked.length == 4) return picked;
      }
    }
    for (final photo in withThumb) {
      if (!picked.contains(photo)) {
        picked.add(photo);
        if (picked.length == 4) return picked;
      }
    }
    return picked;
  }

  /// B2 默认目标盘状态（按后端交接报告缓存 15 秒，不造假容量）。
  Future<void> _refreshDefaultTargetStorage({bool force = false}) async {
    if (!mounted) return;
    final controller = _controller;
    if (controller == null || controller.connectionState != TaskConnectionState.connected) {
      if (_defaultTargetStorage != null || _defaultTargetDeviceId != null) {
        setState(() {
          _defaultTargetStorage = null;
          _defaultTargetFetchedAt = null;
          _defaultTargetDeviceId = null;
        });
      }
      return;
    }
    final deps = BirdCompanionScope.of(context);
    final repo = deps.copyJobRepository;
    if (repo is! CopyV4bExtensionRepository) return;
    final v4bRepo = repo as CopyV4bExtensionRepository;
    final deviceId = deps.deviceSessionCubit.state.device?.id;
    final deviceChanged = deviceId != _defaultTargetDeviceId;
    if (!force && !deviceChanged && _defaultTargetFetchedAt != null && DateTime.now().difference(_defaultTargetFetchedAt!) < _defaultTargetCacheTtl) {
      return;
    }
    if (_fetchingDefaultTarget) return;
    _fetchingDefaultTarget = true;
    try {
      final result = await v4bRepo.defaultTargetStorage();
      if (!mounted) return;
      if (deps.deviceSessionCubit.state.device?.id != deviceId || _controller?.connectionState != TaskConnectionState.connected) {
        return;
      }
      setState(() {
        _defaultTargetStorage = result;
        _defaultTargetFetchedAt = DateTime.now();
        _defaultTargetDeviceId = deviceId;
      });
    } catch (_) {
      // 可选摘要信息失败时不阻断首页，也不伪造磁盘容量。
    } finally {
      _fetchingDefaultTarget = false;
    }
  }

  Future<CopySafeRemoval> _safeRemoveCompletedJob(String copyJobId) async {
    final repo = BirdCompanionScope.of(context).copyJobRepository;
    if (repo is! CopyV4bExtensionRepository) {
      throw StateError('当前版本暂不支持真机安全拔卡接口');
    }
    final result = await (repo as CopyV4bExtensionRepository).safeRemoveCompletedJob(copyJobId);
    if (mounted && result.safeToRemove) {
      unawaited(_refreshDefaultTargetStorage(force: true));
    }
    return result;
  }

  void _discoverFollow() {
    if (!mounted || !_visible) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    if (_controller?.connectionState != TaskConnectionState.connected) {
      _followDiscoveryGeneration = null;
      return;
    }
    final repository = BirdCompanionScope.of(context).smartFollowRepository;
    if (_followDiscoveryGeneration == repository.deviceGeneration) return;
    _followDiscoveryGeneration = repository.deviceGeneration;
    unawaited(
      repository.discoverSessions().catchError((Object _) {
        // Do not block the whole tasks screen on an optional history request.
      }),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) {
      _followDiscoveryGeneration = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _discoverCopies());
    }
    _visible = visible;
    if (_controller != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _discoverFollow());
      return;
    }
    final dependencies = BirdCompanionScope.of(context);
    final controller = RepositoryTaskExperienceController(
      deviceRepository: dependencies.deviceRepository,
      storageRepository: dependencies.storageRepository,
      batchRepository: dependencies.batchRepository,
      jobRepository: dependencies.jobRepository,
      copyRepository: dependencies.copyRepository,
      copyJobRepository: dependencies.copyJobRepository,
      eventClient: dependencies.eventClient,
      deviceSessionCubit: dependencies.deviceSessionCubit,
      pendingOperationStore: dependencies.pendingOperationStore,
      dataChangeBus: dependencies.dataChangeBus,
      recognitionRepository: dependencies.recognitionRepository,
      smartFollowCreation: dependencies.smartFollowCreation,
      smartFollowConfiguration: (batch) => smartFollowConfigurationReader(dependencies, batch),
      importSmartFollowConfiguration: () => smartFollowConfigurationReader(dependencies, null),
      importAnalysis: dependencies.jobRepository is ImportWorkflowRepository ? dependencies.importAnalysisService : null,
      diagnostic: _diagnosticSink(dependencies),
    );
    _controller = controller;
    controller.addListener(_discoverFollow);
    controller.addListener(_onControllerChangedForStorage);
    _analysisSubscription = controller.analysisCompletedJobs.listen(
      (completedJob) async {
        final projectId = completedJob.sourceProjectId;
        if (projectId == null || !_stillCompleted(completedJob.id)) return;
        if (!_canAutoNavigate || controller.activeBatchId != projectId || controller.connectionState != TaskConnectionState.connected) return;
        final device = dependencies.smartFollowCreation.contextKey();
        if (dependencies.smartFollowCreation.hasStaged(projectId) || dependencies.smartFollowCreation.hasPending(projectId)) return;
        try {
          final capabilities = await dependencies.smartFollowRepository.capabilities();
          if (capabilities.canShowEntry) {
            for (final job in controller.jobs.where((job) => job.sourceProjectId == projectId && job.type.name == 'analysis')) {
              if (job.smartFollowSessionId != null || await dependencies.smartFollowRepository.refreshForJob(job.id) != null) return;
            }
          }
        } catch (_) {
          return; // Do not present recognition completion as follow completion.
        }
        if (!_canAutoNavigate || !_stillCompleted(completedJob.id) || controller.activeBatchId != projectId || controller.connectionState != TaskConnectionState.connected || dependencies.smartFollowCreation.contextKey() != device) return;
        final onAnalysisCompleted = widget.onAnalysisCompleted;
        if (onAnalysisCompleted != null) {
          onAnalysisCompleted(projectId);
        } else {
          widget.onOpenGallery(GalleryArgs(projectId));
        }
      },
    );
    _copySubscription = controller.copyCompletedJobs.listen((jobId) {
      if (!_canAutoNavigate || _autoOpeningReport || !dependencies.settingsStore.read().autoOpenReport) {
        return;
      }
      String? sourceProjectId;
      for (final job in controller.jobs) {
        if (job.id == jobId) {
          sourceProjectId = job.sourceProjectId?.trim();
          break;
        }
      }
      unawaited(
        _openReport(
          jobId,
          sourceProjectId,
          automatic: true,
        ),
      );
    });
    unawaited(controller.initialize());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _copyDiscovery?.cancel();
    _controller?.removeListener(_discoverFollow);
    _controller?.removeListener(_onControllerChangedForStorage);
    unawaited(_analysisSubscription?.cancel());
    unawaited(_copySubscription?.cancel());
    _controller?.dispose();
    super.dispose();
  }

  void _onControllerChangedForStorage() {
    if (!mounted) return;
    if (_controller?.connectionState != TaskConnectionState.connected) {
      if (_defaultTargetStorage != null || _defaultTargetDeviceId != null || _previewPhotos.isNotEmpty) {
        setState(() {
          _defaultTargetStorage = null;
          _defaultTargetFetchedAt = null;
          _defaultTargetDeviceId = null;
          _previewPhotos = const [];
          _batchPhotosPool = const [];
          _previewFocusBoxes = const {};
          _previewBatchId = null;
          _pendingRetryCopyCount = null;
        });
      }
      return;
    }
    unawaited(_refreshDefaultTargetStorage());
    unawaited(_refreshPreviewPhotos());
    unawaited(_refreshPendingRetryCopyCount());
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final supportsV4b = BirdCompanionScope.of(context).copyJobRepository is CopyV4bExtensionRepository;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        children: [
          if (controller.pendingImportStart)
            MaterialBanner(
              content: const Text('上次开始结果待确认，请恢复原请求，避免重复创建批次。'),
              actions: [
                TextButton(
                  onPressed: controller.acting || controller.connectionState != TaskConnectionState.connected
                      ? null
                      : () async {
                          try {
                            await controller.resumePendingImport();
                          } catch (error) {
                            if (context.mounted) _showError(context, error);
                          }
                        },
                  child: const Text('查询并恢复原开始'),
                ),
              ],
            ),
          Expanded(
            child: TaskHomePage(
              controller: controller,
              onOpenSdCard: _openSdCard,
              onOpenTask: _openTask,
              onStartTask: _startTask,
              onCopyAllDirectly: _copyAllDirectly,
              onOpenCopyJobs: _openCopyJobs,
              onOpenGallery: widget.onOpenGallery,
              onOpenGroupReview: (args) async {
                await Navigator.of(context).pushNamed<void>(BirdRoutes.groupReview, arguments: args);
                if (!mounted) return;
                unawaited(controller.refreshFromBox());
                _discoverCopies();
              },
              onOpenPreviewPhoto: (photo) => unawaited(_openPreviewPhoto(photo)),
              onReconnect: () => openReconnectConnection(context),
              onControl: _control,
              copyRecoveryBanner: _buildCopyOverview(context),
              copyJobRecovery: BirdCompanionScope.of(context).copyJobRecovery,
              pendingRetryCopyCount: _pendingRetryCopyCount,
              onHistoryClosed: () => unawaited(_refreshPendingRetryCopyCount()),
              onSafeRemoveCompletedJob: supportsV4b ? _safeRemoveCompletedJob : null,
              onOpenHelpCenter: () => Navigator.of(context).pushNamed<void>(BirdRoutes.settingsHelp),
              defaultTargetStorage: _defaultTargetStorage,
              previewPhotos: _previewPhotos,
              previewFocusBoxes: _previewFocusBoxes,
              liveSlotBuilder: (context, fallback) {
                final deps = BirdCompanionScope.of(context);
                return TaskV5LiveCopySlot(
                  recovery: deps.copyJobRecovery,
                  smartFollowRepository: deps.smartFollowRepository,
                  fallback: fallback,
                  onActiveFinished: () {
                    unawaited(_refreshDefaultTargetStorage(force: true));
                    unawaited(_refreshPendingRetryCopyCount());
                    unawaited(_controller?.refreshFromBox());
                  },
                  onCopyJobFinished: _handleBackgroundCopyFinished,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _handleBackgroundCopyFinished(CopyJobDetail detail) {
    unawaited(_refreshDefaultTargetStorage(force: true));
    unawaited(_refreshPendingRetryCopyCount());
    unawaited(_controller?.refreshFromBox());
    if (!mounted) return;
    final targetName = detail.targetDeviceLabel?.trim().isNotEmpty == true
        ? detail.targetDeviceLabel!.trim()
        : (detail.targetDevice?.displayName?.trim().isNotEmpty == true ? detail.targetDevice!.displayName!.trim() : '目标盘');
    final copied = detail.stats?.copiedFiles ?? 0;
    final failed = detail.stats?.failedFiles ?? 0;
    if (detail.state == CopyJobState.completedWithErrors || detail.state == CopyJobState.failed || failed > 0) {
      BirdFeedback.error(
        context,
        failed > 0
            ? '复制到 $targetName 部分完成：已存 $copied 个，$failed 个待重试（见「以前的任务」）'
            : '复制到 $targetName 未能全部完成，可在「以前的任务」重试',
      );
    } else if (detail.state == CopyJobState.completed) {
      BirdFeedback.success(context, '已全部复制到 $targetName（$copied 个文件），可在「以前的任务」安全拔盘');
    } else if (detail.state == CopyJobState.cancelled) {
      BirdFeedback.success(context, '复制到 $targetName 已停止，已存好的 $copied 个副本已保留');
    }
  }

  Widget _buildCopyOverview(BuildContext context) {
    final deps = BirdCompanionScope.of(context);
    final repository = deps.smartFollowRepository;
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) => Column(
        children: [
          for (final session in repository.knownSessions.where((session) => !session.isFinished))
            SmartFollowTaskTile(
              key: ValueKey('home-follow-${session.sessionId}'),
              repository: repository,
              recognitionJobId: session.recognitionJobId,
              onOpenRun: (id) => Navigator.of(context).pushNamed<void>(BirdRoutes.smartFollowRun, arguments: SmartFollowRunArgs(id, recognitionJobId: session.recognitionJobId)),
            ),
          ActiveCopyJobsBanner(recovery: deps.copyJobRecovery),
        ],
      ),
    );
  }

  /// 跳过挑选，直接把当前批次全部照片送进存盘确认页（不弹待确认拦截框）。
  Future<void> _copyAllDirectly() => guardBirdNavigation<void>(context, () async {
    final controller = _controller!;
    if (_openingCopy) return;
    if (!controller.canSubmitTaskWrites) {
      _showError(context, StateError('The task home state is refreshing'));
      return;
    }
    final batchId = controller.activeBatchId?.trim();
    if (batchId == null || batchId.isEmpty) {
      _showError(context, StateError('当前还没有可存盘的照片批次'));
      return;
    }
    final dependencies = BirdCompanionScope.of(context);
    final sourceDeviceId = dependencies.deviceSessionCubit.state.device?.id;
    _openingCopy = true;
    try {
      await Navigator.of(context).pushNamed<void>(
        BirdRoutes.copyConfirmation,
        arguments: CopyConfirmationArgs(
          batchId,
          scope: CopyScope.batchAllAssets.wireValue,
          enableSmartFollow: true,
          sourceDeviceId: sourceDeviceId,
        ),
      );
      if (mounted) {
        await controller.refreshFromBox();
        _discoverCopies();
      }
    } finally {
      _openingCopy = false;
    }
  });

  /// RC3 复制任务列表（独立于通用任务中心，不含 copy_jobs_v1 任务）。
  Future<void> _openCopyJobs() async {
    if (_openingHistory) return;
    _openingHistory = true;
    try {
      await Navigator.of(context).pushNamed<void>(BirdRoutes.copyJobs);
      await _controller?.refreshFromBox();
      _followDiscoveryGeneration = null;
      _discoverFollow();
    } finally {
      _openingHistory = false;
    }
  }

  Future<void> _startTask(TaskType type) => guardBirdNavigation<void>(context, () async {
    final controller = _controller!;
    try {
      if (!controller.canSubmitTaskWrites) {
        throw StateError('The task home state is refreshing');
      }
      switch (type) {
        case TaskType.importIndex:
          _openSdCard();
          return;
        case TaskType.aiAnalysis:
          final dependencies = BirdCompanionScope.of(context);
          // 这一批已经有识别任务时，入口是「看」：运行中看进度，完成看结果，
          // 失败/取消进入该任务真实支持的操作。不要为纯查看再弹一次识别配置，
          // 也不要因此重复创建一个识别任务。
          final existing = _analysisForActiveBatch();
          if (existing != null) {
            // 纯查看不应新建任务；记录实际打开的是哪一轮，便于和盒端任务列表对账。
            _trace(dependencies, {
              'event': 'analysis_entry',
              'entry_point': 'existing',
              'job_id': existing.id,
              'task_state': existing.state.name,
              'project_id': existing.sourceBatchId,
            });
            await _openTask(existing.id);
            return;
          }
          final batchId = controller.activeBatchId;
          if (batchId == null || batchId.trim().isEmpty) throw StateError('当前没有可用批次');
          _trace(dependencies, {
            'event': 'analysis_entry',
            'entry_point': 'new',
            'project_id': batchId,
          });
          final choice = await chooseRecognitionMode(
            context,
            dependencies.recognitionRepository,
            entryReader: smartFollowEntryReader(dependencies, batchId),
            configurationReader: smartFollowConfigurationReader(dependencies, batchId),
            creationService: dependencies.smartFollowCreation,
          );
          if (choice == null) return;
          if (choice.existingSessionId != null) {
            if (mounted) await Navigator.of(context).pushNamed<void>(BirdRoutes.smartFollowRun, arguments: SmartFollowRunArgs(choice.existingSessionId!));
            return;
          }
          if (choice.existingRecognitionJobId != null) {
            if (mounted) await _openTask(choice.existingRecognitionJobId!);
            return;
          }
          await dependencies.smartFollowCreation.discardStaged(batchId);
          await dependencies.recognitionRepository.rememberAnalysisOption(batchId, null);
          final jobId = await controller.startAnalysisForActiveProject(smartFollow: choice.config);
          if (mounted) await _openTask(jobId);
          return;
        case TaskType.copy:
          if (_openingCopy) return;
          final dependencies = BirdCompanionScope.of(context);
          final device = dependencies.deviceSessionCubit.state.device;
          final sourceDeviceId = device?.id;
          final batchId = controller.activeBatchId?.trim();
          if (batchId == null || batchId.isEmpty) {
            throw StateError('There is no active project to copy');
          }
          if (mounted) {
            _openingCopy = true;
            try {
              // 未确认的照片不默认流进复制：先把选择权交给用户。
              final pendingReview = _pendingReviewFor(batchId);
              if (pendingReview > 0) {
                final proceed = await _confirmPendingReview(batchId, pendingReview);
                if (proceed != true) {
                  if (mounted) widget.onOpenGallery(GalleryArgs(batchId));
                  return;
                }
              }
              if (!mounted) return;
              // 与相册复制入口共享同一份筛选/选择快照；没有快照时明确问一次，
              // 不能悄悄退回整批「已识别」（F07）。
              final savedQuery = readSavedAlbumQuery(cache: dependencies.cache, deviceId: sourceDeviceId, batchId: batchId);
              late final CopyConfirmationArgs args;
              if (savedQuery == null) {
                final copyRecognized = await _confirmCopyScope(batchId);
                if (copyRecognized != true) {
                  _trace(dependencies, {'event': 'copy_scope_resolved', 'scope_source': 'ask_album', 'device_id': sourceDeviceId, 'project_id': batchId});
                  if (mounted) widget.onOpenGallery(GalleryArgs(batchId));
                  return;
                }
                _trace(dependencies, {'event': 'copy_scope_resolved', 'scope_source': 'ask_recognized', 'scope': 'recognized_assets', 'device_id': sourceDeviceId, 'project_id': batchId});
                args = CopyConfirmationArgs(batchId, scope: 'recognized_assets', enableSmartFollow: true, sourceDeviceId: sourceDeviceId);
              } else {
                final savedFilter = savedQuery.multiBirdOnly ? null : savedQuery.toCopyFilterV1();
                _trace(dependencies, {
                  'event': 'copy_scope_resolved',
                  'scope_source': 'album_view',
                  'scope': savedQuery.multiBirdOnly || savedQuery.keepState == 'keep' ? 'selected_assets' : 'filtered_assets',
                  'filter_field_count': savedFilter?.length ?? 0,
                  'selection_present': savedQuery.multiBirdOnly || savedQuery.keepState == 'keep',
                  'device_id': sourceDeviceId,
                  'project_id': batchId,
                });
                args = await galleryCopyArgsForQuery(
                  batchId: batchId,
                  query: savedQuery,
                  photos: dependencies.photoRepository,
                  copies: dependencies.copyRepository,
                  deviceId: sourceDeviceId,
                  enableSmartFollow: true,
                  isCurrent: () => mounted && dependencies.deviceSessionCubit.state.isConnected && dependencies.deviceSessionCubit.state.device?.id == sourceDeviceId && controller.activeBatchId == batchId,
                );
              }
              if (!mounted) return;
              await Navigator.of(context).pushNamed<void>(BirdRoutes.copyConfirmation, arguments: args);
              await controller.refreshFromBox();
              // 创建后立即去发现当前复制任务，不等 12 秒轮询（F05）。
              _discoverCopies();
            } finally {
              _openingCopy = false;
            }
          }
          return;
        case TaskType.fullBackup:
          if (mounted) {
            await Navigator.of(context).pushNamed<void>(BirdRoutes.fullBackup);
            await controller.refreshFromBox();
          }
          return;
        case TaskType.sync:
          if (_syncing) return;
          if (controller.connectionState != TaskConnectionState.connected) {
            throw StateError('The box is not connected');
          }
          _syncing = true;
          try {
            final result = await BirdCompanionScope.of(
              context,
            ).birdSyncService.synchronize();
            await controller.refreshFromBox(includeScan: true);
            if (!mounted) return;
            final firstConflictProjectId = result.remainingOperations
                .where(
                  (operation) => operation.status == PendingOperationStatus.conflict && (operation.projectId?.trim().isNotEmpty ?? false),
                )
                .map((operation) => operation.projectId!.trim())
                .firstOrNull;
            await showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              builder: (_) => TaskSyncResultSheet(
                result: result,
                onOpenConflicts: firstConflictProjectId == null
                    ? null
                    : () => widget.onOpenGallery(
                        GalleryArgs(firstConflictProjectId),
                      ),
              ),
            );
            if (!mounted) return;
            final refreshError = controller.error;
            if (refreshError != null) _showError(context, refreshError);
          } finally {
            _syncing = false;
          }
          return;
      }
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  });

  void _openSdCard() {
    final controller = _controller!;
    controller.beginImportConfiguration();
    Map<String, dynamic>? selected;
    SmartFollowConfiguredIntent? selectedIntent;
    final configurationReady = ValueNotifier(true);
    Navigator.of(context)
        .push<void>(
          MaterialPageRoute<void>(
            builder: (sdContext) => SdCardFlowPage(
              controller: controller,
              onRescan: controller.rescan,
              onContinue: () {
                selected = null;
                selectedIntent = null;
                configurationReady.value = true;
                unawaited(
                  Navigator.of(sdContext).push<void>(
                    MaterialPageRoute<void>(
                      builder: (batchContext) => ValueListenableBuilder<bool>(
                        valueListenable: configurationReady,
                        builder: (_, ready, _) => BatchSetupPage(
                          controller: controller,
                          canStartImport: ready,
                          analysisOptions: RecognitionOptions(
                            repository: BirdCompanionScope.of(context).recognitionRepository,
                            onChanged: (value) => selected = value,
                            onConfigured: (value) => selectedIntent = value,
                            onReadyChanged: (value) => configurationReady.value = value,
                          ),
                          onStartImport: (batchName) async {
                            try {
                              await controller.startImportBatch(batchName, smartFollow: selected, smartFollowIntent: selectedIntent);
                              if (!batchContext.mounted) return;
                              final jobId = controller.currentJobId;
                              if (jobId == null) return;
                              unawaited(
                                Navigator.of(batchContext).pushReplacement<void, void>(
                                  MaterialPageRoute<void>(
                                    builder: (_) => TaskDetailPage(
                                      controller: controller,
                                      taskId: jobId,
                                      onReconnect: () => openReconnectConnection(context),
                                      incrementalPanel: ListenableBuilder(
                                        listenable: controller,
                                        builder: (_, _) => Column(
                                          children: [
                                            const Text('导入与索引完成后自动开始 AI 识别；浏览图片独立准备，符合条件的结果按已确认设置分批复制。'),
                                            for (final task in controller.tasks.where((task) => task.type == TaskType.aiAnalysis && task.sourceBatchId == controller.taskByIdOrNull(jobId)?.sourceBatchId))
                                              SmartFollowTaskTile(
                                                key: ValueKey('import-follow-${task.id}'),
                                                repository: BirdCompanionScope.of(context).smartFollowRepository,
                                                recognitionJobId: task.id,
                                                onOpenRun: (id) => Navigator.of(context).pushNamed<void>(BirdRoutes.smartFollowRun, arguments: SmartFollowRunArgs(id, recognitionJobId: task.id)),
                                              ),
                                          ],
                                        ),
                                      ),
                                      allowDemoCompletion: false,
                                      onControl: _control,
                                      onExportLog: _exportTaskLog,
                                    ),
                                  ),
                                ),
                              );
                            } catch (error) {
                              if (batchContext.mounted) {
                                _showError(batchContext, error);
                              }
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        )
        .whenComplete(configurationReady.dispose);
  }

  /// 诊断出口可能不存在（测试/裁剪环境）；它不能影响任何导航或复制决策。
  void Function(Map<String, Object?> event)? _diagnosticSink(BirdCompanionDependencies dependencies) {
    try {
      return dependencies.phoneDiagnostics.record;
    } catch (_) {
      return null;
    }
  }

  void _trace(BirdCompanionDependencies dependencies, Map<String, Object?> event) {
    try {
      dependencies.phoneDiagnostics.record(event);
    } catch (_) {
      // 诊断不能影响导航。
    }
  }

  /// 只有还在跑（或有暂停待续）的识别才显示「跟随识别」配置面板；
  /// 已完成/已取消的批次再弹配置，正是 F09 报的重复入口。
  bool _showsLiveRecognitionPanel(TaskSummary task) => switch (task.state) {
    TaskRunState.running || TaskRunState.queued || TaskRunState.paused => true,
    _ => false,
  };

  /// 当前批次最近的一轮识别任务；有它就不该再走「新建识别」配置。
  TaskSummary? _analysisForActiveBatch() {
    final controller = _controller;
    if (controller == null) return null;
    final batchId = controller.activeBatchId?.trim();
    if (batchId == null || batchId.isEmpty) return null;
    const priority = [
      TaskRunState.running,
      TaskRunState.queued,
      TaskRunState.paused,
      TaskRunState.failed,
      TaskRunState.completed,
      TaskRunState.cancelled,
    ];
    for (final state in priority) {
      for (final task in controller.tasks) {
        if (task.type != TaskType.aiAnalysis || task.state != state) continue;
        if (task.sourceBatchId?.trim() == batchId) return task;
      }
    }
    return null;
  }

  Future<void> _openTask(String taskId) async {
    if (_openingTask) return;
    _openingTask = true;
    try {
      await _openTaskOnce(taskId);
    } finally {
      _openingTask = false;
    }
  }

  Future<void> _openTaskOnce(String taskId) async {
    final controller = _controller!;
    try {
      await controller.refreshJobDetail(taskId);
    } catch (error) {
      if (mounted) {
        final message = UserMessageMapper.fromTaskReadError(error);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${message.title}：${message.message}')));
      }
      return;
    }
    if (!mounted) return;
    final refreshedTask = controller.taskByIdOrNull(taskId);
    if (refreshedTask == null) {
      _showError(context, StateError('任务已不在当前列表，请刷新后重试'));
      return;
    }
    final sourceProjectId = refreshedTask.sourceBatchId?.trim();
    final recognition = BirdCompanionScope.of(context).recognitionRepository;
    if (refreshedTask.type == TaskType.aiAnalysis) {
      try {
        final dependencies = BirdCompanionScope.of(context);
        final device = dependencies.smartFollowCreation.contextKey();
        // Existing sessions remain readable even when admission capability is
        // disabled. A capability check must not block viewing a finished job.
        {
          final session = await dependencies.smartFollowRepository.refreshForJob(taskId);
          if (!mounted || dependencies.smartFollowCreation.contextKey() != device) return;
          if (session != null) {
            await Navigator.of(context).pushNamed<void>(BirdRoutes.smartFollowRun, arguments: SmartFollowRunArgs(session.sessionId, recognitionJobId: taskId));
            return;
          }
        }
        // Incremental results are auxiliary to task navigation. A completed
        // task remains viewable even if the event endpoint is unavailable.
        try {
          await recognition.sync(taskId);
        } catch (_) {
          // Task detail was already refreshed from the authoritative endpoint.
        }
      } catch (_) {
        // Optional follow/event reads must not turn a valid AI detail into a
        // connection-error toast. The detail itself remains authoritative.
      }
      if (!mounted) return;
    }
    final sourceDeviceId = BirdCompanionScope.of(context).deviceSessionCubit.state.device?.id;
    final destination = refreshedTask.type == TaskType.aiAnalysis ? const TaskDestination.detail() : TaskDestinationResolver.resolve(refreshedTask, incrementalRecognition: recognition.snapshot(taskId) != null);
    switch (destination.kind) {
      case TaskDestinationKind.album:
        widget.onOpenGallery(
          GalleryArgs(destination.sourceProjectId!),
        );
        return;
      case TaskDestinationKind.copyResult:
        await _openReport(taskId, sourceProjectId);
        return;
      case TaskDestinationKind.detail:
        break;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TaskDetailPage(
          controller: controller,
          taskId: taskId,
          onReconnect: () => openReconnectConnection(context),
          incrementalPanel: refreshedTask.type == TaskType.aiAnalysis && _showsLiveRecognitionPanel(refreshedTask)
              ? Column(
                  children: [
                    SmartFollowTaskTile(
                      repository: BirdCompanionScope.of(context).smartFollowRepository,
                      recognitionJobId: taskId,
                      recognitionProcessed: refreshedTask.processed,
                      recognitionTotal: refreshedTask.total,
                      onOpenRun: (sessionId) => unawaited(
                        Navigator.of(context).pushNamed<void>(
                          BirdRoutes.smartFollowRun,
                          arguments: SmartFollowRunArgs(
                            sessionId,
                            recognitionJobId: taskId,
                            recognitionProcessed: refreshedTask.processed,
                            recognitionTotal: refreshedTask.total,
                          ),
                        ),
                      ),
                    ),
                    if (sourceProjectId != null)
                      SmartFollowEntrySection(
                        batchId: sourceProjectId,
                        recognitionJobId: taskId,
                        onModeChanged: (_) {},
                        onSnapshot: () => unawaited(
                          Navigator.of(context).pushNamed<void>(
                            BirdRoutes.copyConfirmation,
                            arguments: CopyConfirmationArgs(sourceProjectId, scope: 'recognized_assets', sourceDeviceId: sourceDeviceId),
                          ),
                        ),
                        onOpenRecognition: () => controller.refreshJobDetail(taskId),
                      ),
                  ],
                )
              : null,
          allowDemoCompletion: false,
          onControl: _control,
          onExportLog: _exportTaskLog,
          onShowResult: switch (refreshedTask.type) {
            TaskType.aiAnalysis when sourceProjectId != null => () => widget.onOpenGallery(GalleryArgs(sourceProjectId)),
            TaskType.copy => () => unawaited(
              _openReport(taskId, sourceProjectId),
            ),
            TaskType.sync => () => unawaited(
              _showSyncJobSummary(controller.taskById(taskId)),
            ),
            _ => null,
          },
        ),
      ),
    );
  }

  Future<void> _showSyncJobSummary(TaskSummary task) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    builder: (_) => TaskSyncJobSummarySheet(task: task),
  );

  Future<void> _openReport(
    String jobId,
    String? sourceProjectId, {
    bool automatic = false,
  }) async {
    final contextKey = BirdCompanionScope.of(context).smartFollowCreation.contextKey();
    if (automatic && (sourceProjectId == null || sourceProjectId.isEmpty)) return;
    if (automatic && (!_canAutoNavigate || !_stillCompleted(jobId) || sourceProjectId != _controller?.activeBatchId)) return;
    if (!_openingReportJobs.add(jobId)) return;
    if (automatic) {
      if (_autoOpeningReport) {
        _openingReportJobs.remove(jobId);
        return;
      }
      _autoOpeningReport = true;
    }
    try {
      final jobRepository = BirdCompanionScope.of(context).jobRepository;
      final report = await _controller!.report(jobId);
      var failurePage = const JobFailurePage.empty();
      Object? failureError;
      if (report.failedCount > 0) {
        try {
          failurePage = await jobRepository.failurePage(jobId);
        } catch (error) {
          failureError = error;
        }
      }
      if (!mounted || BirdCompanionScope.of(context).smartFollowCreation.contextKey() != contextKey || (automatic && (!_canAutoNavigate || !_stillCompleted(jobId) || sourceProjectId != _controller?.activeBatchId))) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ProductionTaskResultPage(
            report: report,
            initialFailurePage: failurePage,
            initialFailureError: failureError,
            loadFailurePage: (cursor) => jobRepository.failurePage(
              jobId,
              cursor: cursor,
            ),
            onOpenAlbum: sourceProjectId == null || sourceProjectId.isEmpty
                ? null
                : () => widget.onOpenGallery(
                    GalleryArgs(sourceProjectId),
                  ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (automatic) _autoOpeningReport = false;
      _openingReportJobs.remove(jobId);
    }
  }

  Future<void> _control(String taskId, TaskAction action) async {
    try {
      await _controller!.controlJob(taskId, action);
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  Future<String> _exportTaskLog(String taskId) async {
    final dependencies = BirdCompanionScope.of(context);
    final downloaded = await dependencies.logDownloadService.downloadWithRefresh(
      () => dependencies.jobRepository.exportLogs(
        scope: 'jobs',
        jobId: taskId,
      ),
    );
    if (await downloaded.file.length() <= 0) {
      throw StateError('The downloaded task log is empty.');
    }
    return downloaded.file.path;
  }

  /// 当前批次里还没定的照片数量（来自任务摘要，不额外请求接口）。
  int _pendingReviewFor(String batchId) {
    final controller = _controller;
    if (controller == null) return 0;
    var total = 0;
    for (final task in controller.tasks) {
      final taskBatch = task.sourceBatchId?.trim();
      if (taskBatch != null && taskBatch.isNotEmpty && taskBatch != batchId) continue;
      total += task.pendingReviewCount ?? 0;
    }
    return total;
  }

  /// 没有相册筛选快照时的复制范围选择：要么明确复制已识别，要么去相册选。
  Future<bool?> _confirmCopyScope(String batchId) => showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: AppColors.paper,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '这次复制哪些照片？',
              key: Key('copy-scope-ask'),
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.forestDeep),
            ),
            const SizedBox(height: 8),
            const Text(
              '相册里还没有筛选或选择记录。直接复制会按「已识别」把这一批都算进去。',
              style: TextStyle(fontSize: 15, color: AppColors.mutedInk, height: 1.5),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                key: const Key('copy-scope-recognized'),
                onPressed: () => Navigator.of(sheetContext).pop(true),
                child: const Text('复制已识别的照片'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: OutlinedButton(
                key: const Key('copy-scope-choose-album'),
                onPressed: () => Navigator.of(sheetContext).pop(false),
                child: const Text('去相册选范围'),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// 复制前的闸门：未确认的照片不默认流进复制。
  Future<bool?> _confirmPendingReview(String batchId, int pending) => showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppColors.paper,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.error_outline_rounded, color: AppColors.warning, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '其中 $pending 个文件还没定',
                    key: const Key('copy-pending-review-gate'),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.forestDeep),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              '定下来之前，这些照片的鸟种可能是错的，还会一起写进照片信息。',
              style: TextStyle(fontSize: 15, color: AppColors.mutedInk, height: 1.5),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                key: const Key('copy-pending-review-proceed'),
                onPressed: () => Navigator.of(sheetContext).pop(true),
                child: Text('全部 $pending 个文件一起复制'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: OutlinedButton(
                key: const Key('copy-pending-review-first'),
                onPressed: () => Navigator.of(sheetContext).pop(false),
                child: const Text('先去确认'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  void _showError(BuildContext context, Object error) {
    if (error is SmartFollowCreationPending || error is SmartFollowConfirmationRequired) {
      final text = error is SmartFollowConfirmationRequired ? error.message : error.toString();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
      return;
    }
    final message = UserMessageMapper.fromError(error);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${message.title}：${message.message}')),
    );
  }
}
