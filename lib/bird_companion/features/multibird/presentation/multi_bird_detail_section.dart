import 'dart:async';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import '../domain/multi_bird_actions.dart';
import '../domain/multi_bird_models.dart';
import '../domain/multi_bird_repository.dart';
import 'multi_bird_detail_cubit.dart';
import 'multi_bird_geometry.dart';
import 'multi_bird_photo_canvas.dart';
import 'multi_bird_edit_page.dart';
import 'multi_bird_history_page.dart';

class MultiBirdDetailSection extends StatefulWidget {
  const MultiBirdDetailSection({
    super.key,
    required this.repository,
    required this.projectId,
    required this.photo,
    required this.legacyContent,
    required this.photoActions,
    required this.moreInformation,
    this.photoVersion,
    this.manualScore,
    this.media = const ReviewMediaContext(),
    this.showBoxes = true,
    this.filmstrip,
    this.cueText,
    this.alternateRow,
    this.pinPhotoHeader = false,
    this.pinBottomActions = false,
    this.topBanners = const [],
    this.changes,
    this.refreshes,
    this.devices,
    this.isCurrent,
    this.onSessionChanged,
    this.onReloadPhoto,
    this.onPrevious,
    this.onNext,
    this.navigationEnabled = true,
    this.imageBuilder,
    this.searchSpecies,
    this.onDecisionSaved,
    this.onMutationBusy,
  });
  final MultiBirdRepository repository;
  final String projectId;
  final PhotoDetail photo;
  final int? photoVersion;
  final double? manualScore;
  final Widget legacyContent, photoActions, moreInformation;
  final Widget? filmstrip, alternateRow;
  final String? cueText;
  final bool pinPhotoHeader;
  final bool pinBottomActions;
  final List<Widget> topBanners;
  final ReviewMediaContext media;
  final bool showBoxes, navigationEnabled;
  final Stream<AppDataChange>? changes;
  final Stream<void>? refreshes;
  final Stream<String?>? devices;
  final bool Function()? isCurrent;
  final VoidCallback? onSessionChanged, onReloadPhoto, onPrevious, onNext;
  final MultiBirdImageBuilder? imageBuilder;
  final Future<List<SpeciesCandidate>> Function(String)? searchSpecies;
  final Future<void> Function(MultiBirdDecisionResult?)? onDecisionSaved;
  final ValueChanged<bool>? onMutationBusy;
  @override
  State<MultiBirdDetailSection> createState() => _MultiBirdDetailSectionState();
}

class _MultiBirdDetailSectionState extends State<MultiBirdDetailSection> {
  late MultiBirdDetailCubit _cubit;
  final _detailsKey = GlobalKey();
  final _infoScrollController = ScrollController();
  bool _openingEditor = false;
  bool _eyeZoomed = false;
  StreamSubscription<void>? _decisionChanges;
  MultiBirdActions? get _actions => widget.repository is MultiBirdActions ? widget.repository as MultiBirdActions : null;
  MultiBirdOfflineActions? get _offline => widget.repository is MultiBirdOfflineActions ? widget.repository as MultiBirdOfflineActions : null;
  MultiBirdPendingWrite? get _pending {
    try {
      return _actions?.pendingDecision(widget.projectId, widget.photo.summary.id);
    } catch (_) {
      return null;
    }
  }

  Future<void> _edit(MultiBirdSnapshot snapshot, String subjectId) async {
    if (_openingEditor || !widget.navigationEnabled || widget.isCurrent?.call() == false) return;
    final actions = _actions;
    if (actions == null) return;
    _openingEditor = true;
    widget.onMutationBusy?.call(true);
    try {
      final outcome = await guardBirdNavigation(
        context,
        () => Navigator.of(context).push<MultiBirdEditOutcome>(
          MaterialPageRoute(
            builder: (_) => MultiBirdEditPage(
              repository: widget.repository,
              actions: actions,
              snapshot: snapshot,
              subjectId: subjectId,
              photo: widget.photo,
              media: widget.media,
              imageBuilder: widget.imageBuilder,
              searchSpecies: widget.searchSpecies,
              isCurrent: widget.isCurrent,
              devices: widget.devices,
            ),
          ),
        ),
      );
      if (!mounted || widget.isCurrent?.call() == false) return;
      if (outcome != null) {
        if (widget.onDecisionSaved != null && !outcome.queued) {
          await widget.onDecisionSaved!(outcome.result);
        } else if (outcome.result != null) {
          _cubit.updatePhotoVersion(outcome.result!.receipt.snapshot.photoVersion);
        }
        if (mounted) await _cubit.load(forceRefresh: true);
      }
    } finally {
      _openingEditor = false;
      if (mounted) {
        widget.onMutationBusy?.call(false);
        setState(() {});
      }
    }
  }

