import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'dart:async';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart' show SpeciesCandidate;
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/models/tag_input.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/core/presentation/user_facing_text.dart';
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
import 'package:aves/bird_companion/features/review/presentation/widgets/subject_overlay_view.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/tag_editor_sheet.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_detail_section.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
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
    this.hasMoreSequence = false,
    this.loadMoreSequence,
    this.reviewContext,
  });
  final String fileId;
  final int? displayIndex;
  final int? totalCount;
  final List<String> sequence;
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
    _appliedDetail = detail;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: TaskUi.paper,
    appBar: AppBar(
      backgroundColor: TaskUi.stageDark,
      foregroundColor: TaskUi.stageText,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      elevation: 0,
      leadingWidth: 92,
      leading: TextButton.icon(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.chevron_left_rounded, size: 22),
        label: const Text('返回'),
        style: TextButton.styleFrom(
          foregroundColor: TaskUi.stageText,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.only(left: 6),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      centerTitle: true,
      title: Text(
        _currentDisplayIndex == null ? _currentFileId : '$_currentDisplayIndex / ${widget.totalCount ?? _sequence.length}',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: TaskUi.stageText),
      ),
      actions: [
        if (_sequence.length > 1)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: TaskV4bStagePillButton(
                key: const Key('photo-detail-switch-fast-pick'),
                label: '切到快挑',
                onPressed: () => _openFastPick(context),
              ),
            ),
          ),
        BlocBuilder<PhotoDetailCubit, PhotoDetailState>(
          builder: (context, state) => PopupMenuButton<String>(
            tooltip: '更多操作',
            icon: const Icon(Icons.more_horiz_rounded, color: TaskUi.stageText),
            position: PopupMenuPosition.under,
            offset: const Offset(-8, 8),
            elevation: 8,
            color: AppColors.paperStrong,
            surfaceTintColor: Colors.transparent,
            constraints: const BoxConstraints.tightFor(width: 260),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: AppColors.outline),
            ),
            onSelected: (value) {
              if (!_sessionInvalidated && !_subjectMutationBusy && !_hasPendingBirdWrites && _hasCurrentPhotoVersion(state)) _handleMenu(context, state, value);
            },
            itemBuilder: (_) => [
              if (_previousId != null)
                const PopupMenuItem(
                  value: 'previous',
                  height: 52,
                  child: _DetailMenuItem(icon: Icons.chevron_left_rounded, label: '上一张'),
                ),
              if (_nextId != null || _hasMoreSequence)
                const PopupMenuItem(
                  value: 'next',
                  height: 52,
                  child: _DetailMenuItem(icon: Icons.chevron_right_rounded, label: '下一张'),
                ),
              const PopupMenuItem(
                value: 'featured',
                height: 52,
                child: _DetailMenuItem(icon: Icons.star_outline_rounded, label: '设为精选'),
              ),
              const PopupMenuItem(
                value: 'pending',
                height: 52,
                child: _DetailMenuItem(icon: Icons.help_outline_rounded, label: '设为未标记'),
              ),
              const PopupMenuItem(
                value: 'history',
                height: 52,
                child: _DetailMenuItem(icon: Icons.history_rounded, label: '修改记录'),
              ),
              if (state.canUndo)
                const PopupMenuItem(
                  value: 'undo',
                  height: 52,
                  child: _DetailMenuItem(icon: Icons.undo_rounded, label: '撤销最近修改'),
                ),
            ],
          ),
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
          if (state.loading) return const Center(child: CircularProgressIndicator());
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
        final captured = detail.photo.summary.capturedAt;
        final stamp = captured != null ? _formatShortStamp(captured) : detail.photo.summary.filename;
        final actionsLocked = state.saving || state.loading || _sessionInvalidated || _subjectMutationBusy || _hasPendingBirdWrites || !_hasCurrentPhotoVersion(state);
        final legacyContent = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // V4B 11 屏：全幅无边距深墨暗室取景器 + 四角取景角标 + 左下时间 + 右下撤回
            Container(
              color: TaskUi.stageDark,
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
                  ),
                  const Positioned.fill(child: IgnorePointer(child: _ViewfinderCorners())),
                  Positioned(
                    left: 14,
                    bottom: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .62),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        stamp,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: TaskUi.stageText),
                      ),
                    ),
                  ),
                  if (state.canUndo)
                    Positioned(
                      right: 14,
                      bottom: 12,
                      child: FilledButton.icon(
                        key: const Key('photo-detail-quick-undo'),
                        onPressed: actionsLocked ? null : () => context.read<PhotoDetailCubit>().undo(),
                        icon: const Icon(Icons.undo_rounded, size: 18),
                        label: const Text('撤回'),
                        style: FilledButton.styleFrom(
                          backgroundColor: TaskUi.stageDark.withValues(alpha: .86),
                          foregroundColor: TaskUi.stageText,
                          side: const BorderSide(color: Color(0x55F6F2E9), width: 1.2),
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // V4B 11 屏：纯宣纸无框判定台
            Padding(
              padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 18, TaskUi.gutter, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _RecognitionSummary(
                    detail: detail,
                    species: _species.text,
                    onEdit: actionsLocked ? null : () => _openEditor(context, detail),
                    onQuickSwap: actionsLocked ? null : (candidate) => _quickSwapSpecies(context, detail, candidate),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 14, bottom: 10),
                    child: Divider(height: 1, thickness: 1, color: TaskUi.hair),
                  ),
                  const Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text('这张照片', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: TaskUi.ink)),
                      Text('不要不存盘，原片不动', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: TaskUi.muted)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _QuickActions(
                    saving: actionsLocked,
                    keepState: _keep,
                    onDiscard: () => _save(context, detail, KeepState.discard),
                    onPending: () => _save(context, detail, KeepState.pending),
                    onKeep: () => _save(context, detail, KeepState.keep),
                  ),
                  const SizedBox(height: 18),
                  Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(top: 8, bottom: 12),
                      title: const Text(
                        '照片详细信息与标签',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: TaskUi.muted),
                      ),
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: TaskV4bSecondaryButton(
                            label: '添加或管理标签',
                            onPressed: state.saving ? null : () => _editTags(context, detail),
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
                ],
              ),
            ),
          ],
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
                  photoActions: _QuickActions(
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
    if (value == 'history') {
      guardBirdNavigation(context, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => VersionHistoryPage(items: detail.history))));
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
    setState(() => _keep = value);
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
          builder: (_) => FastPickV4bPage(
            photoIds: _sequence,
            initialKeepMap: {_currentFileId: _keep},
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
      Icon(icon, size: 22, color: AppColors.brand),
      const SizedBox(width: 14),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.brandDark),
        ),
      ),
    ],
  );
}

