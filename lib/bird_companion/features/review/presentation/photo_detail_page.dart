import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'dart:async';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/features/history/detail_session.dart';
import 'package:aves/bird_companion/features/history/history_api.dart';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart' show AnalysisState, ClarityState, PhotoDetail, PhotoSummary, SpeciesCandidate;
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/models/tag_input.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/core/presentation/user_facing_text.dart';
import 'package:aves/bird_companion/core/sync/pending_operation.dart';
import 'package:aves/bird_companion/core/widgets/error_notice.dart';
import 'package:aves/bird_companion/core/widgets/bird_feedback.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/domain/review_save_receipt.dart';
import 'package:aves/bird_companion/features/review/domain/review_undo_entry.dart';
import 'package:aves/bird_companion/features/review/domain/review_checkpoint.dart';
import 'package:aves/bird_companion/features/review/presentation/photo_detail_cubit.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/photo_detail_layout.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/photo_metrics_panel.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/review/presentation/review_edit_page.dart';
import 'package:aves/bird_companion/features/review/presentation/version_history_page.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/exif_panel.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/photo_inspection_view.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/review_conflict_banner.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/review_v4b_sheets.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/review_v5_darkroom_widgets.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/subject_overlay_view.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/tag_editor_sheet.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_detail_section.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_help_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class PhotoDetailPage extends StatelessWidget {
  const PhotoDetailPage({
    super.key,
    required this.fileId,
    this.displayIndex,
    this.totalCount,
    this.sequence = const [],
    this.groupMembers = const [],
    this.hasMoreSequence = false,
    this.loadMoreSequence,
    this.reviewContext,
  });
  final String fileId;
  final int? displayIndex;
  final int? totalCount;
  final List<String> sequence;
  final List<PhotoSummary> groupMembers;
  final bool hasMoreSequence;
  final PhotoSequenceLoader? loadMoreSequence;
  final ReviewContext? reviewContext;

  @override
  Widget build(BuildContext context) {
    final dependencies = BirdCompanionScope.of(context);
    final preferences = dependencies.settingsStore.read();
    final media = resolveReviewMediaContext(dependencies);
    return BlocProvider(
      create: (_) => PhotoDetailCubit(
        dependencies.reviewRepository,
        dependencies.refreshCoordinator,
        dependencies.dataChangeBus,
        reviewContext?.batchId,
        () => resolveReviewMediaContext(dependencies).deviceNamespace,
      )..load(fileId),
      child: _View(
        fileId: fileId,
        displayIndex: displayIndex,
        totalCount: totalCount,
        sequence: sequence,
        groupMembers: groupMembers,
        hasMoreSequence: hasMoreSequence,
        loadMoreSequence: loadMoreSequence,
        reviewContext: reviewContext,
        initialShowSubjects: preferences.showSubjectBox,
        autoAdvance: preferences.autoAdvance,
        thumbnailSize: preferences.thumbnailSize,
        media: media,
      ),
    );
  }
}

class _View extends StatefulWidget {
  const _View({
    required this.fileId,
    this.displayIndex,
    this.totalCount,
    required this.sequence,
    required this.groupMembers,
    required this.hasMoreSequence,
    required this.initialShowSubjects,
    required this.autoAdvance,
    required this.thumbnailSize,
    required this.media,
    this.loadMoreSequence,
    this.reviewContext,
  });
  final String fileId;
  final int? displayIndex;
  final int? totalCount;
  final List<String> sequence;
  final List<PhotoSummary> groupMembers;
  final bool hasMoreSequence;
  final bool initialShowSubjects;
  final bool autoAdvance;
  final String thumbnailSize;
  final ReviewMediaContext media;
  final PhotoSequenceLoader? loadMoreSequence;
  final ReviewContext? reviewContext;

  @override
  State<_View> createState() => _ViewState();
}

class _ViewState extends State<_View> {
  KeepState _keep = KeepState.pending;
  String? _speciesId;
  final _species = TextEditingController();
  final _score = TextEditingController();
  final _zoomController = TransformationController();
  var _zoomed = false;
  late bool _autoAdvance;
  bool _openingUndo = false;
  Timer? _undoTimer;
  ReviewUndoEntry? _visibleUndo;