  Widget _pendingNotice(MultiBirdPendingWrite pending) => _Notice(
    icon: Icons.sync_problem,
    title: pending.delivery == MultiBirdDelivery.unsent ? '仅保存在本机 · 待同步' : '有待处理的逐鸟修改',
    text: pending.delivery == MultiBirdDelivery.unsent
        ? '待同步鸟种：${pending.intent.species ?? '恢复 AI'}。连接原盒子后自动同步，盒子结果尚未改变。'
        : pending.rejected
        ? '草稿已保留，需要打开照片重新确认目标和版本。'
        : '原请求已保留，确认回执前不会把它当作已保存结果。',
    action: '处理上次逐鸟修改',
    onAction: () => _edit(pending.intent.baseline, pending.intent.subjectId),
  );
  Future<void> _undo(MultiBirdPendingWrite last) async {
    if (_openingEditor || widget.isCurrent?.call() == false || _offline?.canSynchronizeDecisions != true) return;
    final before = last.intent.baseline.subject(last.intent.subjectId)!;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('撤销 ${before.ordinal} 号鸟的上次修改？'),
        content: Text('将恢复为${before.humanDecision.species ?? '原始 AI 结果'}，不改照片标签、保留状态或评分。盒子上若有后续修改会停止撤销。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('撤销修改')),
        ],
      ),
    );
    if (!mounted || yes != true || widget.isCurrent?.call() == false) return;
    _openingEditor = true;
    widget.onMutationBusy?.call(true);
    try {
      final result = await _offline!.undoLastDecision(widget.projectId, widget.photo.summary.id);
      if (!mounted || widget.isCurrent?.call() == false) return;
      if (widget.onDecisionSaved != null) {
        await widget.onDecisionSaved!(result);
      } else {
        _cubit.updatePhotoVersion(result.receipt.snapshot.photoVersion);
      }
      if (mounted) await _cubit.load(forceRefresh: true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error is MultiBirdWriteUnavailable ? error.message : '撤销结果尚未确认，请查看待同步修改。')));
    } finally {
      _openingEditor = false;
      if (mounted) {
        widget.onMutationBusy?.call(false);
        setState(() {});
      }
    }
  }

  Widget _historyLink(String device) => TextButton.icon(
    key: const ValueKey('multibird-subject-history'),
    style: TextButton.styleFrom(
      foregroundColor: const Color(0xFF7EE0A3),
      minimumSize: const Size(0, TaskUi.minTouch),
      textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500),
    ),
    onPressed: !widget.navigationEnabled
        ? null
        : () => guardBirdNavigation(
            context,
            () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => MultiBirdHistoryPageView(actions: _actions!, deviceId: device, projectId: widget.projectId, fileId: widget.photo.summary.id, isCurrent: widget.isCurrent, devices: widget.devices),
              ),
            ),
          ),
    icon: const Icon(Icons.history, size: 19),
    label: const Text('查看逐鸟修改记录'),
  );
  @override
  void initState() {
    super.initState();
    _create();
  }

  void _create() {
    unawaited(_decisionChanges?.cancel());
    _decisionChanges = _offline?.decisionChanges.listen((_) {
      if (mounted) setState(() {});
    });
    _cubit = MultiBirdDetailCubit(
      widget.repository,
      projectId: widget.projectId,
      fileId: widget.photo.summary.id,
      photoVersion: widget.photoVersion,
      ownerDeviceId: widget.media.deviceNamespace,
      showBoxes: widget.showBoxes,
      changes: widget.changes,
      refreshes: widget.refreshes,
      devices: widget.devices,
      isCurrent: widget.isCurrent,
    );
    unawaited(_cubit.load());
  }

  @override
  void didUpdateWidget(MultiBirdDetailSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository || oldWidget.projectId != widget.projectId || oldWidget.photo.summary.id != widget.photo.summary.id || oldWidget.media.deviceNamespace != widget.media.deviceNamespace) {
      _eyeZoomed = false;
      if (_infoScrollController.hasClients) _infoScrollController.jumpTo(0);
      unawaited(_cubit.close());
      _create();
    } else {
      _cubit.updatePhotoVersion(widget.photoVersion);
    }
  }

  @override
  void dispose() {
    unawaited(_decisionChanges?.cancel());
    unawaited(_cubit.close());
    _infoScrollController.dispose();
    super.dispose();
  }

  void _candidates() {
    _cubit.setDetails(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _detailsKey.currentContext;
      if (mounted && target != null) unawaited(Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 220), alignment: .05));
    });
  }

  void _enlarge() {
    final controller = _cubit;
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'review/enlarge'),
          builder: (_) => _MultiBirdDarkEnlargePage(
            controller: controller,
            photo: widget.photo,
            media: widget.media,
            imageBuilder: widget.imageBuilder,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<MultiBirdDetailCubit, MultiBirdDetailState>(
    bloc: _cubit,
    listenWhen: (old, next) => old.phase != next.phase,
    listener: (_, state) {
      if (state.phase == MultiBirdDetailPhase.sessionChanged) widget.onSessionChanged?.call();
    },
    builder: (context, state) => LayoutBuilder(
      builder: (context, constraints) {
        final minPinnedHeight = widget.pinBottomActions ? 440.0 : 380.0;
        final usePinnedLayout = widget.pinPhotoHeader && constraints.hasBoundedHeight && constraints.maxHeight >= minPinnedHeight;
        final photoMaxHeight = usePinnedLayout
            ? (constraints.maxHeight * (widget.pinBottomActions ? 0.38 : 0.44)).clamp(180.0, widget.pinBottomActions ? 290.0 : 340.0)
            : null;
        final pending = _pending;
        MultiBirdPendingWrite? last;
        try {
          last = _offline?.lastAppliedDecision(widget.projectId, widget.photo.summary.id);
        } catch (_) {
          /* An unreadable journal never enables undo. */
        }
        if (state.phase == MultiBirdDetailPhase.unsupported) {
          final historyDevice = widget.media.deviceNamespace;
          final history = _actions != null && state.result?.capabilities?.history == true && historyDevice != null;
          if (pending == null && !history) return widget.legacyContent;
          if (usePinnedLayout) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (pending != null) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: _pendingNotice(pending)),
                if (history) Align(alignment: Alignment.centerLeft, child: _historyLink(historyDevice)),
                Expanded(child: widget.legacyContent),
              ],
            );
          }
          return Column(children: [if (pending != null) _pendingNotice(pending), if (history) _historyLink(historyDevice), widget.legacyContent]);
        }
        final snapshot = state.snapshot;
        final active = state.selected;
        final blocked = state.phase == MultiBirdDetailPhase.sessionChanged;
        final canEditActive = _actions != null &&
            !blocked &&
            pending == null &&
            (state.result?.source == MultiBirdReadSource.remote || _offline != null && state.result?.source == MultiBirdReadSource.cache) &&
            state.result?.capabilities?.subjectDecision == true &&
            active?.classification.canEditSpecies == true;
        final isMultiTarget = snapshot != null && (snapshot.subjects.length > 1 || snapshot.primarySubjectId == null);
        final staleOrTruncatedBanner = snapshot != null && (state.result!.isStale || snapshot.truncated)
            ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (state.result!.isStale)
                      _Notice(
                        icon: Icons.history,
                        title: '上次识别结果 · 离线缓存',
                        text: state.result!.refreshError == null ? '当前展示已保存的结果，联网后可重新加载。' : '暂时无法更新，当前展示上次保存的结果。',
                        action: '重新加载',
                        onAction: () => unawaited(_cubit.load(forceRefresh: true)),
                      ),
                    if (snapshot.truncated)
                      _Notice(
                        icon: Icons.info_outline,
                        title: '检测结果已截断',
                        text: snapshot.totalDetectedCount == null ? '当前只展示部分目标。' : '共检测到 ${snapshot.totalDetectedCount} 个目标，当前展示 ${snapshot.candidateCount} 个。',
                      ),
                  ],
                ),
              )
            : null;
        final photoStage = MultiBirdPhotoCanvas(
          key: const Key('photo-detail-pinned-stage'),
          photo: widget.photo,
          snapshot: snapshot,
          selectedId: state.selectedId,
          onSelect: _cubit.select,
          showBoxes: state.showBoxes,
          media: widget.media,
          imageBuilder: widget.imageBuilder,
          onPrevious: widget.onPrevious,
          onNext: widget.onNext,
          navigationEnabled: widget.navigationEnabled && !blocked,
          onEnlarge: blocked ? null : _enlarge,
          cueText: widget.cueText,
          eyeZoomed: _eyeZoomed,
          onToggleEyeZoom: () => setState(() => _eyeZoomed = !_eyeZoomed),
          maxHeight: photoMaxHeight,
        );
        final infoChildren = <Widget>[
          ...widget.topBanners,
          if (usePinnedLayout && staleOrTruncatedBanner != null) staleOrTruncatedBanner,
          // 紧贴大图下方的轻量暗室工具细带：目标摘要 + 看大图(看这只/看原图) + 隐藏鸟框
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: TaskUi.darkSep, width: 1)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 2,
              children: [
                snapshot == null
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Text('正在识别照片中的鸟…', style: TextStyle(fontSize: 14.5, color: TaskUi.darkInk2)),
                      )
                    : Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            snapshot.detectionStatus != MultiBirdDetectionStatus.completed || snapshot.candidateCount == 0
                                ? '照片识别结果'
                                : snapshot.truncated
                                ? '当前显示 ${snapshot.candidateCount} 只鸟'
                                : '照片中检测到 ${snapshot.candidateCount} 只鸟',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: TaskUi.darkInk),
                          ),
                          Text(
                            snapshot.primarySubject == null ? '暂无主要对象' : '主要对象：${snapshot.primarySubject!.ordinal} 号',
                            style: const TextStyle(fontSize: 14.5, color: TaskUi.darkInk2),
                          ),
                        ],
                      ),
                Wrap(
                  spacing: 2,
                  runSpacing: 0,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!blocked)
                      TextButton.icon(
                        key: const ValueKey('multibird-enlarge'),
                        onPressed: _enlarge,
                        style: TextButton.styleFrom(
                          foregroundColor: TaskUi.darkInk2,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
                        ),
                        icon: const Icon(Icons.fullscreen_rounded, size: 18),
                        label: const Text('看大图'),
                      ),
                    if (snapshot != null && snapshot.subjects.isNotEmpty)
                      TextButton.icon(
                        key: const ValueKey('multibird-box-toggle'),
                        onPressed: () => _cubit.setBoxes(!state.showBoxes),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF7EE0A3),
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
                        ),
                        icon: Icon(state.showBoxes ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 17),
                        label: Text(state.showBoxes ? '隐藏鸟框' : '显示鸟框'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          // 场景微调 ①：连拍 / 任务入口自动带 6 帧胶片条，相册入口自动隐藏
          if (widget.filmstrip != null) widget.filmstrip!,
          // 场景微调 ②：多鸟照片才显示目标切换胶囊，单鸟不占额外高度
          if (snapshot != null && snapshot.subjects.isNotEmpty && isMultiTarget)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
              child: _Selector(state: state, onSelect: _cubit.select),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (state.phase == MultiBirdDetailPhase.loading)
                  const _Notice(icon: Icons.hourglass_top, title: '正在读取识别结果', text: '照片级操作仍作用于整张照片。'),
                if (state.phase == MultiBirdDetailPhase.failed || state.phase == MultiBirdDetailPhase.unavailable || blocked)
                  _Notice(
                    icon: blocked ? Icons.link_off : Icons.info_outline,
                    title: blocked ? '连接已变化' : '识别结果暂不可用',
                    text: blocked ? '请返回相册重新打开照片。' : _errorText(state.error),
                    action: blocked
                        ? null
                        : state.error is MultiBirdPhotoVersionChanged
                        ? '刷新照片'
                        : '重试',
                    onAction: blocked
                        ? null
                        : state.error is MultiBirdPhotoVersionChanged
                        ? widget.onReloadPhoto
                        : () => unawaited(_cubit.load(forceRefresh: true)),
                  ),
                if (snapshot != null && snapshot.detectionStatus != MultiBirdDetectionStatus.completed)
                  _Notice(
                    icon: Icons.hourglass_empty,
                    title: snapshot.detectionStatus == MultiBirdDetectionStatus.failed ? '这次检测未完成' : '正在检测照片',
                    text: '当前还没有可查看的鸟结果。',
                    action: '重新加载',
                    onAction: () => unawaited(_cubit.load(forceRefresh: true)),
                  ),
                if (snapshot != null && snapshot.isNoBird)
                  _Notice(
                    icon: Icons.flutter_dash_outlined,
                    title: state.result!.isStale ? '上次结果未检测到鸟' : '这张照片未检测到鸟',
                    text: '你仍然可以查看大图、保留照片或添加标签。',
                    action: '查看大图',
                    onAction: _enlarge,
                  ),
                if (active != null)
                  _CurrentSubject(
                    subject: active,
                    primaryId: snapshot!.primarySubjectId,
                    onCandidates: _candidates,
                    onEnlarge: _enlarge,
                    onEditSpecies: canEditActive ? (_openingEditor || !widget.navigationEnabled ? null : () => _edit(snapshot, active.id)) : null,
                    showEditButton: canEditActive,
                  ),
                if (!isMultiTarget && widget.alternateRow != null) widget.alternateRow!,
                if (pending != null && !blocked) Padding(padding: const EdgeInsets.only(top: 10), child: _pendingNotice(pending)),
                if (last != null && last.undoOf == null && pending == null && !blocked)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('multibird-undo-last'),
                      style: TextButton.styleFrom(foregroundColor: const Color(0xFFF6C873)),
                      onPressed: !_openingEditor && widget.navigationEnabled && _offline?.canSynchronizeDecisions == true ? () => _undo(last!) : null,
                      icon: const Icon(Icons.undo, size: 19),
                      label: const Text('撤销上次逐鸟修改'),
                    ),
                  ),
                if (snapshot != null && snapshot.subjects.isNotEmpty && active == null)
                  const _Notice(icon: Icons.touch_app_outlined, title: '选择一只鸟查看结果', text: '点选照片中的框或下方编号。'),
                if (!usePinnedLayout || !widget.pinBottomActions) ...[
                  const SizedBox(height: 8),
                  IgnorePointer(
                    ignoring: blocked,
                    child: Opacity(opacity: blocked ? .45 : 1, child: widget.photoActions),
                  ),
                  if (isMultiTarget)
                    const Padding(
                      padding: EdgeInsets.only(top: 4, bottom: 8),
                      child: Text(
                        '保留和标签作用于整张照片',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13.5, color: TaskUi.darkInk2),
                      ),
                    )
                  else
                    const SizedBox(height: 6),
                ] else
                  const SizedBox(height: 8),
                if (snapshot != null) ...[
                  const Divider(height: 1, thickness: 1, color: TaskUi.darkSep),
                  InkWell(
                    key: const ValueKey('multibird-details-toggle'),
                    onTap: () => _cubit.setDetails(!state.detailsExpanded),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Row(
                        children: [
                          const Icon(Icons.bar_chart_rounded, color: Color(0xFF7EE0A3), size: 22),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              '详细指标',
                              style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w500, color: TaskUi.darkInk),
                            ),
                          ),
                          Icon(
                            state.detailsExpanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                            color: TaskUi.darkInk2,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (state.detailsExpanded) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (active != null) ...[
                            _CandidateList(key: _detailsKey, subject: active),
                            const SizedBox(height: 12),
                            _SubjectStatus(subject: active, primary: snapshot.primarySubject),
                            const SizedBox(height: 12),
                          ],
                          _PhotoScore(
                            snapshot: snapshot,
                            manualScore: widget.manualScore,
                            clarityState: widget.photo.summary.clarityState,
                          ),
                          const SizedBox(height: 8),
                          Theme(
                            data: Theme.of(context).copyWith(
                              colorScheme: Theme.of(context).colorScheme.copyWith(primary: const Color(0xFF7EE0A3)),
                            ),
                            child: SwitchListTile.adaptive(
                              key: const ValueKey('multibird-box-switch'),
                              contentPadding: EdgeInsets.zero,
                              title: const Text('标出照片中的鸟', style: TextStyle(color: TaskUi.darkInk, fontSize: 16)),
                              value: state.showBoxes,
                              onChanged: _cubit.setBoxes,
                            ),
                          ),
                          if (_actions != null && !blocked && state.result?.capabilities?.history == true) _historyLink(snapshot.deviceId),
                        ],
                      ),
                    ),
                  ],
                ],
                const Divider(height: 1, thickness: 1, color: TaskUi.darkSep),
                widget.moreInformation,
              ],
            ),
          ),
        ];

        if (usePinnedLayout) {
          return Material(
            color: TaskUi.darkBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                photoStage,
                const Divider(height: 1, thickness: 1, color: TaskUi.darkSep),
                Expanded(
                  child: SingleChildScrollView(
                    key: const Key('photo-detail-info-scroll'),
                    controller: _infoScrollController,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: infoChildren,
                    ),
                  ),
                ),
                if (widget.pinBottomActions)
                  IgnorePointer(
                    ignoring: blocked,
                    child: Opacity(opacity: blocked ? .45 : 1, child: widget.photoActions),
                  ),
              ],
            ),
          );
        }

        final unpinnedContent = Material(
          color: TaskUi.darkBg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?staleOrTruncatedBanner,
              photoStage,
              ...infoChildren,
            ],
          ),
        );
        if (widget.pinPhotoHeader) {
          return SingleChildScrollView(
            key: const Key('photo-detail-info-scroll'),
            controller: _infoScrollController,
            child: unpinnedContent,
          );
        }
        return unpinnedContent;
      },
    ),
  );
}