class _RecognitionSummary extends StatelessWidget {
  const _RecognitionSummary({
    required this.detail,
    required this.species,
    required this.onEdit,
    this.onQuickSwap,
  });
  final ReviewDetail detail;
  final String species;
  final VoidCallback? onEdit;
  final ValueChanged<SpeciesCandidate>? onQuickSwap;

  @override
  Widget build(BuildContext context) {
    final summary = detail.photo.summary;
    final candidates = summary.recognition?.isOriginalVerified == false ? const <SpeciesCandidate>[] : summary.recognition?.candidates ?? const <SpeciesCandidate>[];
    final candidate = candidates.firstOrNull;
    final alternate = candidates.length > 1 ? candidates[1] : null;
    final hasManual = species.isNotEmpty || summary.hasManualSpecies;
    final confidence = candidate?.confidence;
    final displaySpecies = species.isEmpty
        ? (hasManual ? '已改鸟种' : (candidate?.name ?? '未认出'))
        : species;
    final bandLabel = hasManual
        ? '已手动修改'
        : UserFacingText.confidenceBand(confidence, lowConfidence: summary.recognition?.isLowConfidence ?? false);
    final bandColor = hasManual
        ? TaskUi.forest
        : ((confidence ?? 0) >= .55 ? TaskUi.forest : TaskUi.amber);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    displaySpecies,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: TaskUi.ink,
                      height: 1.1,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      bandLabel,
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: bandColor),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              key: const Key('photo-detail-change-species'),
              onPressed: onEdit,
              style: OutlinedButton.styleFrom(
                foregroundColor: TaskUi.forest,
                backgroundColor: TaskUi.surface,
                side: const BorderSide(color: TaskUi.forest, width: 1.4),
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
              ),
              child: const Text('改鸟种'),
            ),
          ],
        ),
        if (!hasManual && alternate != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: Text(
                  '也可能是另一种',
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: TaskUi.muted),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.tonal(
                key: const Key('photo-detail-quick-swap-species'),
                onPressed: onQuickSwap == null ? null : () => onQuickSwap!(alternate),
                style: FilledButton.styleFrom(
                  backgroundColor: TaskUi.forestSoft,
                  foregroundColor: TaskUi.forest,
                  side: const BorderSide(color: TaskUi.forestBorder, width: 1.2),
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                ),
                child: Text('换${alternate.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// V4B 11 屏：不要这张 / 先放着 / 留这张 三个 58px 并排大判定键。
class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.saving,
    required this.keepState,
    required this.onDiscard,
    required this.onPending,
    required this.onKeep,
  });

  final bool saving;
  final KeepState keepState;
  final VoidCallback onDiscard;
  final VoidCallback onPending;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final compactLargeText = MediaQuery.textScalerOf(context).scale(1) >= 1.3 && MediaQuery.sizeOf(context).width < 420;
    final discardBtn = OutlinedButton(
      key: const Key('photo-detail-action-discard'),
      onPressed: saving ? null : onDiscard,
      style: OutlinedButton.styleFrom(
        backgroundColor: keepState == KeepState.discard ? TaskUi.dangerSoft : TaskUi.surface,
        foregroundColor: TaskUi.danger,
        side: BorderSide(
          color: keepState == KeepState.discard ? TaskUi.danger : TaskUi.dangerBorder,
          width: keepState == KeepState.discard ? 2 : 1.3,
        ),
        minimumSize: const Size(0, TaskUi.primaryButtonHeight),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      child: const Text('不要这张', maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    final pendingBtn = OutlinedButton(
      key: const Key('photo-detail-action-pending'),
      onPressed: saving ? null : onPending,
      style: OutlinedButton.styleFrom(
        backgroundColor: TaskUi.surface,
        foregroundColor: TaskUi.ink,
        side: BorderSide(
          color: keepState == KeepState.pending ? TaskUi.ink : TaskUi.line,
          width: keepState == KeepState.pending ? 1.8 : 1.3,
        ),
        minimumSize: const Size(0, TaskUi.primaryButtonHeight),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      child: const Text('先放着', maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    final keepBtn = FilledButton(
      key: const Key('photo-detail-action-keep'),
      onPressed: saving ? null : onKeep,
      style: FilledButton.styleFrom(
        backgroundColor: TaskUi.forest,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, TaskUi.primaryButtonHeight),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      child: const Text('留这张', maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    if (compactLargeText) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          keepBtn,
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: discardBtn),
              const SizedBox(width: 10),
              Expanded(child: pendingBtn),
            ],
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: discardBtn),
        const SizedBox(width: 10),
        Expanded(child: pendingBtn),
        const SizedBox(width: 10),
        Expanded(child: keepBtn),
      ],
    );
  }
}

/// V4B 11 屏：暗室取景器四角极细白色 L 形取景角标。
class _ViewfinderCorners extends StatelessWidget {
  const _ViewfinderCorners();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(14),
    child: CustomPaint(painter: _ViewfinderCornersPainter()),
  );
}

class _ViewfinderCornersPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .42)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    const len = 18.0;
    canvas.drawPath(Path()..moveTo(0, len)..lineTo(0, 0)..lineTo(len, 0), paint);
    canvas.drawPath(Path()..moveTo(size.width - len, 0)..lineTo(size.width, 0)..lineTo(size.width, len), paint);
    canvas.drawPath(Path()..moveTo(0, size.height - len)..lineTo(0, size.height)..lineTo(len, size.height), paint);
    canvas.drawPath(Path()..moveTo(size.width - len, size.height)..lineTo(size.width, size.height)..lineTo(size.width, size.height - len), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

String _formatShortStamp(DateTime value) {
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.month}月${local.day}日 ${two(local.hour)}:${two(local.minute)}';
}

String _formatCapturedAt(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}