  // The timer only governs the banner. History and the confirmed undo
  // receipt stay available after the two-second shortcut closes.
  void _showRecentChange(ReviewUndoEntry? entry) {
    _undoTimer?.cancel();
    setState(() => _visibleUndo = entry);
    if (entry == null) return;
    _undoTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && identical(_visibleUndo, entry)) setState(() => _visibleUndo = null);
    });
  }

  bool get _previewScope => widget.reviewContext?.albumLabel == null && widget.reviewContext?.groupId == null && widget.reviewContext?.groupName != null;

  var _swipeCount = 0;
  Size _stageSize = const Size(390, 360);
  final Map<String, PhotoSummary> _memberLookup = {};
  final Map<String, KeepState> _keepOverrides = {};
  List<String> _userTags = const [];
  ReviewDetail? _appliedDetail;
  late bool _showSubjects;
  late int _currentIndex;
  late List<String> _loadedSequence;
  late bool _hasMoreSequence;
  var _loadingMoreSequence = false;
  var _sessionInvalidated = false;
  DetailSession? _viewer;
  MediaAssetKey? _detailKey;
  bool _hasPreview = false, _hasThumbnail = false;
  ImageProvider? _lastPreview;
  Widget? get _transitionImage => _lastPreview == null || _hasThumbnail || _hasPreview || _previewNote != null
      ? null
      : Stack(
          fit: StackFit.expand,
          children: [
            Image(image: _lastPreview!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
            const ColoredBox(
              color: Color(0x88000000),
              child: Center(
                child: Text('正在切换…', style: TextStyle(color: Colors.white, fontSize: 18)),
              ),
            ),
          ],
        );
  String? _previewNote;
  bool get _canZoom => _viewer == null || _hasPreview;
  void _trackFile() {
    final viewer = _viewer;
    if (viewer == null) return;
    _untrack();
    _hasPreview = _hasThumbnail = false;
    _previewNote = null;
    _detailKey = MediaAssetKey(deviceId: widget.media.deviceNamespace!, fileId: _currentFileId, kind: MediaAssetKind.preview);
    widget.media.coordinator!.manageDetail(_detailKey!, true);
    viewer.show(_currentFileId);
  }

  void _untrack() {
    if (_detailKey != null) widget.media.coordinator!.manageDetail(_detailKey!, false);
  }

  void _onFrame(String id, bool large, bool _) {
    if (!mounted || _currentFileId != id || _hasPreview || _viewer == null) return;
    if (!large) {
      if (!_hasThumbnail) setState(() => _hasThumbnail = true);
      return;
    }
    setState(() {
      _hasPreview = true;
      _previewNote = null;
    });
    _viewer!.presented(id);
  }

  void _previewFailed(String id, Object error) {
    if (!mounted || id != _currentFileId || _hasPreview || _viewer == null) return;
    if (error is MediaAssetFailure && (error.kind == MediaAssetFailureKind.notReady || error.errorCode == 'detail_required' || error.details['reason'] == 'cache_evicted' || error.details['reason'] == 'detail_required')) {
      _viewer!.missing(id);
      return;
    }
    final message = error is MediaAssetFailure && error.kind == MediaAssetFailureKind.transient ? '连接中断，请检查网络' : '大图暂不可用';
    if (_previewNote != message) setState(() => _previewNote = message);
  }

  var _subjectMutationBusy = false;
  final _subjectRequiredVersions = <String, int>{};
  StreamSubscription<void>? _subjectChanges;
  StreamSubscription<AppDataChange>? _appliedSubjectChanges;
  bool _subjectSubscriptionsReady = false;
  MultiBirdOfflineActions? get _offlineBirds {
    try {
      final repo = BirdCompanionScope.of(context).multiBirdRepository;
      return repo is MultiBirdOfflineActions ? repo as MultiBirdOfflineActions : null;
    } on NoSuchMethodError {
      return null;
    }
  }

  bool get _hasPendingBirdWrites {
    try {
      return _offlineBirds?.hasPendingProject(widget.reviewContext?.batchId) == true;
    } catch (_) {
      return _offlineBirds != null;
    }
  }

  bool _hasCurrentPhotoVersion(PhotoDetailState state) {
    var required = _subjectRequiredVersions[_currentFileId];
    final project = widget.reviewContext?.batchId;
    if (project != null) {
      try {
        final known = _offlineBirds?.lastAppliedDecision(project, _currentFileId)?.receipt?.snapshot.photoVersion;
        if (known != null && (required == null || known > required)) required = known;
      } catch (_) {
        /* Journal guard prevents unsafe photo writes. */
      }
    }
    if (required == null) return true;
    final version = state.detail?.decision?.version ?? state.detail?.photo.summary.version;
    return version != null && version >= required;
  }

  List<String> get _sequence => _loadedSequence;

  String get _currentFileId => _sequence.isEmpty ? widget.fileId : _sequence[_currentIndex.clamp(0, _sequence.length - 1)];

  int? get _currentDisplayIndex => _sequence.isEmpty ? widget.displayIndex : _currentIndex + 1;

  @override
  void initState() {
    super.initState();
    _autoAdvance = widget.autoAdvance;
    _loadedSequence = List<String>.from(
      widget.reviewContext?.photoIds.isNotEmpty == true ? widget.reviewContext!.photoIds : widget.sequence,
    );
    for (final member in widget.groupMembers) {
      _memberLookup[member.id] = member;
    }
    _hasMoreSequence = widget.hasMoreSequence;
    _showSubjects = widget.initialShowSubjects;
    final sequenceIndex = _sequence.indexOf(widget.fileId);
    if (sequenceIndex < 0 && _sequence.isNotEmpty) _loadedSequence.insert(0, widget.fileId);
    _currentIndex = sequenceIndex >= 0 ? sequenceIndex : 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subjectSubscriptionsReady) return;
    _subjectSubscriptionsReady = true;
    final owner = widget.media.deviceNamespace;
    if (owner != null && owner.isNotEmpty && widget.media.loader != null && widget.media.coordinator != null) {
      final deps = BirdCompanionScope.of(context);
      final session = deps.deviceSessionCubit;
      final route = ModalRoute.of(context);
      _viewer = DetailSession(
        HistoryApi(deps.apiClient, owner, () => session.state.isConnected && session.state.device?.id == owner),
        visible: () => mounted && !_sessionInvalidated && route?.isCurrent != false && WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused,
        reload: (id) {
          if (mounted && id == _currentFileId) widget.media.coordinator!.refreshDetail(_detailKey!);
        },
        notice: (message) {
          if (mounted && _previewNote != message) setState(() => _previewNote = message);
        },
      );
      _trackFile();
    }
    _subjectChanges = _offlineBirds?.decisionChanges.listen((_) {
      if (mounted) setState(() {});
    });
    _appliedSubjectChanges = BirdCompanionScope.of(context).dataChangeBus.changes.listen((event) {
      if (!mounted || _sessionInvalidated || event is! MultiBirdDecisionApplied || event.deviceId != widget.media.deviceNamespace || event.projectId != widget.reviewContext?.batchId) return;
      final old = _subjectRequiredVersions[event.fileId] ?? 0;
      if (event.photoVersion > old) _subjectRequiredVersions[event.fileId] = event.photoVersion;
      setState(() {});
      final cubit = context.read<PhotoDetailCubit>();
      if (event.fileId == _currentFileId) {
        cubit.invalidateUndoForExternalChange(photoVersion: event.photoVersion);
        if (!_subjectMutationBusy && !cubit.state.saving) unawaited(cubit.load(_currentFileId, preserveDetail: true));
      }
    });
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    _viewer?.close();
    _untrack();
    unawaited(_subjectChanges?.cancel());
    unawaited(_appliedSubjectChanges?.cancel());
    _zoomController.dispose();
    _species.dispose();
    _score.dispose();
    super.dispose();
  }

  void _applyExisting(ReviewDetail detail) {
    if (identical(_appliedDetail, detail)) return;
    final decision = detail.decision;
    _keep = decision?.keepState ?? KeepStateWireValue.fromWire(detail.photo.summary.keepState);
    _speciesId = decision?.userSpeciesId;
    _species.text = decision?.userSpecies ?? '';
    _score.text = decision?.userScore?.toString() ?? '';
    _userTags = detail.userTags;
    _memberLookup[detail.photo.summary.id] = detail.photo.summary;
    _keepOverrides[detail.photo.summary.id] = _keep;
    _appliedDetail = detail;
  }

  void _resetZoom() {
    _zoomed = false;
    _zoomController.value = Matrix4.identity();
  }

  void _toggleEyeZoom(ReviewDetail detail) {
    if (_zoomed) {
      setState(_resetZoom);
      return;
    }
    const scale = 2.35;
    final subject = detail.photo.subjects.firstOrNull;
    final fx = subject != null ? (subject.x + subject.width * 0.5).clamp(0.15, 0.85) : 0.5;
    final fy = subject != null ? (subject.y + subject.height * 0.35).clamp(0.15, 0.85) : 0.4;
    final tx = ((0.5 - fx * scale) * _stageSize.width).clamp(-_stageSize.width * (scale - 1), 0.0);
    final ty = ((0.5 - fy * scale) * _stageSize.height).clamp(-_stageSize.height * (scale - 1), 0.0);
    setState(() {
      _zoomed = true;
      _zoomController.value = Matrix4.diagonal3Values(scale, scale, 1)..setTranslationRaw(tx, ty, 0);
    });
  }

  Future<void> _handleHorizontalSwipe(BuildContext context, DragEndDetails details) async {
    if (_zoomed || _loadingMoreSequence) return;
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 260) return;
    if (velocity < 0) {
      if (_nextId != null || _hasMoreSequence) {
        setState(() => _swipeCount++);
        await _goNext(context);
      } else {
        BirdFeedback.success(context, '已经是最后一张');
      }
    } else {
      if (_previousId != null) {
        setState(() => _swipeCount++);
        await _goPrevious(context);
      } else {
        BirdFeedback.success(context, '已经是第一张');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.paper,
    appBar: AppBar(
      backgroundColor: AppColors.paper,
      foregroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      elevation: 0,
      leadingWidth: 102,
      leading: TextButton.icon(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.chevron_left_rounded, size: 26),
        label: const Text('返回'),
        style: TextButton.styleFrom(
          foregroundColor: Colors.black,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.only(left: 6),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
        ),
      ),
      centerTitle: true,
      title: BlocBuilder<PhotoDetailCubit, PhotoDetailState>(
        builder: (context, state) {
          final scope = widget.reviewContext;
          final headerTitle =
              scope?.albumLabel ??
              (scope?.groupId != null
                  ? '组内挑片'
                  : _previewScope
                  ? '快速预览'
                  : '照片详情');
          final length = _sequence.isNotEmpty ? _sequence.length : widget.totalCount;
          final counter = _currentDisplayIndex == null || length == null
              ? '单张查看'
              : _hasMoreSequence
              ? '第 $_currentDisplayIndex 张 · 已加载 $length 张'
              : '第 $_currentDisplayIndex / $length 张';
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                headerTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.black, height: 1.15),
              ),
              Text(
                counter,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w400, color: AppColors.inkMuted, height: 1.15),
              ),
            ],
          );
        },
      ),
      actions: [
        BlocBuilder<PhotoDetailCubit, PhotoDetailState>(
          builder: (context, state) {
            final locked = state.saving || state.loading || _sessionInvalidated || _subjectMutationBusy || _hasPendingBirdWrites || !_hasCurrentPhotoVersion(state);
            final supportsConfirmedUndo = BirdCompanionScope.of(context).reviewRepository is PhotoUndoWriter;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PopupMenuButton<String>(
                  tooltip: '更多操作',
                  icon: const Icon(Icons.more_horiz_rounded, color: AppColors.ink),
                  position: PopupMenuPosition.under,
                  offset: const Offset(-8, 8),
                  elevation: 8,
                  color: AppColors.paperStrong,
                  surfaceTintColor: Colors.transparent,
                  constraints: const BoxConstraints.tightFor(width: 240),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.outline),
                  ),
                  onSelected: (value) {
                    if (value == 'history' || value == 'undo' || !locked) _handleMenu(context, state, value);
                  },
                  itemBuilder: (_) => [
                    if (_previousId != null)
                      const PopupMenuItem(
                        value: 'previous',
                        height: 48,
                        child: _DetailMenuItem(icon: Icons.chevron_left_rounded, label: '上一张'),
                      ),
                    if (_nextId != null || _hasMoreSequence)
                      const PopupMenuItem(
                        value: 'next',
                        height: 48,
                        child: _DetailMenuItem(icon: Icons.chevron_right_rounded, label: '下一张'),
                      ),
                    PopupMenuItem(
                      value: 'auto',
                      height: 48,
                      child: _DetailMenuItem(icon: _autoAdvance ? Icons.toggle_on_rounded : Icons.toggle_off_rounded, label: _autoAdvance ? '自动翻页已开' : '自动翻页已关'),
                    ),
                    if (_sequence.length > 1)
                      const PopupMenuItem(
                        value: 'fastPick',
                        height: 48,
                        child: _DetailMenuItem(icon: Icons.grid_view_rounded, label: '切到快挑'),
                      ),
                    const PopupMenuItem(
                      value: 'featured',
                      height: 48,
                      child: _DetailMenuItem(icon: Icons.star_outline_rounded, label: '设为精选'),
                    ),
                    const PopupMenuItem(
                      value: 'pending',
                      height: 48,
                      child: _DetailMenuItem(icon: Icons.schedule_outlined, label: '待定'),
                    ),
                    const PopupMenuItem(
                      value: 'help',
                      height: 48,
                      child: _DetailMenuItem(icon: Icons.help_outline_rounded, label: '挑片说明'),
                    ),
                    const PopupMenuItem(
                      value: 'history',
                      height: 48,
                      child: _DetailMenuItem(icon: Icons.history_rounded, label: '本张修改记录'),
                    ),
                    if ((state.canUndo && state.undoEntry?.after.fileId == _currentFileId) || supportsConfirmedUndo)
                      PopupMenuItem(
                        value: 'undo',
                        enabled: state.detail != null && !_sessionInvalidated,
                        height: 48,
                        child: const _DetailMenuItem(icon: Icons.undo_rounded, label: '撤销本张最近修改'),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    ),
    bottomNavigationBar: BlocConsumer<PhotoDetailCubit, PhotoDetailState>(
      listenWhen: (previous, current) => !identical(previous.undoEntry, current.undoEntry),
      listener: (context, state) => _showRecentChange(state.undoEntry),
      builder: _actions,
    ),
    body: BlocConsumer<PhotoDetailCubit, PhotoDetailState>(
      listenWhen: (previous, current) => previous.message != current.message,
      listener: (context, state) {
        if (state.message != null) {
          if (state.detail == null || state.messageIsError) {
            BirdFeedback.error(context, state.message!);
          } else if (!state.canUndo || state.message != '修改已保存') {
            BirdFeedback.success(context, state.message!);
          }
        }
      },
      builder: (context, state) {
        final detail = state.detail;
        if (detail == null) {
          if (state.loading) {
            final previous = _transitionImage;
            if (previous != null) {
              return Align(
                alignment: Alignment.topCenter,
                child: AspectRatio(aspectRatio: 1.22, child: previous),
              );
            }
            final next = _memberLookup[_currentFileId];
            if (next != null && next.preview.thumbnailUri?.toString().isNotEmpty == true) {
              return Align(
                alignment: Alignment.topCenter,
                child: AspectRatio(
                  aspectRatio: 1.22,
                  child: ProgressivePhotoImage(
                    photo: next,
                    kind: MediaAssetKind.thumbnail,
                    loader: widget.media.loader,
                    coordinator: widget.media.coordinator,
                    deviceNamespace: widget.media.deviceNamespace,
                    placeholderBuilder: (_) => const Center(child: CircularProgressIndicator(color: AppColors.brand)),
                    failureBuilder: (_, _, _) => const Center(child: Icon(Icons.image_outlined)),
                  ),
                ),
              );
            }
            return const Center(child: CircularProgressIndicator(color: AppColors.brand));
          }
          final error = state.error;
          final message = error == null ? const UserMessage(title: '照片详情暂不可用', message: '请稍后重试。', actionLabel: '重试') : UserMessageMapper.fromError(error);
          return Center(
            child: ErrorNotice(
              title: message.title,
              message: message.message,
              actionLabel: message.actionLabel ?? '重试',
              onRetry: () => context.read<PhotoDetailCubit>().load(_currentFileId),
            ),
          );
        }
        _applyExisting(detail);
        final recognition = _LegacyRecognition(detail);
        final candidates = recognition.candidates;
        final alternate = candidates.length > 1 ? candidates[1] : null;
        final cueText = _photoStageCue(detail, _keep, isRecommended: detail.photo.summary.isRecommended);
        final actionsLocked = state.saving || state.loading || _sessionInvalidated || _subjectMutationBusy || _hasPendingBirdWrites || !_hasCurrentPhotoVersion(state);
        final notices = <Widget>[
          if (_previewNote != null || (_hasThumbnail && !_hasPreview))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Expanded(child: Text([if (_hasThumbnail && !_hasPreview) '仅缩略图', ?_previewNote].join(' · '))),
                  if (!_hasPreview && _previewNote != null && _previewNote != '正在准备大图…') TextButton(onPressed: _viewer?.retry, child: const Text('重试')),
                ],
              ),
            ),
          if (state.conflict)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: ReviewConflictBanner(
                saving: state.saving,
                onUseRemote: () => context.read<PhotoDetailCubit>().useRemote(_currentFileId),
                onKeepDraft: context.read<PhotoDetailCubit>().keepLocal,
              ),
            ),
          if (!_hasCurrentPhotoVersion(state))
            Card(
              margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    const Text('鸟种已保存，照片信息尚未更新。请刷新后再进行照片操作。'),
                    TextButton(onPressed: state.loading ? null : () => context.read<PhotoDetailCubit>().load(_currentFileId, preserveDetail: true), child: const Text('刷新照片信息')),
                  ],
                ),
              ),
            ),
          if (_hasPendingBirdWrites)
            const Card(
              margin: EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Padding(padding: EdgeInsets.all(14), child: Text('当前项目有待处理的逐鸟修改，完成同步或撤销后可继续照片操作。')),
            ),
        ];
        final legacyContent = PhotoDetailLayout(
          key: ValueKey(detail.photo.summary.id),
          photo: GestureDetector(
            onHorizontalDragEnd: (details) => unawaited(_handleHorizontalSwipe(context, details)),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stageHeight = constraints.constrainHeight((constraints.maxWidth / 1.22).clamp(240.0, 340.0).roundToDouble());
                _stageSize = Size(constraints.maxWidth, stageHeight);
                return Container(
                  color: AppColors.brandLight,
                  child: Stack(
                    children: [
                      SubjectOverlayView(
                        photo: detail.photo,
                        subjects: _canZoom && _showSubjects ? detail.photo.subjects : const [],
                        onPrevious: _previousId == null ? null : () => _goPrevious(context),
                        onNext: _nextId == null && !_hasMoreSequence ? null : () => _goNext(context),
                        onEnlarge: _sessionInvalidated || !_canZoom ? null : () => _openViewer(context, detail.photo),
                        navigationEnabled: !state.loading && !state.saving && !_loadingMoreSequence,
                        mediaAssetLoader: widget.media.loader,
                        mediaAssetCoordinator: widget.media.coordinator,
                        deviceNamespace: widget.media.deviceNamespace,
                        allowNetworkFallback: widget.media.allowNetworkFallback,
                        borderRadius: 0,
                        height: stageHeight,
                        enlargeAtTop: true,
                        transformationController: _zoomController,
                        zoomEnabled: _zoomed,
                      ),
                      if (_canZoom)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: PhotoDetailStageControls(
                            cueText: cueText,
                            zoomed: _zoomed,
                            onToggleZoom: () => _toggleEyeZoom(detail),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          children: [
            ...notices,
            PhotoDetailV5Filmstrip(
              thumbnailSize: widget.thumbnailSize,
              sequence: _sequence,
              currentIndex: _currentIndex,
              swipeCount: _swipeCount,
              memberLookup: _memberLookup,
              keepOverrides: _keepOverrides,
              media: widget.media,
              onSelectId: (id) => unawaited(_openInPlace(context, id)),
            ),
            PhotoDetailSpeciesRows(
              species: recognition.title,
              sourceLabel: _legacySaveNotice(state) ?? (recognition.manual ? '已手动修改' : '盒子建议'),
              hasManual: recognition.manual,
              alternate: alternate,
              subjectCount: detail.photo.subjects.length,
              onEditSpecies: actionsLocked ? null : () => _openEditor(context, detail),
              onQuickSwap: actionsLocked ? null : (alt) => _quickSwapSpecies(context, detail, alt),
              onPerBirdEntry: actionsLocked
                  ? null
                  : () {
                      if (!_showSubjects && detail.photo.subjects.isNotEmpty) {
                        setState(() => _showSubjects = true);
                      }
                      unawaited(_openEditor(context, detail));
                    },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _legacyMetrics(context, state, detail, recognition, actionsLocked),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  iconColor: AppColors.brand,
                  collapsedIconColor: AppColors.brand,
                  childrenPadding: const EdgeInsets.only(top: 8, bottom: 4),
                  title: const Text(
                    '拍摄信息与标签',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: Colors.black),
                  ),
                  children: [
                    Material(
                      color: AppColors.paperStrong,
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                onPressed: state.saving ? null : () => _editTags(context, detail),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.brand,
                                  side: const BorderSide(color: AppColors.outline),
                                  minimumSize: const Size(0, 48),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                child: const Text('添加或管理标签'),
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (detail.decision?.userSpecies?.trim().isNotEmpty == true || detail.decision?.userSpeciesId?.isNotEmpty == true)
                              TextButton.icon(
                                key: const ValueKey('restore-ai-species'),
                                onPressed: state.saving || state.conflict ? null : () => context.read<PhotoDetailCubit>().restoreAiSpecies(),
                                icon: const Icon(Icons.restore),
                                label: const Text('恢复 AI 鸟种'),
                              ),
                            const SizedBox(height: 10),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('标出照片中的鸟'),
                              value: _showSubjects,
                              onChanged: (value) => setState(() => _showSubjects = value),
                            ),
                            ListTile(contentPadding: EdgeInsets.zero, title: const Text('文件名'), trailing: Text(detail.photo.summary.filename)),
                            if (detail.photo.summary.capturedAt != null) ListTile(contentPadding: EdgeInsets.zero, title: const Text('拍摄时间'), trailing: Text(_formatCapturedAt(detail.photo.summary.capturedAt))),
                            ExifPanel(exif: detail.photo.exif),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () => _openHistory(context, detail),
                                icon: const Icon(Icons.history_rounded),
                                label: const Text('查看修改记录'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
        final project = widget.reviewContext?.batchId;
        final multiBird = _multiBirdRepository(context);
        final dependencies = BirdCompanionScope.of(context);
        return DetailPreviewScope(
          fileId: _viewer == null ? '' : _currentFileId,
          waiting: _transitionImage,
          remember: (id, image) {
            if (mounted && id == _currentFileId) _lastPreview = image;
          },
          onFrame: _onFrame,
          onError: _previewFailed,
          child: multiBird == null
              ? legacyContent
              : MultiBirdDetailSection(
                  key: ValueKey('multibird-${widget.media.deviceNamespace}-$project-${detail.photo.summary.id}'),
                  repository: multiBird,
                  projectId: project!,
                  photo: detail.photo,
                  photoVersion: detail.decision?.version ?? detail.photo.summary.version,
                  media: widget.media,
                  showBoxes: _canZoom && _showSubjects,
                  changes: dependencies.dataChangeBus.changes,
                  refreshes: dependencies.refreshCoordinator.changes.map((_) {}),
                  devices: dependencies.deviceSessionCubit.stream.map((s) => s.device?.id),
                  isCurrent: () => dependencies.deviceSessionCubit.state.device?.id == widget.media.deviceNamespace,
                  onSessionChanged: () {
                    if (mounted && !_sessionInvalidated) setState(() => _sessionInvalidated = true);
                  },
                  onReloadPhoto: () => context.read<PhotoDetailCubit>().load(_currentFileId, preserveDetail: true),
                  searchSpecies: _searchMultiBirdSpecies,
                  onDecisionSaved: (result) => _birdDecisionSaved(context.read<PhotoDetailCubit>(), result),
                  onMutationBusy: (busy) {
                    if (mounted) setState(() => _subjectMutationBusy = busy);
                  },
                  legacyContent: legacyContent,
                  notices: notices,
                  photoActions: const SizedBox.shrink(),
                  moreInformation: _moreInformation(context, detail, actionsLocked: actionsLocked),
                  onPrevious: _previousId == null ? null : () => _goPrevious(context),
                  onNext: _nextId == null && !_hasMoreSequence ? null : () => _goNext(context),
                  navigationEnabled: !state.loading && !state.saving && !_loadingMoreSequence && !_sessionInvalidated && !_subjectMutationBusy,
                ),
        );
      },
    ),
  );

  Widget _actions(BuildContext context, PhotoDetailState state) {
    final detail = state.detail;
    if (detail == null || detail.photo.summary.id != _currentFileId) return const SizedBox.shrink();
    final current = detail.decision?.keepState ?? KeepStateWireValue.fromWire(detail.photo.summary.keepState);
    final entry = state.undoEntry;
    final owner = entry?.after.fileId;
    final canUndo = entry != null && identical(_visibleUndo, entry) && owner != null && (owner == _currentFileId || _sequence.contains(owner));
    final original = _memberLookup[owner]?.filename ?? owner;
    final busy = state.loading || state.saving || state.conflict || _openingUndo || _loadingMoreSequence || !_ownsPhotoContext(context);
    final last = _sequence.length > 1 && _nextId == null && !_hasMoreSequence;
    final change = entry == null
        ? ''
        : entry.before.keepState == entry.after.keepState
        ? '已修改'
        : switch (entry.after.keepState) {
            KeepState.keep => '已保留',
            KeepState.discard => '不选',
            KeepState.pending => '待定',
            KeepState.featured => '已精选',
          };
    return Material(
      color: AppColors.paperStrong,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canUndo)
                Material(
                  color: AppColors.ink,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$original · $change',
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                          ),
                        ),
                        TextButton.icon(
                          key: const Key('photo-detail-quick-undo'),
                          onPressed: busy ? null : () => _undoLast(context, entry),
                          style: TextButton.styleFrom(foregroundColor: Colors.white),
                          icon: const Icon(Icons.undo_rounded, size: 20),
                          label: const Text('撤销'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (last && !canUndo)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: busy ? null : () => Navigator.of(context).maybePop(), child: Text(_previewScope ? '末张 · 返回任务' : '末张 · 返回列表')),
                ),
              PhotoDetailDecisionBar(
                saving: busy,
                keepState: current,
                onDiscard: () => _save(context, detail, KeepState.discard),
                onPending: () => _save(context, detail, KeepState.pending),
                onKeep: () => _save(context, detail, KeepState.keep),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _undoLast(BuildContext context, ReviewUndoEntry entry) async {
    final cubit = context.read<PhotoDetailCubit>();
    if (_openingUndo || cubit.state.undoEntry != entry || !_ownsPhotoContext(context)) return;
    final id = entry.after.fileId;
    setState(() => _openingUndo = true);
    try {
      if (id != _currentFileId) await _openInPlace(context, id);
      if (!context.mounted || !mounted || !_ownsPhotoContext(context)) return;
      final state = cubit.state;
      final detail = state.detail;
      if (detail == null ||
          _currentFileId != id ||
          detail.photo.summary.id != id ||
          state.undoEntry != entry ||
          state.conflict ||
          state.loading ||
          state.saving ||
          (entry.after.version != null && (detail.decision?.version ?? detail.photo.summary.version) != entry.after.version)) {
        BirdFeedback.error(context, '原照片已变化，请在本张修改记录中核对。');
        return;
      }
      // Reuse the original receipt/version checks and explicit confirmation.
      _handleMenu(context, state, 'undo');
    } finally {
      if (mounted) setState(() => _openingUndo = false);
    }
  }

  Widget _moreInformation(BuildContext context, ReviewDetail detail, {required bool actionsLocked}) => Card(
    margin: EdgeInsets.zero,
    child: ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
      minTileHeight: 60,
      title: const Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 24, color: AppColors.brand),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              '更多信息',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.black),
            ),
          ),
        ],
      ),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        ListTile(title: const Text('文件名'), subtitle: Text(detail.photo.summary.filename)),
        if (detail.photo.summary.capturedAt != null) ListTile(title: const Text('拍摄时间'), subtitle: Text(_formatCapturedAt(detail.photo.summary.capturedAt))),
        ExifPanel(exif: detail.photo.exif),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: actionsLocked ? null : () => _editTags(context, detail),
              icon: const Icon(Icons.sell_outlined),
              label: const Text('添加标签', style: TextStyle(color: Colors.black)),
            ),
            OutlinedButton.icon(
              onPressed: () => _openHistory(context, detail),
              icon: const Icon(Icons.history_rounded),
              label: const Text('修改记录', style: TextStyle(color: Colors.black)),
            ),
          ],
        ),
      ],
    ),
  );

  MultiBirdRepository? _multiBirdRepository(BuildContext context) {
    if (widget.reviewContext?.batchId.isNotEmpty != true) return null;
    try {
      return BirdCompanionScope.of(context).multiBirdRepository;
    } on NoSuchMethodError {
      return null;
    }
  }

  Future<void> _birdDecisionSaved(PhotoDetailCubit cubit, MultiBirdDecisionResult? result) async {
    cubit.invalidateUndoForExternalChange(photoVersion: result?.receipt.snapshot.photoVersion);
    if (result != null) {
      final snapshot = result.receipt.snapshot;
      final old = _subjectRequiredVersions[snapshot.fileId] ?? 0;
      if (snapshot.photoVersion > old) _subjectRequiredVersions[snapshot.fileId] = snapshot.photoVersion;
    }
    await cubit.load(_currentFileId, preserveDetail: true);
  }

  void _openHistory(BuildContext context, ReviewDetail detail, {bool startUndo = false}) {
    final fileId = detail.photo.summary.id;
    if (_sessionInvalidated || fileId != _currentFileId) return;
    final dependencies = BirdCompanionScope.of(context);
    final repository = dependencies.reviewRepository;
    final multiBird = _multiBirdRepository(context);
    final owner = widget.media.deviceNamespace;
    final project = widget.reviewContext?.batchId;
    final session = owner == null ? null : dependencies.deviceSessionCubit;
    if (session != null && session.state.device?.id != owner) return;
    final cubit = context.read<PhotoDetailCubit>();
    final photoUndo = repository is PhotoUndoWriter ? repository as PhotoUndoWriter : null;
    final birdUndo = multiBird is ConfirmedBirdUndoWriter ? multiBird as ConfirmedBirdUndoWriter : null;
    final offline = _offlineBirds;

    ReviewUndoEntry? photoEntry(PhotoHistoryRecord record) {
      final memory = cubit.state.undoEntry;
      if (memory != null && memory.after.fileId == fileId && memory.matchesVersion(record.version)) return memory;
      final persisted = photoUndo?.recentPhotoUndo(fileId, projectId: project);
      return persisted?.matchesVersion(record.version) == true ? persisted : null;
    }

    String? unavailable(PhotoHistoryRecord record) {
      if (!context.mounted || _sessionInvalidated || _currentFileId != fileId || session?.state.isConnected == false) return '连接原盒子后才能撤销';
      if (cubit.state.conflict || cubit.state.saving || cubit.state.loading || _subjectMutationBusy || !_hasCurrentPhotoVersion(cubit.state)) return '请等待照片更新或处理当前修改后重试';
      try {
        if (_hasPendingBirdWrites || photoUndo!.hasPendingPhotoWrites(fileId, projectId: project)) return '请先处理待同步的照片或鸟种修改';
        if (record.bird case final event?) {
          if (project == null || birdUndo == null || offline == null || !offline.canSynchronizeDecisions) return '当前盒子的逐鸟修改暂不可撤销';
          final last = offline.lastAppliedDecision(project, fileId);
          return last?.matchesUndo(event) == true ? null : '缺少这只鸟最近修改的撤销凭据';
        }
        return photoEntry(record) != null ? null : '缺少整张照片最近修改的撤销凭据';
      } catch (_) {
        return '暂时无法核对撤销凭据';
      }
    }

    String describe(PhotoHistoryRecord record) {
      if (record.bird case final bird?) return '鸟名将恢复为${bird.before.species ?? '原始 AI 结果'}';
      final entry = photoEntry(record)!;
      final patch = UserDecisionPatch.diff(entry.after, entry.before);
      final status = switch (entry.before.keepState) {
        KeepState.keep => '保留',
        KeepState.discard => '不保留',
        KeepState.featured => '精选',
        KeepState.pending => '未标记',
      };
      return [
        if (patch.keepState.state != PatchFieldState.unchanged) '保留状态将恢复为「$status」',
        if (patch.userTags.state != PatchFieldState.unchanged) entry.before.userTags.isEmpty ? '将移除这次添加的标签' : '标签将恢复为${entry.before.userTags.join('、')}',
        if (patch.userSpecies.state != PatchFieldState.unchanged || patch.userSpeciesId.state != PatchFieldState.unchanged) '鸟名将恢复为${entry.before.userSpecies ?? '原始 AI 结果'}',
        if (patch.userScore.state != PatchFieldState.unchanged) entry.before.userScore == null ? '将清除这次保存的人工评分' : '人工评分将恢复为${entry.before.userScore}',
      ].join('\n');
    }

    Future<String> apply(PhotoHistoryRecord record) async {
      final reason = unavailable(record);
      if (reason != null) throw ReviewUndoUnavailable(reason);
      if (record.bird case final event?) {
        setState(() => _subjectMutationBusy = true);
        try {
          final result = await birdUndo!.undoConfirmedBird(project!, fileId, event);
          if (mounted && !_sessionInvalidated && _currentFileId == fileId) await _birdDecisionSaved(cubit, result);
          return '已撤销第 ${event.ordinal} 只鸟的修改';
        } finally {
          if (mounted) setState(() => _subjectMutationBusy = false);
        }
      }
      return cubit.undoConfirmed(photoEntry(record)!);
    }

    unawaited(
      guardBirdNavigation(
        context,
        () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => VersionHistoryPage(
              filename: detail.photo.summary.filename,
              items: detail.history,
              loadPhotoHistory: repository is PhotoHistoryReader ? () => (repository as PhotoHistoryReader).photoHistory(fileId) : null,
              birdHistory: multiBird is MultiBirdActions && owner != null && project != null ? (actions: multiBird as MultiBirdActions, deviceId: owner, projectId: project, fileId: fileId) : null,
              ownerChanges: session?.stream.where((state) => state.device?.id != owner).map((_) {}),
              isCurrent: session == null ? null : () => session.state.device?.id == owner,
              undo: photoUndo == null ? null : (currentVersion: () => photoUndo.currentPhotoVersion(fileId), unavailable: unavailable, describe: describe, apply: apply),
              startUndo: startUndo,
            ),
          ),
        ),
      ),
    );
  }

  String? get _previousId {
    return _currentIndex > 0 && _sequence.isNotEmpty ? _sequence[_currentIndex - 1] : null;
  }

  String? get _nextId {
    return _sequence.isNotEmpty && _currentIndex + 1 < _sequence.length ? _sequence[_currentIndex + 1] : null;
  }

  void _handleMenu(BuildContext context, PhotoDetailState state, String value) {
    final detail = state.detail;
    if (detail == null) return;
    if (value == 'history' || value == 'undo') {
      if (value == 'undo' && BirdCompanionScope.of(context).reviewRepository is! PhotoUndoWriter) {
        unawaited(context.read<PhotoDetailCubit>().undo());
      } else {
        _openHistory(context, detail, startUndo: value == 'undo');
      }
      return;
    }
    if (state.loading || state.saving || _loadingMoreSequence) return;
    if (value == 'auto') {
      setState(() => _autoAdvance = !_autoAdvance);
      return;
    }
    if (value == 'help') {
      unawaited(showTaskV5HelpSheet(context, helpContext: TaskV5HelpContext.review));
      return;
    }
    if (value == 'fastPick') {
      unawaited(_openFastPick(context));
      return;
    }
    if (value == 'featured') {
      _save(context, detail, KeepState.featured);
      return;
    }
    if (value == 'pending') {
      _save(context, detail, KeepState.pending);
      return;
    }
    if (value == 'previous') {
      _goPrevious(context);
      return;
    }
    if (value == 'next') _goNext(context);
  }

  Future<void> _goPrevious(BuildContext context) async {
    final id = _previousId;
    if (id != null) await _openInPlace(context, id);
  }

  Future<void> _goNext(BuildContext context) async {
    final id = _nextId;
    if (id != null) {
      await _openInPlace(context, id);
      return;
    }
    await _loadNextPage(context);
  }

  Future<void> _openInPlace(BuildContext context, String id) async {
    if (!_ownsPhotoContext(context)) return;
    final index = _sequence.indexOf(id);
    if (index < 0 || index == _currentIndex) return;
    setState(() {
      _currentIndex = index;
      _trackFile();
      _appliedDetail = null;
      _showSubjects = widget.initialShowSubjects;
      _resetZoom();
    });
    _saveCheckpoint(context);
    await context.read<PhotoDetailCubit>().load(id);
  }

  void _saveCheckpoint(BuildContext context) {
    final base = widget.reviewContext;
    if (base == null || _previewScope || base.batchId.trim().isEmpty) return;
    final dependencies = BirdCompanionScope.of(context);
    final deviceId = dependencies.deviceSessionCubit.state.device?.id.trim();
    if (deviceId == null || deviceId.isEmpty) return;
    final currentContext = base.openPhotos(
      _sequence,
      initialIndex: _currentIndex,
    );
    final previous = dependencies.reviewCheckpointStore.read(
      deviceId: deviceId,
      batchId: base.batchId,
    );
    unawaited(
      dependencies.reviewCheckpointStore.save(
        ReviewCheckpoint.fromContext(
          deviceId: deviceId,
          context: currentContext,
          query: previous?.query ?? const PhotoQuery(),
        ),
      ),
    );
  }

  Future<void> _loadNextPage(BuildContext context) async {
    final loader = widget.loadMoreSequence;
    if (loader == null || !_hasMoreSequence || _loadingMoreSequence) return;
    setState(() => _loadingMoreSequence = true);
    try {
      final page = await loader();
      if (!mounted) return;
      final knownIds = _loadedSequence.toSet();
      final addedIds = page.ids.where(knownIds.add).toList();
      setState(() {
        _loadedSequence = [..._loadedSequence, ...addedIds];
        for (final photo in page.photos) {
          _memberLookup.putIfAbsent(photo.id, () => photo);
        }
        _hasMoreSequence = page.hasMore;
        _loadingMoreSequence = false;
      });
      if (addedIds.isNotEmpty && context.mounted) await _openInPlace(context, addedIds.first);
    } catch (_) {
      if (mounted) setState(() => _loadingMoreSequence = false);
      if (context.mounted) BirdFeedback.error(context, '无法加载下一页照片，请重试');
    }
  }

  Future<void> _quickSwapSpecies(
    BuildContext context,
    ReviewDetail detail,
    SpeciesCandidate candidate,
  ) async {
    setState(() {
      _speciesId = candidate.speciesId;
      _species.text = candidate.name;
    });
    await context.read<PhotoDetailCubit>().save(_decision(detail, keepState: _keep));
  }

  Future<void> _save(BuildContext context, ReviewDetail detail, KeepState value) async {
    if (!_ownsPhotoContext(context)) return;
    final cubit = context.read<PhotoDetailCubit>();
    await cubit.save(_decision(detail, keepState: value));
    if (!mounted || !context.mounted || _currentFileId != detail.photo.summary.id || cubit.state.messageIsError || !_autoAdvance || value == KeepState.featured || cubit.state.conflict) {
      return;
    }
    final nextId = _nextId;
    if (nextId != null) {
      await _openInPlace(context, nextId);
    } else if (_hasMoreSequence) {
      await _loadNextPage(context);
    }
  }

  UserDecision _decision(ReviewDetail detail, {KeepState? keepState}) => UserDecision(
    fileId: _currentFileId,
    keepState: keepState ?? _keep,
    userSpeciesId: _speciesId,
    userSpecies: _species.text.trim().isEmpty ? null : _species.text.trim(),
    userScore: double.tryParse(_score.text),
    userTags: _userTags,
    updatedAt: DateTime.now(),
    version: detail.decision?.version ?? detail.photo.summary.version,
  );

  Future<void> _editTags(BuildContext context, ReviewDetail detail) async {
    if (!_ownsPhotoContext(context)) return;
    final tags = await guardBirdNavigation(
      context,
      () => showModalBottomSheet<List<String>>(
        context: context,
        isScrollControlled: true,
        builder: (_) => TagEditorSheet(existingTags: detail.userTags),
      ),
    );
    if (tags == null || !context.mounted || !_ownsPhotoContext(context)) return;
    await context.read<PhotoDetailCubit>().addTags(detail.photo.summary.id, tags);
  }

  Future<void> _openFastPick(BuildContext context) async {
    final cubit = context.read<PhotoDetailCubit>();
    final dependencies = BirdCompanionScope.maybeOf(context);
    await guardBirdNavigation(
      context,
      () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'review/fast-pick'),
          builder: (_) => FastPickV4bPage(
            photoIds: _sequence,
            photos: widget.groupMembers,
            media: widget.media,
            initialKeepMap: {
              for (final member in widget.groupMembers)
                if (member.keepState == 'keep' || member.keepState == 'featured') member.id: KeepState.keep,
              _currentFileId: _keep,
            },
            onJumpToPhoto: (id) => unawaited(_openInPlace(context, id)),
            onApplyDecisions: (updates) async {
              final repo = dependencies?.reviewRepository;
              for (final entry in updates.entries) {
                if (entry.key == _currentFileId) {
                  final detail = cubit.state.detail;
                  if (detail != null) {
                    setState(() => _keep = entry.value);
                    await cubit.save(_decision(detail, keepState: entry.value));
                  }
                } else if (repo != null) {
                  try {
                    final detail = await repo.detail(entry.key);
                    await repo.save(
                      UserDecision(
                        fileId: entry.key,
                        keepState: entry.value,
                        userSpeciesId: detail.decision?.userSpeciesId,
                        userSpecies: detail.decision?.userSpecies,
                        userScore: detail.decision?.userScore,
                        userTags: detail.userTags,
                      ),
                    );
                  } catch (_) {}
                }
              }
            },
          ),
        ),
      ),
    );
  }

  String? _legacySaveNotice(PhotoDetailState state) {
    if (state.conflict) return '修改待核对';
    final owner = widget.media.deviceNamespace;
    if (owner == null) return null;
    try {
      final pending = BirdCompanionScope.of(context).pendingOperationStore
          .readAll()
          .where(
            (row) => row.deviceId == owner && row.type == PendingOperationType.updateReview && row.remainingFileIds.contains(_currentFileId) && (row.payload.containsKey('user_species') || row.payload.containsKey('user_species_id')),
          )
          .lastOrNull;
      return switch (pending?.delivery) {
        PendingOperationDelivery.unsent => '已存手机',
        PendingOperationDelivery.resultUnknown => '还没确认盒子是否存好',
        PendingOperationDelivery.conflict => '鸟名修改待核对',
        PendingOperationDelivery.confirmed || null => null,
      };
    } on NoSuchMethodError {
      return null;
    }
  }

  Widget _legacyMetrics(BuildContext context, PhotoDetailState state, ReviewDetail detail, _LegacyRecognition recognition, bool actionsLocked) {
    final owner = widget.media.deviceNamespace;
    final session = owner == null ? null : BirdCompanionScope.of(context).deviceSessionCubit;
    return StreamBuilder(
      key: const ValueKey('legacy-photo-metrics'),
      stream: session?.stream,
      builder: (context, _) {
        final current = owner == null || session?.state.device?.id == owner;
        final canEdit = current && !actionsLocked && !state.conflict && _ownsPhotoContext(context);
        return PhotoMetricsPanel(
          photo: detail.photo.summary,
          enabled: current,
          conclusion: recognition.conclusion,
          manual: recognition.manual,
          hint: recognition.hint,
          notice: _legacySaveNotice(state),
          candidates: recognition.candidates.map((row) => (name: row.name, confidence: row.confidence)).toList(),
          editLabel: recognition.hint == null ? '改鸟名' : '核对鸟种',
          onEdit: canEdit ? () => _openEditor(context, detail, fullEditor: true) : null,
          restoreAction: recognition.manual
              ? TextButton.icon(
                  key: const ValueKey('photo-metrics-restore-ai'),
                  onPressed: canEdit ? context.read<PhotoDetailCubit>().restoreAiSpecies : null,
                  icon: const Icon(Icons.restore),
                  label: const Text('恢复 AI 鸟种'),
                )
              : null,
        );
      },
    );
  }

  void _openViewer(BuildContext context, PhotoDetail photo) {
    final dependencies = BirdCompanionScope.of(this.context);
    final media = widget.media;
    unawaited(
      openPhotoViewer(context, (_) {
        if (media.deviceNamespace == null) return PhotoInspectionView(photo: photo, media: media, title: '大图预览', zoomable: true);
        return StreamBuilder(
          stream: dependencies.deviceSessionCubit.stream,
          builder: (_, _) => dependencies.deviceSessionCubit.state.device?.id == media.deviceNamespace ? PhotoInspectionView(photo: photo, media: media, title: '大图预览', zoomable: true) : const Center(child: Text('连接已变化，请返回相册重新打开照片。')),
        );
      }),
    );
  }

  Future<void> _openEditor(BuildContext context, ReviewDetail detail, {bool fullEditor = false}) async {
    if (!_ownsPhotoContext(context)) return;
    if (!fullEditor) {
      final currentName = _species.text.trim().isNotEmpty ? _species.text.trim() : (detail.photo.summary.recognition?.top1Class ?? '');
      final picked = await showSpeciesV4bPickerSheet(
        context,
        currentSpecies: currentName,
        currentSpeciesId: _speciesId,
        candidates: detail.photo.summary.recognition?.candidates ?? const [],
      );
      if (picked == null || !context.mounted || !_ownsPhotoContext(context)) return;
      if (!picked.openFullEditor) {
        setState(() {
          _speciesId = picked.speciesId;
          _species.text = picked.speciesName;
        });
        await context.read<PhotoDetailCubit>().save(_decision(detail));
        return;
      }
    }
    final result = await guardBirdNavigation(
      context,
      () => Navigator.of(context).push<ReviewEditResult>(
        MaterialPageRoute(
          builder: (_) => ReviewEditPage(
            keepState: _keep,
            species: _species.text,
            score: _score.text,
            tags: _userTags.join(', '),
            initialCandidates: _LegacyRecognition(detail).candidates,
            previewUri: detail.photo.summary.preview.previewUri,
            photo: detail.photo.summary,
            mediaAssetLoader: widget.media.loader,
            mediaAssetCoordinator: widget.media.coordinator,
            deviceNamespace: widget.media.deviceNamespace,
            allowNetworkFallback: widget.media.allowNetworkFallback,
          ),
        ),
      ),
    );
    if (result == null || !mounted || !_ownsPhotoContext(context)) return;
    setState(() {
      _keep = result.keepState;
      _speciesId = result.speciesId;
      _species.text = result.species;
      _score.text = result.score;
      _userTags = parseUserTags(result.tags);
    });
    await context.read<PhotoDetailCubit>().save(_decision(detail));
  }

  bool _ownsPhotoContext(BuildContext context) {
    if (_sessionInvalidated || _subjectMutationBusy || _hasPendingBirdWrites || !_hasCurrentPhotoVersion(context.read<PhotoDetailCubit>().state)) return false;
    final owner = widget.media.deviceNamespace;
    return owner == null || BirdCompanionScope.of(context).deviceSessionCubit.state.device?.id == owner;
  }

  Future<List<SpeciesCandidate>> _searchMultiBirdSpecies(String query) => BirdCompanionScope.of(context).photoRepository.searchSpecies(query);
}