String _errorText(Object? error) => switch (error) {
  MultiBirdPhotoVersionChanged() => '照片已更新，请刷新后查看最新识别结果。',
  MultiBirdSessionChanged() || MultiBirdSessionUnavailable() => '当前连接不可用，请连接设备后重试。',
  ApiException(statusCode: 401 || 403) => '当前连接需要重新验证，请连接设备后重试。',
  _ => '暂时无法读取识别结果，请稍后重试。',
};

String subjectStatus(MultiBirdSubject s) => switch (s.classification.status) {
  MultiBirdClassificationStatus.skipped => s.classification.skipReason == MultiBirdSkipReason.tooSmall ? '目标过小' : '画面模糊',
  MultiBirdClassificationStatus.failed => '识别未完成',
  MultiBirdClassificationStatus.pending || MultiBirdClassificationStatus.processing => '正在识别',
  MultiBirdClassificationStatus.classified => switch (s.classification.verdict) {
    MultiBirdVerdict.high => '识别度高',
    MultiBirdVerdict.medium => '建议确认',
    _ => '识别不确定',
  },
};
String _species(MultiBirdSubject s) => s.humanDecision.hasOverride
    ? s.humanDecision.species!
    : s.classification.status != MultiBirdClassificationStatus.classified
    ? subjectStatus(s)
    : s.classification.verdict == MultiBirdVerdict.unknown
    ? '待确认鸟种'
    : s.displaySpecies ?? '待确认鸟种';
