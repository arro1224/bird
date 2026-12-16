import 'dart:async';

import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import '../domain/multi_bird_actions.dart';
import '../domain/multi_bird_models.dart';
import '../domain/multi_bird_repository.dart';
import 'multi_bird_detail_cubit.dart';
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
  bool _openingEditor = false;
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
    icon: const Icon(Icons.history),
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
          builder: (_) => Scaffold(
            backgroundColor: AppColors.paper,
            appBar: AppBar(title: const Text('查看大图')),
            body: SafeArea(
              child: BlocBuilder<MultiBirdDetailCubit, MultiBirdDetailState>(
                bloc: controller,
                builder: (context, state) => Column(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) => InteractiveViewer(
                          minScale: 1,
                          maxScale: 6,
                          child: MultiBirdPhotoCanvas(
                            photo: widget.photo,
                            snapshot: state.snapshot,
                            selectedId: state.selectedId,
                            onSelect: controller.select,
                            showBoxes: state.showBoxes,
                            media: widget.media,
                            height: c.maxHeight,
                            imageBuilder: widget.imageBuilder,
                          ),
                        ),
                      ),
                    ),
                    if (state.snapshot != null && state.phase == MultiBirdDetailPhase.ready)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 180),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(12),
                          child: _Selector(state: state, onSelect: controller.select),
                        ),
                      ),
                    if (state.phase == MultiBirdDetailPhase.sessionChanged) const Padding(padding: EdgeInsets.all(16), child: Text('连接已变化，请返回相册重新打开照片。')),
                  ],
                ),
              ),
            ),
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
    builder: (context, state) {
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
        return Column(children: [if (pending != null) _pendingNotice(pending), if (history) _historyLink(historyDevice), widget.legacyContent]);
      }
      final snapshot = state.snapshot;
      final active = state.selected;
      final blocked = state.phase == MultiBirdDetailPhase.sessionChanged;
      return Material(
        color: AppColors.paper,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          if (snapshot != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 5,
                children: [
                  Text(
                    snapshot.detectionStatus != MultiBirdDetectionStatus.completed || snapshot.candidateCount == 0
                        ? '照片识别结果'
                        : snapshot.truncated
                        ? '本图显示 ${snapshot.candidateCount} 个候选目标'
                        : snapshot.candidateCount == 1
                        ? '照片识别结果'
                        : '本图 ${snapshot.candidateCount} 个候选目标',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink),
                  ),
                  Text(snapshot.primarySubject == null ? '暂无主鸟' : '主鸟：${snapshot.primarySubject!.ordinal} 号', style: const TextStyle(fontSize: 12, color: AppColors.inkMuted)),
                ],
              ),
            ),
            if (state.result!.isStale)
              _Notice(
                icon: Icons.history,
                title: '上次识别结果 · 离线缓存',
                text: state.result!.refreshError == null ? '当前展示已保存的结果，联网后可重新加载。' : '暂时无法更新，当前展示上次保存的结果。',
                action: '重新加载',
                onAction: () => unawaited(_cubit.load(forceRefresh: true)),
              ),
            if (snapshot.truncated) _Notice(icon: Icons.info_outline, title: '检测结果已截断', text: snapshot.totalDetectedCount == null ? '当前只展示部分目标。' : '共检测到 ${snapshot.totalDetectedCount} 个目标，当前展示 ${snapshot.candidateCount} 个。'),
          ],
          MultiBirdPhotoCanvas(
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
          ),
          const SizedBox(height: 10),
          if (snapshot != null && snapshot.subjects.isNotEmpty) ...[
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('点选鸟框或下方编号查看结果', style: TextStyle(fontSize: 12, color: AppColors.inkMuted)),
                TextButton.icon(
                  key: const ValueKey('multibird-box-toggle'),
                  onPressed: () => _cubit.setBoxes(!state.showBoxes),
                  icon: Icon(state.showBoxes ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 16),
                  label: Text(state.showBoxes ? '隐藏鸟框' : '显示鸟框'),
                ),
              ],
            ),
            if (snapshot.subjects.length > 1 || snapshot.primarySubjectId == null) ...[
              _Selector(state: state, onSelect: _cubit.select),
              const SizedBox(height: 12),
            ],
          ],
          if (state.phase == MultiBirdDetailPhase.loading) const _Notice(icon: Icons.hourglass_top, title: '正在读取识别结果', text: '照片级操作仍作用于整张照片。'),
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
            _Notice(icon: Icons.hourglass_empty, title: snapshot.detectionStatus == MultiBirdDetectionStatus.failed ? '这次检测未完成' : '正在检测照片', text: '当前还没有可查看的鸟结果。', action: '重新加载', onAction: () => unawaited(_cubit.load(forceRefresh: true))),
          if (snapshot != null && snapshot.isNoBird) _Notice(icon: Icons.flutter_dash_outlined, title: state.result!.isStale ? '上次结果未检测到鸟' : '这张照片未检测到鸟', text: '你仍然可以查看大图、保留照片或添加标签。', action: '查看大图', onAction: _enlarge),
          if (active != null) _CurrentSubject(subject: active, primaryId: snapshot!.primarySubjectId, onCandidates: _candidates, onEnlarge: _enlarge),
          if (pending != null && !blocked) _pendingNotice(pending),
          if (_actions != null &&
              !blocked &&
              pending == null &&
              (state.result?.source == MultiBirdReadSource.remote || _offline != null && state.result?.source == MultiBirdReadSource.cache) &&
              state.result?.capabilities?.subjectDecision == true &&
              active?.classification.canEditSpecies == true)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: OutlinedButton.icon(
                key: const ValueKey('multibird-edit-current'),
                onPressed: _openingEditor || !widget.navigationEnabled ? null : () => _edit(snapshot!, active!.id),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('修改当前鸟种'),
              ),
            ),
          if (_actions != null && !blocked && state.result?.capabilities?.history == true) _historyLink(snapshot!.deviceId),
          if (last != null && last.undoOf == null && pending == null && !blocked)
            TextButton.icon(
              key: const ValueKey('multibird-undo-last'),
              onPressed: !_openingEditor && widget.navigationEnabled && _offline?.canSynchronizeDecisions == true ? () => _undo(last!) : null,
              icon: const Icon(Icons.undo),
              label: const Text('撤销上次逐鸟修改'),
            ),
          if (snapshot != null && snapshot.subjects.isNotEmpty && active == null) const _Notice(icon: Icons.touch_app_outlined, title: '选择一个目标查看结果', text: '点选照片中的框或下方编号。'),
          const SizedBox(height: 12),
          IgnorePointer(
            ignoring: blocked,
            child: Opacity(opacity: blocked ? .45 : 1, child: widget.photoActions),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '保留和标签作用于整张照片',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.inkMuted),
            ),
          ),
          if (snapshot != null)
            _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    key: const ValueKey('multibird-details-toggle'),
                    onTap: () => _cubit.setDetails(!state.detailsExpanded),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          const Icon(Icons.bar_chart_rounded, color: AppColors.brand),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text('详细指标', style: TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          Icon(state.detailsExpanded ? Icons.expand_less : Icons.expand_more),
                        ],
                      ),
                    ),
                  ),
                  if (state.detailsExpanded) ...[
                    const Divider(height: 26),
                    if (active != null) ...[
                      _CandidateList(key: _detailsKey, subject: active),
                      const SizedBox(height: 14),
                      _SubjectStatus(subject: active, primary: snapshot.primarySubject),
                      const SizedBox(height: 14),
                    ],
                    _PhotoScore(snapshot: snapshot, manualScore: widget.manualScore),
                    SwitchListTile.adaptive(key: const ValueKey('multibird-box-switch'), contentPadding: EdgeInsets.zero, title: const Text('标出照片中的鸟'), value: state.showBoxes, onChanged: _cubit.setBoxes),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 12),
          widget.moreInformation,
        ],
          ),
        ),
      );
    },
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
                        constraints: const BoxConstraints(minHeight: 64),
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: s.id == state.selectedId ? AppColors.brandLight : AppColors.paperStrong,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: s.id == state.selectedId ? AppColors.brand : AppColors.outline, width: s.id == state.selectedId ? 2 : 1),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s.ordinal}  ${_selectorTitle(s)}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                            ),
                            Text(
                              s.id == state.snapshot!.primarySubjectId
                                  ? '主鸟'
                                  : s.classification.status == MultiBirdClassificationStatus.skipped
                                  ? '未分类'
                                  : s.classification.verdict == MultiBirdVerdict.unknown
                                  ? '低置信度'
                                  : subjectStatus(s),
                              style: const TextStyle(fontSize: 11, color: AppColors.inkMuted),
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
                TextButton(key: const ValueKey('multibird-targets-previous'), onPressed: _page > 0 ? () => setState(() => _page--) : null, child: const Text('上一组')),
                Text('${start + 1}–${start + visible.length} / ${subjects.length}', style: const TextStyle(fontSize: 12)),
                TextButton(key: const ValueKey('multibird-targets-next'), onPressed: start + visible.length < subjects.length ? () => setState(() => _page++) : null, child: const Text('下一组')),
              ],
            ),
        ],
      );
    },
  );
}

