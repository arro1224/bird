import 'dart:async';
import 'package:flutter/material.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import '../domain/multi_bird_actions.dart';
import '../domain/multi_bird_models.dart';
import '../domain/multi_bird_repository.dart';
import 'multi_bird_edit_controller.dart';
import 'multi_bird_photo_canvas.dart';

class MultiBirdEditOutcome {
  const MultiBirdEditOutcome({this.result, this.queued = false});
  final MultiBirdDecisionResult? result;
  final bool queued;
}

class MultiBirdEditPage extends StatefulWidget {
  const MultiBirdEditPage({
    super.key,
    required this.repository,
    required this.actions,
    required this.snapshot,
    required this.subjectId,
    required this.photo,
    this.media = const ReviewMediaContext(),
    this.imageBuilder,
    this.searchSpecies,
    this.isCurrent,
    this.devices,
  });
  final MultiBirdRepository repository;
  final MultiBirdActions actions;
  final MultiBirdSnapshot snapshot;
  final String subjectId;
  final PhotoDetail photo;
  final ReviewMediaContext media;
  final MultiBirdImageBuilder? imageBuilder;
  final Future<List<SpeciesCandidate>> Function(String)? searchSpecies;
  final bool Function()? isCurrent;
  final Stream<String?>? devices;
  @override
  State<MultiBirdEditPage> createState() => _MultiBirdEditPageState();
}

class _MultiBirdEditPageState extends State<MultiBirdEditPage> {
  late final MultiBirdEditController c;
  late final TextEditingController _text;
  StreamSubscription<String?>? _devices;
  Timer? _debounce;
  var _searchGeneration = 0;
  bool _allowPop = false, _finishing = false, _asking = false, _searching = false;
  List<SpeciesCandidate>? _searchResults;
  String? _searchMessage;
  @override
  void initState() {
    super.initState();
    c = MultiBirdEditController(repository: widget.repository, actions: widget.actions, snapshot: widget.snapshot, subjectId: widget.subjectId, isCurrent: widget.isCurrent)..addListener(_changed);
    _text = TextEditingController(text: c.draft);
    _devices = widget.devices?.listen((device) {
      if (device != widget.snapshot.deviceId) c.invalidate();
    });
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (c.phase == MultiBirdEditPhase.saved && !_finishing) {
      _finishing = true;
      _pop(const MultiBirdEditOutcome(), result: c.result);
    }
    if (c.phase == MultiBirdEditPhase.queued && c.queuedSaved && !_finishing) {
      _finishing = true;
      _pop(const MultiBirdEditOutcome(queued: true));
    }
  }