String _percent(double? value) => value == null ? '—' : '${(value * 100).toStringAsFixed(1)}%';
String _selectorTitle(MultiBirdSubject s) => s.humanDecision.hasOverride
    ? s.humanDecision.species!
    : switch (s.classification.status) {
        MultiBirdClassificationStatus.skipped => s.classification.skipReason == MultiBirdSkipReason.tooSmall ? '过小' : '模糊',
        MultiBirdClassificationStatus.pending || MultiBirdClassificationStatus.processing => '识别中',
        MultiBirdClassificationStatus.failed => '未完成',
        MultiBirdClassificationStatus.classified => s.classification.verdict == MultiBirdVerdict.unknown ? '待确认' : _species(s),
      };

class _Selector extends StatefulWidget {
  const _Selector({required this.state, required this.onSelect});
  final MultiBirdDetailState state;
  final ValueChanged<String> onSelect;
  @override
  State<_Selector> createState() => _SelectorState();
}

class _SelectorState extends State<_Selector> {
  static const pageSize = 24;
  int _page = 0;
  MultiBirdDetailState get state => widget.state;
  ValueChanged<String> get onSelect => widget.onSelect;
  void _selectedPage() {
    final index = state.snapshot!.subjects.indexWhere((s) => s.id == state.selectedId);
    _page = index < 0 ? 0 : index ~/ pageSize;
  }

