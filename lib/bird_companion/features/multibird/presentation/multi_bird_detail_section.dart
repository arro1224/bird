import 'dart:async';
import 'dart:ui' as ui;

import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/photo_detail_layout.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/photo_metrics_panel.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/photo_inspection_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import '../domain/multi_bird_actions.dart';
import '../domain/multi_bird_models.dart';
import '../domain/multi_bird_repository.dart';
import 'multi_bird_detail_cubit.dart';
import 'multi_bird_geometry.dart';
import 'multi_bird_photo_canvas.dart';
import 'multi_bird_edit_page.dart';

class MultiBirdDetailSection extends StatefulWidget {
  const MultiBirdDetailSection({
    super.key,
    required this.repository,
    required this.projectId,
    required this.photo,
    required this.legacyContent,
    required this.photoActions,
    required this.moreInformation,
    this.notices = const [],
    this.photoVersion,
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
  final Widget legacyContent, photoActions, moreInformation;
  final List<Widget> notices;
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

  bool _canEdit(MultiBirdDetailState state, MultiBirdSubject? subject) =>
      _actions != null &&
      state.phase == MultiBirdDetailPhase.ready &&
      (state.result?.source == MultiBirdReadSource.remote || _offline != null && state.result?.source == MultiBirdReadSource.cache) &&
      state.result?.capabilities?.subjectDecision == true &&
      subject?.classification.canEditSpecies == true;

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
    if (oldWidget.photo.summary.id != widget.photo.summary.id || oldWidget.photo.summary.preview != widget.photo.summary.preview || oldWidget.media.deviceNamespace != widget.media.deviceNamespace) {
      _clearPreview();
    }
    if (oldWidget.repository != widget.repository || oldWidget.projectId != widget.projectId || oldWidget.photo.summary.id != widget.photo.summary.id || oldWidget.media.deviceNamespace != widget.media.deviceNamespace) {
      unawaited(_cubit.close());
      _create();
    } else {
      _cubit.updatePhotoVersion(widget.photoVersion);
    }
  }

  @override
  void dispose() {
    _clearPreview();
    unawaited(_decisionChanges?.cancel());
    unawaited(_cubit.close());
    super.dispose();
  }

  // Share the decoded preview with the small subject crop. No second media
  // request or full-resolution decode is needed when the panel is opened.
  ui.Image? _preview;
  bool _focused = false;
  bool _metricsExpanded = false;

  void _rememberPreview(ui.Image image) {
    if (_preview?.isCloneOf(image) == true) return;
    _preview?.dispose();
    setState(() => _preview = image.clone());
  }

  void _clearPreview() {
    _preview?.dispose();
    _preview = null;
    _focused = false;
  }

  Widget _metrics(MultiBirdDetailState state, MultiBirdPendingWrite? pending, {required bool canFocus}) {
    final snapshot = state.snapshot;
    final subject = state.selected;
    final currentWrite = subject != null && pending?.intent.subjectId == subject.id && pending?.intent.baseline.revision == snapshot?.revision ? pending : null;
    final canEdit = pending == null && _canEdit(state, subject);
    final canCheck = state.phase == MultiBirdDetailPhase.ready && currentWrite != null;
    final manual = subject?.humanDecision.hasOverride == true;
    final unclear = subject?.classification.verdict == MultiBirdVerdict.unknown;
    final name = subject?.classification.candidates.firstOrNull?.name;
    final score = snapshot?.photoScore;
    final saveNotice = switch (currentWrite?.delivery) {
      MultiBirdDelivery.unsent => '已存手机，等待同步',
      MultiBirdDelivery.resultUnknown => '还没确认盒子是否存好',
      MultiBirdDelivery.conflict => '鸟名修改待核对',
      MultiBirdDelivery.confirmed || MultiBirdDelivery.applied || null => null,
    };
    return PhotoMetricsPanel(
      key: const ValueKey('multibird-metrics-link'),
      enabled: state.phase != MultiBirdDetailPhase.sessionChanged,
      photo: widget.photo.summary,
      ordinal: subject?.ordinal,
      thumbnail: subject == null
          ? null
          : canFocus
          ? _SubjectThumbnail(image: _preview!, box: subject.box)
          : const ColoredBox(
              color: AppColors.paperStrong,
              child: Icon(Icons.flutter_dash_outlined, color: AppColors.brand),
            ),
      focused: _focused && canFocus,
      onToggleFocus: canFocus ? () => setState(() => _focused = !_focused) : null,
      onExpansionChanged: (expanded) => setState(() {
        _metricsExpanded = expanded;
        _focused = false;
      }),
      conclusion: _metricsConclusion(state, subject),
      manual: manual,
      hint: !manual && unclear && name != null ? '可能是$name' : null,
      notice: saveNotice ?? (state.result?.isStale == true ? '当前显示上次保存的识别结果' : null),
      candidates: subject?.classification.candidates.map((row) => (name: row.name, confidence: row.confidence)).toList() ?? const [],
      editLabel: canCheck
          ? '处理修改'
          : !manual && unclear
          ? '核对鸟种'
          : '改鸟名',
      onEdit: _openingEditor || !widget.navigationEnabled
          ? null
          : canEdit
          ? () => _edit(snapshot!, subject!.id)
          : canCheck
          ? () => _edit(currentWrite.intent.baseline, currentWrite.intent.subjectId)
          : null,
      score: score == null
          ? null
          : (
              label: score.derivedFromSubjectId == null ? '盒子评分' : '识别参考分',
              value: score.value.toStringAsFixed(1),
              maximum: score.scaleMax == score.scaleMax.roundToDouble() ? score.scaleMax.toStringAsFixed(0) : score.scaleMax.toString(),
            ),
    );
  }

  void _openViewer(BuildContext source, String? revision, String? subjectId, {bool focus = true}) {
    final controller = _cubit;
    final detailRoute = ModalRoute.of(context);
    unawaited(
      openPhotoViewer(
        source,
        (_) => BlocBuilder<MultiBirdDetailCubit, MultiBirdDetailState>(
          bloc: controller,
          builder: (context, state) {
            if (state.phase == MultiBirdDetailPhase.sessionChanged) {
              return const Center(child: Text('连接已变化，请返回相册重新打开照片。'));
            }
            final snapshot = state.snapshot;
            final subject = subjectId == null ? null : snapshot?.subject(subjectId);
            if (subjectId != null && snapshot != null && (revision != snapshot.revision || subject == null)) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('识别结果已更新，请返回照片重新选鸟'),
                    TextButton(
                      onPressed: () {
                        final navigator = Navigator.of(context);
                        if (detailRoute == null) {
                          navigator.pop();
                        } else {
                          navigator.popUntil((route) => route == detailRoute);
                        }
                      },
                      child: const Text('返回照片'),
                    ),
                  ],
                ),
              );
            }
            return PhotoInspectionView(
              photo: widget.photo,
              media: widget.media,
              title: subject == null ? '原图' : '第 ${subject.ordinal} 只鸟',
              snapshot: snapshot,
              subjectId: subjectId,
              imageBuilder: widget.imageBuilder,
              showBoxes: state.showBoxes,
              initiallyFocused: focus,
              zoomable: true,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<MultiBirdDetailCubit, MultiBirdDetailState>(
    bloc: _cubit,
    listenWhen: (old, next) => old.phase != next.phase || old.selectedId != next.selectedId || old.snapshot?.revision != next.snapshot?.revision,
    listener: (_, state) {
      if (_focused) setState(() => _focused = false);
      if (state.phase == MultiBirdDetailPhase.sessionChanged) widget.onSessionChanged?.call();
    },
    builder: (context, state) {
      final pending = _pending;
      if (state.phase == MultiBirdDetailPhase.unsupported) {
        if (pending == null) return widget.legacyContent;
        final legacy = widget.legacyContent;
        if (legacy is PhotoDetailLayout) return legacy.withNotice(_pendingNotice(pending));
        return Column(children: [_pendingNotice(pending), legacy]);
      }
      final snapshot = state.snapshot;
      final active = state.selected;
      final blocked = state.phase == MultiBirdDetailPhase.sessionChanged;
      final preview = _preview;
      final canFocus = active != null && active.classification.skipReason != MultiBirdSkipReason.tooSmall && preview != null && MultiBirdGeometry.isAligned(Size(preview.width.toDouble(), preview.height.toDouble()), snapshot?.sourceImage);
      return PhotoDetailLayout(
        horizontalPadding: 14,
        caption: snapshot != null && snapshot.detectionStatus == MultiBirdDetectionStatus.completed && snapshot.candidateCount > 1
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 5,
                  children: [
                    Text(
                      snapshot.truncated ? '本图显示 ${snapshot.candidateCount} 个候选目标' : '本图 ${snapshot.candidateCount} 个候选目标',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink),
                    ),
                    Text(snapshot.primarySubject == null ? '暂无主鸟' : '主鸟：${snapshot.primarySubject!.ordinal} 号', style: const TextStyle(fontSize: 12, color: AppColors.inkMuted)),
                  ],
                ),
              )
            : const SizedBox(height: 10),
        photo: MultiBirdPhotoCanvas(
          photo: widget.photo,
          snapshot: snapshot,
          selectedId: state.selectedId,
          onSelect: _cubit.select,
          onDecodedImage: _rememberPreview,
          focusSelected: _focused && canFocus,
          showBoxes: state.showBoxes,
          media: widget.media,
          imageBuilder: widget.imageBuilder,
          onPrevious: widget.onPrevious,
          onNext: widget.onNext,
          navigationEnabled: widget.navigationEnabled && !blocked,
          onEnlarge: blocked ? null : () => _openViewer(context, snapshot?.revision, state.selectedId, focus: !_metricsExpanded || !canFocus || _focused),
        ),
        children: [
          ...widget.notices,
          if (snapshot != null) ...[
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
          const SizedBox(height: 4),
          if (snapshot != null && snapshot.subjects.isNotEmpty) ...[
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: const ValueKey('multibird-box-toggle'),
                onPressed: () => _cubit.setBoxes(!state.showBoxes),
                icon: Icon(state.showBoxes ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 16),
                label: Text(state.showBoxes ? '隐藏鸟框' : '显示鸟框'),
              ),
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
          if (snapshot != null && snapshot.isNoBird)
            _Notice(icon: Icons.flutter_dash_outlined, title: state.result!.isStale ? '上次结果未检测到鸟' : '这张照片未检测到鸟', text: '你仍然可以查看大图、保留照片或添加标签。', action: '查看大图', onAction: () => _openViewer(context, snapshot.revision, null)),
          if (active != null)
            _CurrentSubject(
              subject: active,
              onEdit: pending == null && !_openingEditor && widget.navigationEnabled && _canEdit(state, active) ? () => _edit(snapshot!, active.id) : null,
            ),
          if (pending != null && !blocked) _pendingNotice(pending),
          if (snapshot != null && snapshot.subjects.isNotEmpty && active == null) const _Notice(icon: Icons.touch_app_outlined, title: '选择一个目标查看结果', text: '点选照片中的框或下方编号。'),
          const SizedBox(height: 12),
          IgnorePointer(
            ignoring: blocked,
            child: Opacity(opacity: blocked ? .45 : 1, child: widget.photoActions),
          ),
          const SizedBox(height: 12),
          _metrics(state, pending, canFocus: canFocus),
          const SizedBox(height: 10),
          widget.moreInformation,
        ],
      );
    },
  );
}

class _SubjectThumbnail extends StatelessWidget {
  const _SubjectThumbnail({required this.image, required this.box});