class _CurrentSubject extends StatelessWidget {
  const _CurrentSubject({required this.subject, required this.primaryId, required this.onCandidates, required this.onEnlarge});
  final MultiBirdSubject subject;
  final String? primaryId;
  final VoidCallback onCandidates, onEnlarge;
  @override
  Widget build(BuildContext context) {
    final classified = subject.classification.status == MultiBirdClassificationStatus.classified;
    final manual = subject.humanDecision.hasOverride;
    final color = subject.classification.verdict == MultiBirdVerdict.high ? AppColors.brand : AppColors.warning;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 5,
            children: [
              Text(
                '当前查看 · ${subject.ordinal} 号${subject.id == primaryId ? ' · 主鸟' : ''}',
                key: const ValueKey('multibird-current-target'),
                style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
              ),
              Text(
                manual
                    ? '人工修正'
                    : classified
                    ? 'AI 建议'
                    : '未分类',
                style: const TextStyle(fontSize: 12, color: AppColors.brand, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _species(subject),
            key: const ValueKey('multibird-current-species'),
            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: AppColors.ink),
          ),
          if (!manual && subject.classification.candidates.isNotEmpty && subject.classification.verdict == MultiBirdVerdict.unknown)
            Text('AI 倾向：${subject.classification.candidates.first.name}', style: const TextStyle(color: AppColors.inkMuted)),
          if (!manual && subject.classification.candidates.firstOrNull?.latinName != null)
            Text(
              subject.classification.candidates.first.latinName!,
              style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColors.inkMuted),
            ),
          const SizedBox(height: 12),
          if (manual)
            const Text('人工修正不带模型置信度，AI 原始候选保留在详细指标中。', style: TextStyle(color: AppColors.inkMuted))
          else if (classified) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    subjectStatus(subject),
                    style: TextStyle(color: color, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  _percent(subject.displayModelConfidence),
                  key: const ValueKey('multibird-current-confidence'),
                  style: TextStyle(color: color, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: subject.displayModelConfidence, color: color, backgroundColor: AppColors.mist, borderRadius: BorderRadius.circular(4)),
          ] else
            Text(
              subject.classification.skipReason == MultiBirdSkipReason.tooSmall
                  ? '这个目标在画面中太小，尚未进入鸟种分类。可以查看大图细节。'
                  : subject.classification.skipReason == MultiBirdSkipReason.blurred
                  ? '这只鸟的画面细节不够清晰，尚未进入鸟种分类。可以查看大图或继续浏览其他目标。'
                  : '当前还没有这只鸟的分类结果。',
              style: const TextStyle(color: AppColors.inkMuted),
            ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('multibird-view-candidates'),
              onPressed: classified ? onCandidates : onEnlarge,
              icon: Icon(classified ? Icons.chevron_right : Icons.fullscreen, size: 18),
              label: Text(classified ? '查看候选' : '查看大图'),
            ),
          ),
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
          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.brand),
        ),
        if (subject.classification.candidates.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text('${subjectStatus(subject)}，暂无鸟种候选。')),
        for (var i = 0; i < subject.classification.candidates.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${i + 1}',
                  style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(subject.classification.candidates[i].name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (subject.classification.candidates[i].latinName != null)
                        Text(
                          subject.classification.candidates[i].latinName!,
                          style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColors.inkMuted),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _percent(subject.classification.candidates[i].confidence),
                  style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        Text('以上名称是同一只 ${subject.ordinal} 号鸟的候选。', style: const TextStyle(fontSize: 12, color: AppColors.inkMuted)),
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
        const Text('当前目标状态', style: TextStyle(fontWeight: FontWeight.w800)),
        _Fact('查看对象', '${subject.ordinal} 号鸟'),
        _Fact('识别状态', subjectStatus(subject)),
        _Fact('AI 分类置信度', _percent(subject.classification.candidates.firstOrNull?.confidence)),
        _Fact('照片主鸟', primary == null ? '暂无主鸟' : '${primary!.ordinal} 号 · ${primary!.displaySpecies ?? subjectStatus(primary!)}'),
      ],
    ),
  );
}