  @override
  void initState() {
    super.initState();
    _selectedPage();
  }

  @override
  void didUpdateWidget(_Selector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.selectedId != state.selectedId || oldWidget.state.snapshot?.revision != state.snapshot?.revision) _selectedPage();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final columns = (c.maxWidth / (MediaQuery.textScalerOf(context).scale(14) * 6.2)).floor().clamp(1, 4);
      final width = (c.maxWidth - (columns - 1) * 8) / columns;
      final subjects = state.snapshot!.subjects;
      final start = (_page * pageSize).clamp(0, subjects.length - 1);
      final visible = subjects.skip(start).take(pageSize).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in visible)
                SizedBox(
                  width: width,
                  child: Semantics(
                    selected: s.id == state.selectedId,
                    button: true,
                    label: '查看 ${s.ordinal} 号鸟，${_species(s)}，${subjectStatus(s)}',
                    child: InkWell(
                      key: ValueKey('multibird-selector-${s.id}'),
                      onTap: () => onSelect(s.id),
                      borderRadius: BorderRadius.circular(13),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 60),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: s.id == state.selectedId ? const Color(0xFF163826) : const Color(0xFF171B19),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: s.id == state.selectedId ? const Color(0xFF7EE0A3) : const Color(0x26FFFFFF),
                            width: s.id == state.selectedId ? 1.8 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s.ordinal}  ${_selectorTitle(s)}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: s.id == state.selectedId ? Colors.white : TaskUi.darkInk,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              s.id == state.snapshot!.primarySubjectId
                                  ? '主鸟'
                                  : s.classification.status == MultiBirdClassificationStatus.skipped
                                  ? '未分类'
                                  : s.classification.verdict == MultiBirdVerdict.unknown
                                  ? '低置信度'
                                  : subjectStatus(s),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: s.id == state.selectedId ? const Color(0xFF9BE7B8) : TaskUi.darkInk2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (subjects.length > pageSize)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  key: const ValueKey('multibird-targets-previous'),
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFF7EE0A3)),
                  onPressed: _page > 0 ? () => setState(() => _page--) : null,
                  child: const Text('上一组'),
                ),
                Text('${start + 1}–${start + visible.length} / ${subjects.length}', style: const TextStyle(fontSize: 13, color: TaskUi.darkInk2)),
                TextButton(
                  key: const ValueKey('multibird-targets-next'),
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFF7EE0A3)),
                  onPressed: start + visible.length < subjects.length ? () => setState(() => _page++) : null,
                  child: const Text('下一组'),
                ),
              ],
            ),
        ],
      );
    },
  );
}

