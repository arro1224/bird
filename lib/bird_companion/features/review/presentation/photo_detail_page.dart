import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'dart:async';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart' show ClarityState, PhotoSummary, SpeciesCandidate;
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/models/tag_input.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/core/widgets/error_notice.dart';
import 'package:aves/bird_companion/core/widgets/bird_feedback.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/domain/review_checkpoint.dart';
import 'package:aves/bird_companion/features/review/presentation/photo_detail_cubit.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/review/presentation/review_edit_page.dart';
import 'package:aves/bird_companion/features/review/presentation/version_history_page.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/exif_panel.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/rating_reason_panel.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/recognition_panel.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/review_conflict_banner.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/review_v4b_sheets.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/review_v5_darkroom_widgets.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/subject_overlay_view.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/tag_editor_sheet.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_detail_section.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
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
    _loadedSequence = List<String>.from(
      widget.reviewContext?.photoIds.isNotEmpty == true ? widget.reviewContext!.photoIds : widget.sequence,
    );
    for (final member in widget.groupMembers) {
      _memberLookup[member.id] = member;
    }
    _hasMoreSequence = widget.hasMoreSequence;
    _showSubjects = widget.initialShowSubjects;
    final contextIndex = widget.reviewContext?.safeCurrentIndex;
    final sequenceIndex = _sequence.indexOf(widget.fileId);
    _currentIndex = contextIndex ?? (sequenceIndex < 0 ? 0 : sequenceIndex);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subjectSubscriptionsReady) return;
    _subjectSubscriptionsReady = true;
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
        cubit.invalidateUndoForExternalChange();
        if (!_subjectMutationBusy && !cubit.state.saving) unawaited(cubit.load(_currentFileId, preserveDetail: true));
      }
    });
  }

  @override
  void dispose() {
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
    _keep = decision?.keepState ?? KeepState.pending;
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
        BirdFeedback.success(context, '已经是本组最后一张');
      }
    } else {
      if (_previousId != null) {
        setState(() => _swipeCount++);
        await _goPrevious(context);
      } else {
        BirdFeedback.success(context, '已经是本组第一张');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: TaskUi.darkBg,
    appBar: AppBar(
      backgroundColor: TaskUi.darkBg,
      foregroundColor: TaskUi.darkInk,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      elevation: 0,
      leadingWidth: 102,
      leading: TextButton.icon(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.chevron_left_rounded, size: 26),
        label: const Text('返回'),
        style: TextButton.styleFrom(
          foregroundColor: TaskUi.darkInk,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.only(left: 6),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
        ),
      ),
      centerTitle: true,
      title: BlocBuilder<PhotoDetailCubit, PhotoDetailState>(
        builder: (context, state) {
          final detail = state.detail;
          final speciesName = _species.text.trim().isNotEmpty
              ? _species.text.trim()
              : (detail?.photo.summary.recognition?.top1Class ??
                  detail?.photo.summary.recognition?.candidates.firstOrNull?.name);
          final groupName = widget.reviewContext?.groupName?.trim();
          final headerTitle = (speciesName != null && speciesName.isNotEmpty)
              ? (groupName != null && groupName.isNotEmpty && !speciesName.contains(groupName)
                    ? '$speciesName · $groupName'
                    : speciesName)
              : (groupName != null && groupName.isNotEmpty ? groupName : '单张挑片');
          final counter = _currentDisplayIndex == null
              ? _currentFileId
              : '$_currentDisplayIndex / ${widget.totalCount ?? _sequence.length}';
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                headerTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: TaskUi.darkInk, height: 1.15),
              ),
              Text(
                counter,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w400, color: TaskUi.darkInk2, height: 1.15),
              ),
            ],
          );
        },
      ),
      actions: [
        BlocBuilder<PhotoDetailCubit, PhotoDetailState>(
          builder: (context, state) {
            final locked = state.saving || state.loading || _sessionInvalidated || _subjectMutationBusy || _hasPendingBirdWrites || !_hasCurrentPhotoVersion(state);
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state.canUndo)
                  TextButton(
                    key: const Key('photo-detail-quick-undo'),
                    onPressed: locked ? null : () => context.read<PhotoDetailCubit>().undo(),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF8AD4A4),
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    child: const Text('撤回'),
                  ),
                PopupMenuButton<String>(
                  tooltip: '更多操作',
                  icon: const Icon(Icons.more_horiz_rounded, color: TaskUi.darkInk),
                  position: PopupMenuPosition.under,
                  offset: const Offset(-8, 8),
                  elevation: 8,
                  color: const Color(0xFF1A1E1C),
                  surfaceTintColor: Colors.transparent,
                  constraints: const BoxConstraints.tightFor(width: 240),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: Color(0x26FFFFFF)),
                  ),
                  onSelected: (value) {
                    if (!_sessionInvalidated && !_subjectMutationBusy && !_hasPendingBirdWrites && _hasCurrentPhotoVersion(state)) _handleMenu(context, state, value);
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
                      child: _DetailMenuItem(icon: Icons.help_outline_rounded, label: '设为未标记'),
                    ),
                    const PopupMenuItem(
                      value: 'help',
                      height: 48,
                      child: _DetailMenuItem(icon: Icons.help_outline_rounded, label: '挑片说明'),
                    ),
                    const PopupMenuItem(
                      value: 'history',
                      height: 48,
                      child: _DetailMenuItem(icon: Icons.history_rounded, label: '修改记录'),
                    ),
                    if (state.canUndo)
                      const PopupMenuItem(
                        value: 'undo',
                        height: 48,
                        child: _DetailMenuItem(icon: Icons.undo_rounded, label: '撤销最近修改'),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    ),
    body: BlocConsumer<PhotoDetailCubit, PhotoDetailState>(
      listenWhen: (previous, current) => previous.message != current.message,
      listener: (context, state) {
        if (state.message != null) {
          if (state.detail == null || state.messageIsError) {
            BirdFeedback.error(context, state.message!);
          } else {
            BirdFeedback.success(context, state.message!);
          }
        }
      },
      builder: (context, state) {
        final detail = state.detail;
        if (detail == null) {
          if (state.loading) {
            return const Center(child: CircularProgressIndicator(color: Color(0xFF7EE0A3)));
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
        final summary = detail.photo.summary;
        final candidates = summary.recognition?.isOriginalVerified == false
            ? const <SpeciesCandidate>[]
            : summary.recognition?.candidates ?? const <SpeciesCandidate>[];
        final candidate = candidates.firstOrNull;
        final alternate = candidates.length > 1 ? candidates[1] : null;
        final hasManual = _species.text.trim().isNotEmpty || summary.hasManualSpecies;
        final displaySpecies = _species.text.trim().isNotEmpty
            ? _species.text.trim()
            : (hasManual ? '已改鸟种' : (candidate?.name ?? '未认出'));
        final sourceLabel = hasManual ? '已手动修改' : '盒子建议';
        final cueText = _darkHudCue(detail, _keep, isRecommended: _currentIndex == 0 && _sequence.length > 1);
        final actionsLocked = state.saving || state.loading || _sessionInvalidated || _subjectMutationBusy || _hasPendingBirdWrites || !_hasCurrentPhotoVersion(state);
        final legacyContent = Material(
          color: TaskUi.darkBg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // V5 屏 4：全幅无圆角曜石暗室取景器 + 底部 HUD（清晰度提示 + 眼部放大）
              GestureDetector(
                onHorizontalDragEnd: (details) => unawaited(_handleHorizontalSwipe(context, details)),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final stageHeight = (constraints.maxWidth / 1.22).clamp(240.0, 340.0).roundToDouble();
                    _stageSize = Size(constraints.maxWidth, stageHeight);
                    return Container(
                      color: const Color(0xFF050706),
                      child: Stack(
                        children: [
                          SubjectOverlayView(
                            photo: detail.photo,
                            subjects: _showSubjects ? detail.photo.subjects : const [],
                            onPrevious: _previousId == null ? null : () => _goPrevious(context),
                            onNext: _nextId == null && !_hasMoreSequence ? null : () => _goNext(context),
                            navigationEnabled: !state.loading && !state.saving && !_loadingMoreSequence,
                            mediaAssetLoader: widget.media.loader,
                            mediaAssetCoordinator: widget.media.coordinator,
                            deviceNamespace: widget.media.deviceNamespace,
                            allowNetworkFallback: widget.media.allowNetworkFallback,
                            borderRadius: 0,
                            height: stageHeight,
                            darkroom: true,
                            transformationController: _zoomController,
                            zoomEnabled: _zoomed,
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: PhotoDetailV5DarkHud(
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
              PhotoDetailV5Filmstrip(
                sequence: _sequence,
                currentIndex: _currentIndex,
                swipeCount: _swipeCount,
                memberLookup: _memberLookup,
                keepOverrides: _keepOverrides,
                media: widget.media,
                onSelectId: (id) => unawaited(_openInPlace(context, id)),
              ),
              PhotoDetailV5DarkSpeciesRows(
                species: displaySpecies,
                sourceLabel: sourceLabel,
                hasManual: hasManual,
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
              PhotoDetailV5DarkDock(
                saving: actionsLocked,
                keepState: _keep,
                onDiscard: () => _save(context, detail, KeepState.discard),
                onPending: () => _save(context, detail, KeepState.pending),
                onKeep: () => _save(context, detail, KeepState.keep),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                child: Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    iconColor: TaskUi.darkInk2,
                    collapsedIconColor: TaskUi.darkInk2,
                    childrenPadding: const EdgeInsets.only(top: 8, bottom: 4),
                    title: const Text(
                      '照片详细信息与标签',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: TaskUi.darkInk2),
                    ),
                    children: [
                      Material(
                        color: TaskUi.canvas,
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
                                  foregroundColor: TaskUi.ink,
                                  side: const BorderSide(color: TaskUi.line),
                                  minimumSize: const Size(0, 48),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                child: const Text('添加或管理标签'),
                              ),
                            ),
                            const SizedBox(height: 12),
                            RecognitionPanel(
                              value: detail.photo.summary.recognition,
                              currentSpeciesId: _speciesId,
                              currentSpecies: _species.text,
                            ),
                            if (detail.decision?.userSpecies?.trim().isNotEmpty == true || detail.decision?.userSpeciesId?.isNotEmpty == true)
                              TextButton.icon(
                                key: const ValueKey('restore-ai-species'),
                                onPressed: state.saving || state.conflict ? null : () => context.read<PhotoDetailCubit>().restoreAiSpecies(),
                                icon: const Icon(Icons.restore),
                                label: const Text('恢复 AI 鸟种'),
                              ),
                            const SizedBox(height: 10),
                            RatingReasonPanel(
                              value: detail.photo.summary.rating,
                              currentScore: double.tryParse(_score.text),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('标出照片中的鸟'),
                              value: _showSubjects,
                              onChanged: (value) => setState(() => _showSubjects = value),
                            ),
                            ListTile(contentPadding: EdgeInsets.zero, title: const Text('文件名'), trailing: Text(detail.photo.summary.filename)),
                            if (detail.photo.summary.capturedAt != null)
                              ListTile(contentPadding: EdgeInsets.zero, title: const Text('拍摄时间'), trailing: Text(_formatCapturedAt(detail.photo.summary.capturedAt))),
                            ExifPanel(exif: detail.photo.exif),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () => guardBirdNavigation(context, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => VersionHistoryPage(items: detail.history)))),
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
          ),
        );
        final project = widget.reviewContext?.batchId;
        MultiBirdRepository? multiBird;
        if (project?.isNotEmpty == true) {
          try {
            multiBird = BirdCompanionScope.of(context).multiBirdRepository;
          } on NoSuchMethodError {
            /* Lightweight legacy previews. */
          }
        }
        final dependencies = BirdCompanionScope.of(context);
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
              if (multiBird == null)
                legacyContent
              else
                MultiBirdDetailSection(
                  key: ValueKey('multibird-${widget.media.deviceNamespace}-$project-${detail.photo.summary.id}'),
                  repository: multiBird,
                  projectId: project!,
                  photo: detail.photo,
                  photoVersion: detail.decision?.version ?? detail.photo.summary.version,
                  manualScore: detail.decision?.userScore,
                  media: widget.media,
                  showBoxes: _showSubjects,
                  changes: dependencies.dataChangeBus.changes,
                  refreshes: dependencies.refreshCoordinator.changes.map((_) {}),
                  devices: dependencies.deviceSessionCubit.stream.map((s) => s.device?.id),
                  isCurrent: () => dependencies.deviceSessionCubit.state.device?.id == widget.media.deviceNamespace,
                  onSessionChanged: () {
                    if (mounted && !_sessionInvalidated) setState(() => _sessionInvalidated = true);
                  },
                  onReloadPhoto: () => context.read<PhotoDetailCubit>().load(_currentFileId, preserveDetail: true),
                  searchSpecies: _searchMultiBirdSpecies,
                  onDecisionSaved: (result) async {
                    context.read<PhotoDetailCubit>().invalidateUndoForExternalChange();
                    if (result != null) {
                      final snapshot = result.receipt.snapshot;
                      final old = _subjectRequiredVersions[snapshot.fileId] ?? 0;
                      if (snapshot.photoVersion > old) _subjectRequiredVersions[snapshot.fileId] = snapshot.photoVersion;
                    }
                    await context.read<PhotoDetailCubit>().load(_currentFileId, preserveDetail: true);
                  },
                  onMutationBusy: (busy) {
                    if (mounted) setState(() => _subjectMutationBusy = busy);
                  },
                  legacyContent: legacyContent,
                  photoActions: PhotoDetailV5DarkDock(
                    saving: actionsLocked,
                    keepState: _keep,
                    onDiscard: () => _save(context, detail, KeepState.discard),
                    onPending: () => _save(context, detail, KeepState.pending),
                    onKeep: () => _save(context, detail, KeepState.keep),
                  ),
                  moreInformation: _moreInformation(context, detail),
                  onPrevious: _previousId == null ? null : () => _goPrevious(context),
                  onNext: _nextId == null && !_hasMoreSequence ? null : () => _goNext(context),
                  navigationEnabled: !state.loading && !state.saving && !_loadingMoreSequence && !_sessionInvalidated && !_subjectMutationBusy,
                ),
            ],
          ),
        );
      },
    ),
  );

  Widget _moreInformation(BuildContext context, ReviewDetail detail) => Card(
    child: ExpansionTile(
      leading: const Icon(Icons.info_outline_rounded, color: AppColors.brand),
      title: const Text(
        '更多信息',
        style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.brandDark),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        ListTile(title: const Text('文件名'), subtitle: Text(detail.photo.summary.filename)),
        if (detail.photo.summary.capturedAt != null) ListTile(title: const Text('拍摄时间'), subtitle: Text(_formatCapturedAt(detail.photo.summary.capturedAt))),
        ExifPanel(exif: detail.photo.exif),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => guardBirdNavigation(context, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => VersionHistoryPage(items: detail.history)))),
            icon: const Icon(Icons.history_rounded),
            label: const Text('查看照片修改记录'),
          ),
        ),
      ],
    ),
  );

  String? get _previousId {
    return _currentIndex > 0 && _sequence.isNotEmpty ? _sequence[_currentIndex - 1] : null;
  }

  String? get _nextId {
    return _sequence.isNotEmpty && _currentIndex + 1 < _sequence.length ? _sequence[_currentIndex + 1] : null;
  }

  void _handleMenu(BuildContext context, PhotoDetailState state, String value) {
    final detail = state.detail;
    if (detail == null || state.loading || state.saving || _loadingMoreSequence) return;
    if (value == 'undo') {
      context.read<PhotoDetailCubit>().undo();
      return;
    }
    if (value == 'help') {
      unawaited(showTaskV5HelpSheet(context, helpContext: TaskV5HelpContext.review));
      return;
    }
    if (value == 'history') {
      guardBirdNavigation(context, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => VersionHistoryPage(items: detail.history))));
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
      _appliedDetail = null;
      _showSubjects = widget.initialShowSubjects;
      _resetZoom();
    });
    _saveCheckpoint(context);
    await context.read<PhotoDetailCubit>().load(id);
  }

  void _saveCheckpoint(BuildContext context) {
    final base = widget.reviewContext;
    if (base == null || base.batchId.trim().isEmpty) return;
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
    setState(() {
      _keep = value;
      _keepOverrides[_currentFileId] = value;
    });
    final cubit = context.read<PhotoDetailCubit>();
    await cubit.save(_decision(detail, keepState: value));
    if (!mounted || cubit.state.messageIsError || !widget.autoAdvance || (value != KeepState.keep && value != KeepState.discard) || cubit.state.conflict) {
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

  Future<void> _openEditor(BuildContext context, ReviewDetail detail) async {
    if (!_ownsPhotoContext(context)) return;
    final currentName = _species.text.trim().isNotEmpty
        ? _species.text.trim()
        : (detail.photo.summary.recognition?.top1Class ?? '');
    final picked = await showSpeciesV4bPickerSheet(
      context,
      currentSpecies: currentName,
      currentSpeciesId: _speciesId,
      candidates: detail.photo.summary.recognition?.candidates ?? const [],
    );
    if (picked == null || !context.mounted) return;
    if (!picked.openFullEditor) {
      setState(() {
        _speciesId = picked.speciesId;
        _species.text = picked.speciesName;
      });
      await context.read<PhotoDetailCubit>().save(_decision(detail));
      return;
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
            initialCandidates: detail.photo.summary.recognition?.candidates ?? const [],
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
      Icon(icon, size: 20, color: const Color(0xFF8AD4A4)),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: TaskUi.darkInk),
        ),
      ),
    ],
  );
}

String _darkHudCue(ReviewDetail detail, KeepState keep, {required bool isRecommended}) {
  final summary = detail.photo.summary;
  final reasons = summary.rating?.reasonTags ?? const <String>[];
  final clarityText = switch (summary.clarityState) {
    ClarityState.clear => reasons.isNotEmpty ? reasons.first : '眼部清晰',
    ClarityState.average => '清晰度一般',
    ClarityState.blurred => '画面略虚',
    ClarityState.unknown => reasons.isNotEmpty ? reasons.first : '可放大看眼',
  };
  final statusSuffix = switch (keep) {
    KeepState.keep || KeepState.featured => ' · 已留用',
    KeepState.discard => ' · 已标不用',
    KeepState.pending => isRecommended ? ' · 推荐' : '',
  };
  return '$clarityText$statusSuffix';
}

String _formatCapturedAt(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}