  void _pop(MultiBirdEditOutcome? outcome, {MultiBirdDecisionResult? result}) {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(result == null ? outcome : MultiBirdEditOutcome(result: result));
    });
  }

  Future<void> _back() async {
    if (c.busy || _asking || _finishing) return;
    if (!c.dirty && c.intent == null) {
      _pop(null);
      return;
    }
    _asking = true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('返回照片？'),
        content: Text(c.intent != null ? (c.offline != null ? '本次请求和草稿已保留在本机。连接原盒子后会继续同步；冲突会保留并提示处理。' : '本次请求和草稿已保留在本机。返回后可从“处理上次逐鸟修改”继续确认，不会自动发送。') : '尚未保存的鸟种修改将被放弃。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('继续编辑')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('返回照片')),
        ],
      ),
    );
    _asking = false;
    if (mounted && leave == true) _pop(null);
  }

  Future<void> _restore() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('恢复 ${c.subject.ordinal} 号鸟的 AI 结果？'),
        content: const Text('只清空这只鸟的人工鸟种。照片标签、保留状态和评分保持不变。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('恢复 AI')),
        ],
      ),
    );
    if (mounted && yes == true) await c.save(restoreAi: true);
  }

  void _search(String value) {
    final generation = ++_searchGeneration;
    _debounce?.cancel();
    c.change(value);
    setState(() {
      _searching = false;
      _searchMessage = null;
      _searchResults = null;
    });
    final query = value.trim();
    if (query.isEmpty || widget.searchSpecies == null) return;
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted || !c.editable || widget.isCurrent?.call() == false) return;
      setState(() => _searching = true);
      try {
        final rows = await widget.searchSpecies!(query);
        if (!mounted || generation != _searchGeneration || !c.editable || widget.isCurrent?.call() == false) return;
        setState(() {
          _searchResults = rows;
          _searching = false;
          _searchMessage = rows.isEmpty ? '没有匹配条目，可使用手动输入的名称。' : null;
        });
      } catch (_) {
        if (!mounted || generation != _searchGeneration || !c.editable) return;
        setState(() {
          _searching = false;
          _searchMessage = '鸟种搜索暂不可用，可选择原候选或手动输入。';
        });
      }
    });
  }

  void _select(String name, String? id) {
    _debounce?.cancel();
    _searchGeneration++;
    _text.text = name;
    c.change(name, id: id);
    setState(() => _searching = false);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    unawaited(_devices?.cancel());
    c.removeListener(_changed);
    c.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_back());
    },
    child: Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: BackButton(onPressed: _back),
        title: const Text('修改当前鸟种'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '正在修改 ${c.subject.ordinal} 号鸟${c.subjectId == c.snapshot.primarySubjectId ? ' · 主鸟' : ''}',
              key: const ValueKey('multibird-edit-target'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
            ),
            const SizedBox(height: 8),
            const Text('保存只修改当前鸟种。照片标签请返回照片后单独添加。', style: TextStyle(color: AppColors.inkMuted)),
            const SizedBox(height: 16),
            MultiBirdPhotoCanvas(photo: widget.photo, snapshot: c.snapshot, selectedId: c.subjectId, onSelect: (_) {}, media: widget.media, imageBuilder: widget.imageBuilder),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('盒子当前结果：${c.subject.displaySpecies ?? '待确认'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (c.subject.classification.candidates.isNotEmpty) Text('AI 原始建议：${c.subject.classification.candidates.first.name} · ${(c.subject.classification.candidates.first.confidence * 100).toStringAsFixed(1)}%'),
                    const Text('人工选择不带模型置信度，AI 原始候选会保留。', style: TextStyle(color: AppColors.inkMuted)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('multibird-species-input'),
              controller: _text,
              enabled: c.editable,
              onChanged: _search,
              maxLength: 256,
              decoration: InputDecoration(
                labelText: '当前鸟种',
                hintText: '输入名称，或从候选中选择',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searching ? const Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2)) : null,
              ),
            ),
            if (c.intent?.species == null && c.intent != null) const Text('原请求：恢复 AI 结果'),
            const SizedBox(height: 10),
            Text(_searchResults == null ? '这只鸟的 AI 原始候选' : '鸟种词典搜索结果', style: const TextStyle(fontWeight: FontWeight.w700)),
            if (_searchMessage != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(_searchMessage!)),
            for (final item in _searchResults ?? c.subject.classification.candidates.map((e) => SpeciesCandidate(speciesId: e.speciesId, name: e.name, confidence: e.confidence)).toList())
              Card(
                child: ListTile(
                  title: Text(item.name),
                  subtitle: Text(_searchResults == null ? '原始 AI ${(item.confidence * 100).toStringAsFixed(1)}%' : '词典条目'),
                  trailing: c.draft.trim() == item.name ? const Icon(Icons.check, color: AppColors.brand) : null,
                  onTap: c.editable ? () => _select(item.name, item.speciesId) : null,
                ),
              ),
            if (c.message != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(c.message!, key: const ValueKey('multibird-edit-message')),
                ),
              ),
            const SizedBox(height: 16),
            if (c.phase == MultiBirdEditPhase.queued)
              FilledButton.icon(key: const ValueKey('multibird-sync-queued'), onPressed: c.offline?.canSynchronizeDecisions == true ? () => c.save() : null, icon: const Icon(Icons.sync), label: const Text('同步当前修改'))
            else if (c.phase == MultiBirdEditPhase.uncertain)
              FilledButton.icon(key: const ValueKey('multibird-retry-decision'), onPressed: () => c.save(), icon: const Icon(Icons.refresh), label: Text(c.hasConfirmedReceipt ? '更新本机显示' : '重试原请求'))
            else if (c.phase == MultiBirdEditPhase.conflict)
              FilledButton.icon(key: const ValueKey('multibird-refresh-conflict'), onPressed: c.refreshConflict, icon: const Icon(Icons.refresh), label: const Text('载入最新结果，保留草稿'))
            else
              FilledButton.icon(
                key: const ValueKey('multibird-save-decision'),
                onPressed: c.editable ? () => c.save() : null,
                icon: c.busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_outlined),
                label: Text(c.busy ? '正在保存' : '保存当前鸟种'),
              ),
            if (c.subject.humanDecision.hasOverride) OutlinedButton(key: const ValueKey('multibird-restore-ai'), onPressed: c.editable ? _restore : null, child: const Text('恢复这只鸟的 AI 结果')),
            if (c.canCancelQueued)
              OutlinedButton(
                key: const ValueKey('multibird-cancel-queued'),
                onPressed: () async {
                  final yes = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('撤销待同步修改？'),
                      content: const Text('这份修改尚未发送到盒子，撤销只移除本机待同步内容。'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('撤销修改')),
                      ],
                    ),
                  );
                  if (yes == true && mounted && await c.cancelQueued() && mounted) _pop(const MultiBirdEditOutcome());
                },
                child: const Text('撤销待同步修改'),
              ),
            if (c.canDiscardRejected)
              TextButton(
                onPressed: () async {
                  final yes = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('放弃旧草稿？'),
                      content: const Text('这份请求已被盒子拒绝，没有提交。放弃后可返回照片重新选择目标。'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('放弃旧草稿')),
                      ],
                    ),
                  );
                  if (yes == true && mounted && await c.discardRejected() && mounted) _pop(const MultiBirdEditOutcome());
                },
                child: const Text('放弃旧草稿并返回照片'),
              ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    ),
  );
}