class _CurrentSubject extends StatelessWidget {
  const _CurrentSubject({
    required this.subject,
    required this.primaryId,
    required this.onCandidates,
    required this.onEnlarge,
    this.onEditSpecies,
    this.showEditButton = false,
  });
  final MultiBirdSubject subject;
  final String? primaryId;
  final VoidCallback onCandidates, onEnlarge;
  final VoidCallback? onEditSpecies;
  final bool showEditButton;

  @override
  Widget build(BuildContext context) {
    final status = subject.classification.status;
    final classified = status == MultiBirdClassificationStatus.classified;
    final recognizing = status == MultiBirdClassificationStatus.pending || status == MultiBirdClassificationStatus.processing;
    final manual = subject.humanDecision.hasOverride;
    final color = subject.classification.verdict == MultiBirdVerdict.high ? const Color(0xFF7EE0A3) : const Color(0xFFF6C873);
    final headlineText = recognizing
        ? '正在识别'
        : _species(subject);
    final sourceHint = recognizing
        ? '正在识别这只鸟，完成后更新鸟名'
        : manual
        ? '人工确认'
        : classified
        ? (subject.classification.verdict == MultiBirdVerdict.high ? 'AI 最初识别为 · 把握较高' : 'AI 最初识别为 · 建议核对')
        : '暂未识别';

    return Container(
      padding: const EdgeInsets.only(top: 10, bottom: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: TaskUi.darkSep, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${subject.ordinal} 号鸟${subject.id == primaryId ? ' · 主要拍摄对象' : ''}',
                key: const ValueKey('multibird-current-target'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: TaskUi.darkInk2),
              ),
              Text(
                sourceHint,
                style: TextStyle(
                  fontSize: 14.5,
                  color: manual ? const Color(0xFF7EE0A3) : TaskUi.darkInk2,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    headlineText,
                    key: const ValueKey('multibird-current-species'),
                    style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w600, color: TaskUi.darkInk),
                  ),
                  if (!recognizing && !manual && subject.classification.candidates.isNotEmpty && subject.classification.verdict == MultiBirdVerdict.unknown)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text('可能是：${subject.classification.candidates.first.name}', style: const TextStyle(fontSize: 15, color: TaskUi.darkInk2)),
                    ),
                  if (!recognizing && !manual && subject.classification.candidates.firstOrNull?.latinName != null)
                    Text(
                      subject.classification.candidates.first.latinName!,
                      style: const TextStyle(fontSize: 13.5, fontStyle: FontStyle.italic, color: TaskUi.darkInk2),
                    ),
                ],
              ),
              if (showEditButton)
                TextButton.icon(
                  key: const ValueKey('multibird-edit-current'),
                  onPressed: onEditSpecies,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF7EE0A3),
                    minimumSize: const Size(48, TaskUi.minTouch),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text('修改 ${subject.ordinal} 号鸟的名称'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (manual)
            const Text('已采用人工确认名称，AI 原始候选保留在下方详细指标中。', style: TextStyle(fontSize: 14.5, color: TaskUi.darkInk2, height: 1.4))
          else if (classified) ...[
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 2,
              children: [
                Text(
                  subject.classification.verdict == MultiBirdVerdict.high
                      ? '鸟种识别把握较高（原始概率见详细指标）'
                      : '鸟种识别把握一般，建议查看候选核对',
                  style: TextStyle(fontSize: 14.5, color: color, fontWeight: FontWeight.w500),
                ),
                TextButton.icon(
                  key: const ValueKey('multibird-view-candidates'),
                  onPressed: onCandidates,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF8AD4A4),
                    minimumSize: const Size(48, TaskUi.minTouch),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                  ),
                  icon: const Icon(Icons.chevron_right_rounded, size: 20),
                  label: const Text('查看候选'),
                ),
              ],
            ),
          ] else if (!recognizing) ...[
            Text(
              subject.classification.skipReason == MultiBirdSkipReason.tooSmall
                  ? '这只鸟太小，暂时无法识别，可放大看细节。'
                  : subject.classification.skipReason == MultiBirdSkipReason.blurred
                  ? '这只鸟画面较模糊，暂时无法识别，可放大核对。'
                  : '暂时还没有这只鸟的识别结果。',
              style: const TextStyle(fontSize: 15, color: TaskUi.darkInk2, height: 1.4),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const ValueKey('multibird-view-candidates'),
                onPressed: onEnlarge,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF7EE0A3),
                  minimumSize: const Size(48, TaskUi.minTouch),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                ),
                icon: const Icon(Icons.fullscreen_rounded, size: 19),
                label: const Text('看这只'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CandidateList extends StatelessWidget {
  const _CandidateList({super.key, required this.subject});
  final MultiBirdSubject subject;
  @override
  Widget build(BuildContext context) => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'AI 原始鸟种候选 · ${subject.ordinal} 号鸟',
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: Color(0xFF7EE0A3)),
        ),
        if (subject.classification.candidates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text('${subjectStatus(subject)}，暂无鸟种候选。', style: const TextStyle(color: TaskUi.darkInk2)),
          ),
        for (var i = 0; i < subject.classification.candidates.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${i + 1}',
                  style: const TextStyle(color: Color(0xFF7EE0A3), fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(subject.classification.candidates[i].name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: TaskUi.darkInk)),
                      if (subject.classification.candidates[i].latinName != null)
                        Text(
                          subject.classification.candidates[i].latinName!,
                          style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: TaskUi.darkInk2),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _percent(subject.classification.candidates[i].confidence),
                  style: const TextStyle(color: Color(0xFF7EE0A3), fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Text('以上名称是同一只 ${subject.ordinal} 号鸟的候选。', style: const TextStyle(fontSize: 13, color: TaskUi.darkInk2)),
      ],
    ),
  );
}