  final ui.Image image;
  final MultiBirdBox box;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final geometry = MultiBirdGeometry(
        source: Size(image.width.toDouble(), image.height.toDouble()),
        viewport: constraints.biggest,
        focus: box,
      );
      return Stack(
        children: [
          Positioned.fromRect(
            rect: geometry.imageRect,
            child: RawImage(key: const ValueKey('photo-metrics-thumbnail'), image: image, fit: BoxFit.fill),
          ),
        ],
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

String _metricsConclusion(MultiBirdDetailState state, MultiBirdSubject? subject) {
  if (subject != null) {
    final classification = subject.classification;
    final name = classification.candidates.firstOrNull?.name;
    return subject.humanDecision.species ??
        switch (classification.status) {
          MultiBirdClassificationStatus.skipped => classification.skipReason == MultiBirdSkipReason.tooSmall ? '目标过小，暂时无法识别' : '这只太模糊，没认出',
          MultiBirdClassificationStatus.pending || MultiBirdClassificationStatus.processing => '还在识别',
          MultiBirdClassificationStatus.failed => '这次没识别出来',
          MultiBirdClassificationStatus.classified => switch (classification.verdict) {
            MultiBirdVerdict.high when name != null => '很可能是$name',
            MultiBirdVerdict.medium when name != null => '可能是$name',
            _ => '暂时没认准',
          },
        };
  }
  final snapshot = state.snapshot;
  if (state.phase == MultiBirdDetailPhase.sessionChanged) return '连接已变化，请返回相册';
  if (state.phase == MultiBirdDetailPhase.loading) return '正在读取识别结果';
  if (state.result?.isConfirmedNoBird == true) return '这张没发现鸟';
  if (snapshot?.isNoBird == true) return '上次识别没发现鸟';
  return switch (snapshot?.detectionStatus) {
    MultiBirdDetectionStatus.pending || MultiBirdDetectionStatus.processing => '还在识别',
    MultiBirdDetectionStatus.failed => '这次没识别出来',
    MultiBirdDetectionStatus.completed => '请选择照片中的一只鸟',
    null => '识别结果暂不可用',
  };
}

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
  const _CurrentSubject({required this.subject, this.onEdit});

  final MultiBirdSubject subject;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              '第 ${subject.ordinal} 只鸟',
              key: const ValueKey('multibird-current-target'),
              style: const TextStyle(color: AppColors.inkMuted, fontWeight: FontWeight.w700),
            ),
            if (subject.humanDecision.hasOverride) const PhotoRecognitionBadge(label: '鸟名已保存') else if (subject.classification.status == MultiBirdClassificationStatus.classified) const PhotoRecognitionBadge(label: 'AI 分析'),
          ],
        ),
        const SizedBox(height: 4),
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          overflowSpacing: 8,
          children: [
            Text(
              _species(subject),
              key: const ValueKey('multibird-current-species'),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: AppColors.brandDark, fontWeight: FontWeight.w900),
            ),
            if (onEdit != null)
              TextButton.icon(
                key: const ValueKey('multibird-edit-current'),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(!subject.humanDecision.hasOverride && subject.classification.verdict == MultiBirdVerdict.unknown ? '核对鸟种' : '改鸟名'),
              ),
          ],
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