class _DetailMenuItem extends StatelessWidget {
  const _DetailMenuItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20, color: AppColors.brand),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: Colors.black),
        ),
      ),
    ],
  );
}

String _photoStageCue(ReviewDetail detail, KeepState keep, {required bool isRecommended}) {
  final summary = detail.photo.summary;
  final reasons = summary.rating?.reasonTags ?? const <String>[];
  final clarityText = switch (summary.clarityState) {
    ClarityState.clear => reasons.isNotEmpty ? reasons.first : '眼部清晰',
    ClarityState.average => '清晰度一般',
    ClarityState.blurred => '画面略虚',
    ClarityState.unknown => reasons.isNotEmpty ? reasons.first : '可放大看眼',
  };
  final statusSuffix = switch (keep) {
    KeepState.keep || KeepState.featured => ' · 保留',
    KeepState.discard => ' · 弃用',
    KeepState.pending => isRecommended ? ' · 推荐' : '',
  };
  return '$clarityText$statusSuffix';
}

class _LegacyRecognition {
  factory _LegacyRecognition(ReviewDetail detail) {
    final summary = detail.photo.summary;
    final value = summary.recognition;
    final status = switch (summary.analysisState) {
      AnalysisState.queued || AnalysisState.processing => '还在识别',
      AnalysisState.failed => '这次没识别出来',
      AnalysisState.skipped => '这张照片未识别',
      _ => null,
    };
    final candidates = status == null && value?.isOriginalVerified != false ? value?.candidates ?? const <SpeciesCandidate>[] : const <SpeciesCandidate>[];
    final name = candidates.firstOrNull?.name;
    final manualName = detail.decision?.userSpecies?.trim() ?? summary.userSpecies?.trim();
    final manual = manualName?.isNotEmpty == true || detail.decision?.userSpeciesId?.isNotEmpty == true || summary.hasManualSpecies;
    final band =
        value?.verdict ??
        switch (UserFacingText.confidenceBand(candidates.firstOrNull?.confidence, lowConfidence: value?.isLowConfidence ?? false)) {
          '很可能' => 'high',
          '可能' => 'medium',
          _ => 'unknown',
        };
    final conclusion = manual
        ? (manualName?.isNotEmpty == true ? manualName! : '已设置人工鸟种')
        : status ??
              (name == null
                  ? '识别结果暂不可用'
                  : switch (band) {
                      'high' => '很可能是$name',
                      'medium' => '可能是$name',
                      _ => '暂时没认准',
                    });
    return _LegacyRecognition._(
      title: manual ? conclusion : status ?? (band == 'unknown' && name != null ? '暂时没认准' : name ?? conclusion),
      conclusion: conclusion,
      manual: manual,
      candidates: candidates,
      hint: !manual && band == 'unknown' && name != null ? '可能是$name' : null,
    );
  }
  const _LegacyRecognition._({required this.title, required this.conclusion, required this.manual, required this.candidates, this.hint});

  final String title, conclusion;
  final bool manual;
  final List<SpeciesCandidate> candidates;
  final String? hint;
}

String _formatCapturedAt(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}