class _SubjectStatus extends StatelessWidget {
  const _SubjectStatus({required this.subject, required this.primary});
  final MultiBirdSubject subject;
  final MultiBirdSubject? primary;
  @override
  Widget build(BuildContext context) => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('当前目标状态', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: TaskUi.darkInk)),
        _Fact('查看对象', '${subject.ordinal} 号鸟'),
        _Fact('识别状态', subjectStatus(subject)),
        _Fact('AI 分类置信度', _percent(subject.classification.candidates.firstOrNull?.confidence)),
        _Fact('照片主鸟', primary == null ? '暂无主鸟' : '${primary!.ordinal} 号 · ${primary!.displaySpecies ?? subjectStatus(primary!)}'),
      ],
    ),
  );
}

class _PhotoScore extends StatelessWidget {
  const _PhotoScore({required this.snapshot, required this.manualScore, required this.clarityState});
  final MultiBirdSnapshot snapshot;
  final double? manualScore;
  final ClarityState clarityState;
  @override
  Widget build(BuildContext context) {
    final score = snapshot.photoScore;
    final manual = manualScore;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('照片画质评分（整张照片）', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: TaskUi.darkInk)),
          _Fact(
            '系统画质参考分（满分 5）',
            score == null ? '评分信息待确认' : '${score.value.toStringAsFixed(1)} / ${(score.scaleMax == score.scaleMax.roundToDouble() ? score.scaleMax.toStringAsFixed(0) : score.scaleMax.toString())}',
            valueKey: const ValueKey('multibird-photo-score'),
          ),
          _Fact(
            '清晰度评估',
            _clarityLabel(clarityState),
            valueKey: const ValueKey('multibird-photo-clarity'),
          ),
          _Fact(
            '人工评分（满分 10）',
            manual == null
                ? '尚未评分'
                : manual.isFinite && manual >= 0 && manual <= 10
                ? '${manual.toStringAsFixed(1)} / 10'
                : '评分待核对',
          ),
          const Text('以上为整张照片的画质分，与单只鸟的鸟种识别把握度相互独立。', style: TextStyle(fontSize: 13.5, color: TaskUi.darkInk2, height: 1.4)),
        ],
      ),
    );
  }
}

String _clarityLabel(ClarityState state) => switch (state) {
  ClarityState.clear => '清晰',
  ClarityState.average => '一般',
  ClarityState.blurred => '模糊',
  ClarityState.unknown => '未评估',
};

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.valueKey});
  final String label, value;
  final Key? valueKey;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(fontSize: 15, color: TaskUi.darkInk2)),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            key: valueKey,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 15.5, color: TaskUi.darkInk, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFF151917),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: TaskUi.darkSep),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.title, required this.text, this.action, this.onAction});
  final IconData icon;
  final String title, text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(icon, color: const Color(0xFFF6C873), size: 32),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17, color: TaskUi.darkInk),
          ),
          const SizedBox(height: 6),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14.5, color: TaskUi.darkInk2, height: 1.45),
          ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: const Color(0xFF7EE0A3)),
              child: Text(action!),
            ),
        ],
      ),
    ),
  );
}

/// 纯黑暗室全屏查看大图页：完整保留并融合同事「看这只 / 看原图」单鸟裁切聚焦能力。
class _MultiBirdDarkEnlargePage extends StatefulWidget {
  const _MultiBirdDarkEnlargePage({
    required this.controller,
    required this.photo,
    required this.media,
    this.imageBuilder,
  });

  final MultiBirdDetailCubit controller;
  final PhotoDetail photo;
  final ReviewMediaContext media;
  final MultiBirdImageBuilder? imageBuilder;

  @override
  State<_MultiBirdDarkEnlargePage> createState() => _MultiBirdDarkEnlargePageState();
}