class _PhotoScore extends StatelessWidget {
  const _PhotoScore({required this.snapshot, required this.manualScore});
  final MultiBirdSnapshot snapshot;
  final double? manualScore;
  @override
  Widget build(BuildContext context) {
    final score = snapshot.photoScore;
    final manual = manualScore;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('照片评分', style: TextStyle(fontWeight: FontWeight.w800)),
          _Fact(
            '照片参考分',
            score == null ? '评分信息待确认' : '${score.value.toStringAsFixed(1)} / ${(score.scaleMax == score.scaleMax.roundToDouble() ? score.scaleMax.toStringAsFixed(0) : score.scaleMax.toString())}',
            valueKey: const ValueKey('multibird-photo-score'),
          ),
          _Fact(
            '人工评分',
            manual == null
                ? '尚未评分'
                : manual.isFinite && manual >= 0 && manual <= 10
                ? '${manual.toStringAsFixed(1)} / 10'
                : '评分待核对',
          ),
          const Text('评分作用于整张照片，切换查看其他鸟时保持不变。', style: TextStyle(fontSize: 12, color: AppColors.inkMuted)),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.valueKey});
  final String label, value;
  final Key? valueKey;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: AppColors.inkMuted)),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            key: valueKey,
            textAlign: TextAlign.right,
            style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w700),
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
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.paperStrong,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.outline),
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
          Icon(icon, color: AppColors.brandSoft, size: 38),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: AppColors.ink),
          ),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.inkMuted),
          ),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    ),
  );
}