class _MultiBirdDarkEnlargePageState extends State<_MultiBirdDarkEnlargePage> {
  final _transform = TransformationController();
  bool _focusBird = true;
  String? _appliedFocusKey;
  Offset? _doubleTapPosition;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _handleDoubleTap(Size viewport) {
    final currentScale = _transform.value.getMaxScaleOnAxis();
    if (currentScale > 1.35) {
      setState(() {
        _focusBird = false;
        _appliedFocusKey = '${widget.controller.state.selectedId}|false|${viewport.width.round()}x${viewport.height.round()}';
        _transform.value = Matrix4.identity();
      });
      return;
    }
    const targetScale = 3.0;
    final focus = _doubleTapPosition ?? Offset(viewport.width / 2, viewport.height / 2);
    final dx = (viewport.width / 2 - focus.dx * targetScale).clamp(viewport.width * (1 - targetScale), 0.0);
    final dy = (viewport.height / 2 - focus.dy * targetScale).clamp(viewport.height * (1 - targetScale), 0.0);
    setState(() {
      _appliedFocusKey = '${widget.controller.state.selectedId}|$_focusBird|${viewport.width.round()}x${viewport.height.round()}';
      _transform.value = Matrix4.identity()
        ..translateByDouble(dx, dy, 0, 1)
        ..scaleByDouble(targetScale, targetScale, 1, 1);
    });
  }

  void _applyFocus(MultiBirdDetailState state, Size viewport) {
    final key = '${state.selectedId}|$_focusBird|${viewport.width.round()}x${viewport.height.round()}';
    if (_appliedFocusKey == key) return;
    _appliedFocusKey = key;
    if (!_focusBird) {
      _transform.value = Matrix4.identity();
      return;
    }
    final subject = state.selected;
    final snapshot = state.snapshot;
    if (subject == null || snapshot == null || viewport.width <= 0 || viewport.height <= 0) {
      _transform.value = Matrix4.identity();
      return;
    }
    final source = Size(snapshot.sourceImage.width.toDouble(), snapshot.sourceImage.height.toDouble());
    final geometry = MultiBirdGeometry(source: source, viewport: viewport);
    final rect = geometry.subjectRect(subject.box);
    if (rect.width <= 1 || rect.height <= 1) {
      _transform.value = Matrix4.identity();
      return;
    }
    final scaleX = viewport.width / (rect.width * 1.38);
    final scaleY = viewport.height / (rect.height * 1.38);
    final scale = (scaleX < scaleY ? scaleX : scaleY).clamp(1.25, 4.5);
    final dx = (viewport.width / 2 - rect.center.dx * scale).clamp(viewport.width * (1 - scale), 0.0);
    final dy = (viewport.height / 2 - rect.center.dy * scale).clamp(viewport.height * (1 - scale), 0.0);
    _transform.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: TaskUi.darkBg,
      appBar: AppBar(
        backgroundColor: TaskUi.darkBg,
        foregroundColor: TaskUi.darkInk,
        iconTheme: const IconThemeData(color: TaskUi.darkInk),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: const BackButton(color: TaskUi.darkInk),
        centerTitle: true,
        title: BlocBuilder<MultiBirdDetailCubit, MultiBirdDetailState>(
          bloc: widget.controller,
          builder: (_, state) {
            final active = state.selected;
            return Text(
              active == null ? '查看大图' : '第 ${active.ordinal} 只鸟 · 查看大图',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: TaskUi.darkInk),
            );
          },
        ),
      ),
      body: SafeArea(
        top: false,
        child: BlocBuilder<MultiBirdDetailCubit, MultiBirdDetailState>(
          bloc: widget.controller,
          builder: (context, state) {
            final hasSubject = state.selected != null && state.snapshot != null;
            return Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, c) {
                      final viewport = Size(c.maxWidth, c.maxHeight);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _applyFocus(state, viewport);
                      });
                      return GestureDetector(
                        onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
                        onDoubleTap: () => _handleDoubleTap(viewport),
                        child: InteractiveViewer(
                          transformationController: _transform,
                          minScale: 1,
                          maxScale: 6,
                          child: MultiBirdPhotoCanvas(
                            photo: widget.photo,
                            snapshot: state.snapshot,
                            selectedId: state.selectedId,
                            onSelect: (id) {
                              widget.controller.select(id);
                              if (mounted) setState(() {});
                            },
                            showBoxes: !_focusBird && state.showBoxes,
                            media: widget.media,
                            height: c.maxHeight,
                            imageBuilder: widget.imageBuilder,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (hasSubject)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF171B19),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: TaskUi.darkSep),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _EnlargeModeButton(
                              label: '看这只',
                              selected: _focusBird,
                              onTap: () => setState(() => _focusBird = true),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _EnlargeModeButton(
                              label: '看原图',
                              selected: !_focusBird,
                              onTap: () => setState(() => _focusBird = false),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (state.snapshot != null && state.snapshot!.subjects.length > 1 && state.phase == MultiBirdDetailPhase.ready)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 140),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: _Selector(
                        state: state,
                        onSelect: (id) {
                          widget.controller.select(id);
                          setState(() {});
                        },
                      ),
                    ),
                  ),
                if (state.phase == MultiBirdDetailPhase.sessionChanged)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('连接已变化，请返回相册重新打开照片。', style: TextStyle(color: TaskUi.darkInk2)),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _EnlargeModeButton extends StatelessWidget {
  const _EnlargeModeButton({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 46,
    child: Material(
      color: selected ? TaskUi.brand : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? Colors.white : TaskUi.darkInk2,
            ),
          ),
        ),
      ),
    ),
  );
}
