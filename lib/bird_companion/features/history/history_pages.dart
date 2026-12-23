import 'dart:async';
import 'dart:convert';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/features/batches/presentation/widgets/batch_cover_image.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_card.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/features/batches/presentation/batch_list_cubit.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'history_api.dart';

part 'history_tasks.dart';
part 'history_storage.dart';

class HistoryScope {
  HistoryScope(this.deps, this.api);
  final BirdCompanionDependencies deps;
  final HistoryApi api;
  static Future<void> open(BuildContext context, {required bool storage, String? filter}) async {
    final deps = BirdCompanionScope.of(context);
    final session = deps.deviceSessionCubit;
    final device = session.state.device;
    if (device == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先连接盒子')));
      return;
    }
    final scope = HistoryScope(deps, HistoryApi(deps.apiClient, device.id, () => session.state.isConnected && session.state.device?.id == device.id));
    await _push(context, storage ? _Storage(scope) : _Select(scope, Cleaning.records, filter));
  }

  Future<void> log(BuildContext context) => _push(context, _HistoryLog(this));
  Future<void> progress(BuildContext context, Payload ticket) async {
    final key = 'history:names:${Uri.encodeComponent(api.device)}:${segment(ticket["task"])}';
    final local = Map<String, dynamic>.of(ticket);
    try {
      if (ticket['labels'] is Map) {
        await deps.cache.write(key, jsonEncode(ticket['labels']));
      } else {
        local['labels'] = objectOf(jsonDecode(deps.cache.read<String>(key) ?? '{}'));
      }
    } catch (_) {
      /* Optional labels must never block recovery of an accepted task. */
    }
    if (context.mounted) await _push(context, _Progress(this, local));
  }

  Future<void> refresh(Payload t, Payload result) async {
    await invalidate(completedRecords(t, result));
    notify();
  }

  Future<void> invalidate(Set<String> ids) async {
    if (ids.isEmpty) return;
    await deps.pendingOperationStore.markDeletedRecords(api.device, ids);
    await deps.cache.invalidateDeletedRecords(api.device, ids);
    deps.dataChangeBus.publishChange(RecordsDeleted(api.device, Set.unmodifiable(ids)));
  }

  void notify() {
    if (api.connected()) deps.dataChangeBus.publish({AppDataResource.batches, AppDataResource.photos, AppDataResource.cache}, reason: 'history-maintenance');
  }
}

Future<void> _push(BuildContext context, Widget page) => Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(builder: (_) => page));
const _red = Color(0xffa33628);
const _ochre = Color(0xff805208);
const _body = SettingsTypography.body;
Widget _box(List<Widget> children) => BirdSettingsCard(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.symmetric(vertical: 8),
  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
);
Widget _heading(String s) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: Text(s, style: SettingsTypography.title),
);
Widget _notice(String text) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: Text(text, style: _body),
);
Widget _impact(IconData icon, String title, String description, {Color tone = AppColors.forestPrimary}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1, right: 10),
        child: Icon(icon, color: tone, size: 22),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: _body.copyWith(color: tone, fontWeight: FontWeight.w600),
            ),
            if (description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(description, style: _body),
              ),
          ],
        ),
      ),
    ],
  ),
);
Widget _screen(String title, List<Widget> children, {Widget? action, VoidCallback? reload, Widget? trailing}) => Builder(
  builder: (context) {
    final large = MediaQuery.textScalerOf(context).scale(16) > 18 || MediaQuery.sizeOf(context).width < 360;
    final actions = <Widget>[?trailing, if (reload != null) IconButton(onPressed: reload, tooltip: '刷新', icon: const Icon(Icons.refresh))];
    return Theme(
      data: Theme.of(context).copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 56),
            backgroundColor: AppColors.forestPrimary,
            foregroundColor: Colors.white,
            textStyle: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
        ),
        expansionTileTheme: const ExpansionTileThemeData(shape: Border(), collapsedShape: Border(), tilePadding: EdgeInsets.zero),
      ),
      child: BirdSettingsScaffold(
        title: title,
        titleFontSize: large ? 21 : 24,
        actions: actions,
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 18), children: children),
        bottomNavigationBar: action == null
            ? null
            : DecoratedBox(
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.divider)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 8), child: action),
                ),
              ),
      ),
    );
  },
);

Widget _batchCover(BatchSummary batch, {double width = 84}) {
  const empty = ColoredBox(
    color: AppColors.brandLight,
    child: Icon(Icons.photo_library_outlined, color: AppColors.forestPrimary),
  );
  return ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: SizedBox(
      width: width,
      height: width * .75,
      child: BatchCoverImage(batch, fallback: empty),
    ),
  );
}

void _message(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));
String _stamp(Object? v) => historyTimestamp(v);

class _Select extends StatefulWidget {
  const _Select(this.scope, this.kind, [this.filter]);
  final HistoryScope scope;
  final Cleaning kind;
  final String? filter;
  @override
  State<_Select> createState() => _SelectState();
}

class _SelectState extends State<_Select> {
  late final scope = widget.scope;
  late final list = BatchListCubit(scope.deps.batchRepository);
  final selected = <String, BatchSummary>{};
  bool busy = false, ready = false;
  String? error;
  Payload? existing;
  Set<String> exemptions = {};
  Map<String, String> states = {};
  StreamSubscription<dynamic>? session;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    session = scope.deps.deviceSessionCubit.stream.listen((_) {
      if (!mounted) return;
      if (!scope.api.connected()) {
        _generation++;
        setState(() {
          ready = false;
          error = '连接已变化，请连接原盒子后刷新。';
          if (scope.deps.deviceSessionCubit.state.device?.id != scope.api.device) selected.clear();
        });
      } else if (!ready && !busy) {
        _load();
      }
    });
    _load();
  }

  @override
  void dispose() {
    session?.cancel();
    list.close();
    super.dispose();
  }

  late String? filter = widget.filter;
  Future<void> _load({bool more = false}) async {
    final generation = ++_generation;
    setState(() {
      ready = false;
      error = null;
    });
    try {
      await scope.api.ready(widget.kind);
      final old = await scope.api.pending();
      if (!mounted || generation != _generation) return;
      existing = old?['step'] == 'plan' ? null : old;
      if (!widget.kind.deleting) exemptions = await _protected(scope.api);
      if (!mounted || generation != _generation) return;
      final known = {
        ...scope.deps.cache.cachedBatchIds(scope.api.device),
        ...selected.keys,
        for (final op in scope.deps.pendingOperationStore.readAll())
          if (op.deviceId == scope.api.device && op.isReviewEdit && op.projectId != null) op.projectId!,
        ...(old?['ids'] as List? ?? []).whereType<String>(),
      };
      if (more) {
        await list.loadMore();
      } else {
        await list.load(filter: filter);
      }
      if (!mounted || generation != _generation) return;
      final snapshot = await scope.api.recordStates({...known, ...list.state.items.map((e) => e.id)});
      if (!mounted || generation != _generation) return;
      states = snapshot;
      selected.removeWhere((id, _) => states[id] != 'active');
      final deleted = {
        for (final e in states.entries)
          if (e.value == 'deleted') e.key,
      };
      if (deleted.isNotEmpty) {
        await scope.invalidate(deleted);
        scope.notify();
      }
      if (!mounted || generation != _generation) return;
      scope.api.check();
      setState(() => ready = true);
    } catch (e) {
      if (mounted && generation == _generation) setState(() => error = historyError(e));
    }
  }

  bool _available(BatchSummary b) => !b.countsFromCache && states[b.id] == 'active';
  void _select(Iterable<BatchSummary> items) {
    final next = {
      ...selected,
      for (final b in items)
        if (_available(b)) b.id: b,
    };
    if (next.length > 200) {
      _message(context, '一次最多选择 200 条，请分批处理');
      return;
    }
    setState(() => selected.addAll(next));
  }

  Future<void> _review() async {
    if (busy || selected.isEmpty || !ready || existing != null) return;
    setState(() => busy = true);
    try {
      final plan = await scope.api.plan(widget.kind, selected.keys);
      if (!mounted || !ready) return;
      final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _Confirm(scope, plan, Map.of(selected))));
      if (!mounted) return;
      final reload = sent == true || await scope.api.pending() != null;
      if (mounted && reload) {
        selected.clear();
        await _load();
      }
    } catch (e) {
      if (mounted) _message(context, historyError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<BatchListCubit, BatchListState>(
    bloc: list,
    builder: (context, state) {
      final deleting = widget.kind.deleting;
      final active = ready && !busy && !state.loading && existing == null && state.error == null;
      final items = state.items.where((b) => states[b.id] != 'deleted').toList();
      final visible = items.map((b) => b.id).toSet();
      final hidden = selected.keys.where((id) => !visible.contains(id)).length;
      return _screen(
        deleting ? '管理拍摄记录' : '选择预览图',
        [
          if (existing != null)
            _box([
              _heading('上次操作还需核对'),
              FilledButton(
                onPressed: () async {
                  await scope.log(context);
                  if (mounted) await _load();
                },
                child: const Text('查看清理记录'),
              ),
            ]),
          if (error != null) _notice(error!) else if (!ready) const LinearProgressIndicator(),
          if (ready) ...[
            if (items.any((b) => b.countsFromCache)) _notice('部分记录来自手机缓存，重新连接并刷新后才能选择。'),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                for (final tab in const <String?, String>{null: '全部', 'in_progress': '进行中', 'review': '待挑选', 'failed': '异常'}.entries)
                  Semantics(
                    selected: state.filter == tab.key,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(width: 3, color: state.filter == tab.key ? AppColors.forestPrimary : Colors.transparent)),
                      ),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          foregroundColor: state.filter == tab.key ? AppColors.forestPrimary : SettingsTypography.secondary,
                        ),
                        onPressed: busy
                            ? null
                            : () {
                                if (tab.key == filter) return;
                                filter = tab.key;
                                _load();
                              },
                        child: Text(tab.value, style: TextStyle(fontWeight: state.filter == tab.key ? FontWeight.bold : FontWeight.normal)),
                      ),
                    ),
                  ),
              ],
            ),
            const Divider(height: 1, color: AppColors.divider),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: active && items.any(_available) ? () => _select(items) : null,
                  child: Text(state.hasMore ? '选中已显示的 ${items.where(_available).length} 条' : '全选（${items.where(_available).length}）'),
                ),
                TextButton(onPressed: active && selected.isNotEmpty ? () => setState(selected.clear) : null, child: const Text('清空选择')),
              ],
            ),
            if (hidden > 0)
              ExpansionTile(
                title: Text('已选 ${selected.length} 条，其中 $hidden 条不在当前列表'),
                children: [
                  for (final entry in selected.entries.where((e) => !visible.contains(e.key)))
                    ListTile(
                      title: Text('${entry.value.name} · ${_stamp(entry.value.createdAt)}'),
                      trailing: TextButton(onPressed: active ? () => setState(() => selected.remove(entry.key)) : null, child: const Text('取消选择')),
                    ),
                ],
              ),
            if (state.loading) const LinearProgressIndicator() else if (state.error != null) _notice('无法读取拍摄记录，请刷新') else if (items.isEmpty) _notice(state.filter == null ? '还没有可选的拍摄记录。' : '这里没有符合条件的记录，试试「全部」。'),
            for (final b in items)
              Material(
                color: selected.containsKey(b.id) ? const Color(0xffeff5ec) : Colors.white,
                shape: const Border(bottom: BorderSide(color: AppColors.divider)),
                child: CheckboxListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 11),
                  secondary: _batchCover(b, width: MediaQuery.sizeOf(context).width < 360 ? 56 : 74),
                  activeColor: AppColors.forestPrimary,
                  key: ValueKey('history-${b.id}'),
                  value: selected.containsKey(b.id),
                  title: Text(states[b.id] == null || states[b.id] == 'active' ? b.name : '${b.name} · ${reasonText(states[b.id])}', style: SettingsTypography.item),
                  subtitle: Wrap(
                    spacing: 10,
                    children: [
                      Text(_stamp(b.createdAt), style: _body.copyWith(fontSize: 17, color: SettingsTypography.secondary)),
                      Text(b.photoSummary, style: SettingsTypography.caption),
                      if (exemptions.contains(b.id))
                        Text(
                          '已保护',
                          style: _body.copyWith(fontSize: 17, color: AppColors.forestPrimary, fontWeight: FontWeight.bold),
                        ),
                    ],
                  ),
                  onChanged: active && _available(b)
                      ? (v) {
                          if (v == true) {
                            _select([b]);
                          } else {
                            setState(() => selected.remove(b.id));
                          }
                        }
                      : null,
                ),
              ),
            if (state.hasMore) TextButton(onPressed: active && !state.loadingMore ? () => _load(more: true) : null, child: const Text('加载更多记录')),
          ],
        ],
        action: Row(
          children: [
            Expanded(
              child: Text('已选 ${selected.length} 条', style: _body.copyWith(fontWeight: FontWeight.w600)),
            ),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: active && selected.isNotEmpty ? _review : null,
                child: Text(
                  busy
                      ? '正在核对…'
                      : deleting
                      ? '核对删除范围'
                      : '核对清理范围',
                ),
              ),
            ),
          ],
        ),
        trailing: IconButton(
          icon: const Icon(Icons.history),
          tooltip: '清理记录',
          onPressed: busy
              ? null
              : () async {
                  await scope.log(context);
                  if (mounted) await _load();
                },
        ),
        reload: busy ? null : _load,
      );
    },
  );
}

class _Confirm extends StatefulWidget {
  const _Confirm(this.scope, this.plan, this.records);
  final HistoryScope scope;
  final HistoryPlan plan;
  final Map<String, BatchSummary> records;
  String label(String id, {required bool wrapDate}) {
    final b = records[id];
    if (b == null) return '拍摄记录';
    return wrapDate ? '${b.name}\n${_stamp(b.createdAt)}' : '${b.name} · ${_stamp(b.createdAt)}';
  }

  @override
  State<_Confirm> createState() => _ConfirmState();
}

class _ConfirmState extends State<_Confirm> {
  bool partial = false, exemptions = false, sending = false, invalid = false;
  String? error;
  Widget _record(String id) {
    final b = widget.records[id];
    if (b == null) return _notice('拍摄记录');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          _batchCover(b),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.name, style: SettingsTypography.item),
                Text(_stamp(b.createdAt), style: SettingsTypography.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (sending || invalid) return;
    setState(() => sending = true);
    final api = widget.scope.api;
    try {
      final t = await api.submit(widget.plan, partial, exemptions, labels: {for (final id in widget.plan.ids) id: widget.label(id, wrapDate: false)});
      if (mounted) await widget.scope.progress(context, t);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        invalid = true;
        error = e is ApiException && e.isTransportFailure ? '连接中断，正在核对盒子是否已受理。请从清理记录查询原任务。' : historyError(e);
      });
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.plan, d = p.kind.deleting;
    final actionable = p.available.isNotEmpty && p.count > 0;
    final readingWidth = MediaQuery.sizeOf(context).width - 32;
    final unit = MediaQuery.textScalerOf(context).scale(18);
    final wrapWarning = unit > 20 || readingWidth < unit * 15 + 32;
    final wrapDate = readingWidth < unit * 18 + 32;
    final compactConsent = unit > 20 || readingWidth < unit * 12 + 110;
    final title = !actionable
        ? (d ? '核对删除范围' : '核对清理范围')
        : d
        ? '删除 ${p.count} 条拍摄记录？'
        : '清理 ${p.count} 张预览图？';
    final estimate = amount(p.data['estimated_allocated_bytes']);
    final photos = p.data['photo_count'] ?? p.data['file_count'];
    final marks = p.data['manual_result_count'] ?? p.data['manual_count'];
    return PopScope(
      canPop: !sending,
      child: _screen(
        title,
        [
          if (!actionable) ...[
            _heading(p.blocked.isNotEmpty ? '暂无可处理的记录' : '没有可清理的预览图'),
            for (final id in p.available) _record(id),
          ] else ...[
            if (p.available.length == 1)
              _record(p.available.single)
            else
              ExpansionTile(
                title: Text(d ? '查看拍摄记录' : '来自 ${p.available.length} 条拍摄记录', style: SettingsTypography.item),
                children: [for (final id in p.available) _record(id)],
              ),
            if (d) _notice('涉及 $photos 张照片、$marks 项人工标记') else if (estimate != null && estimate > 0) _notice('可腾出${bytesText(estimate)}'),
            const Divider(height: 28, color: AppColors.divider),
            if (d) ...[
              _impact(Icons.warning_amber_rounded, wrapWarning ? '拍摄记录和人工标记\n删除后无法恢复' : '拍摄记录和人工标记删除后无法恢复', '', tone: _red),
              _notice('相机卡原片和硬盘照片不受影响。'),
              ExpansionTile(
                key: const Key('delete-detail'),
                title: const Text('删除详情', style: SettingsTypography.item),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [_notice('识别结果和浏览图一并删除，复制摘要保留。'), _notice('其他手机未同步的修改将无法合并。'), if (estimate != null && estimate > 0) _notice('可腾出${bytesText(estimate)}')],
              ),
            ] else ...[
              _impact(Icons.sd_card_outlined, '再放大查看可能要插回相机卡。', '', tone: _ochre),
              _notice('缩略图、拍摄记录、标记和手机副本都保留。'),
            ],
          ],
          if (p.blocked.isNotEmpty)
            _box([
              ExpansionTile(
                key: const Key('blocked-records'),
                initiallyExpanded: !actionable,
                title: Text(
                  '${p.blocked.length} 条暂不能处理',
                  style: _body.copyWith(color: _ochre, fontWeight: FontWeight.bold),
                ),
                children: [for (final r in p.blocked) _impact(Icons.pause_circle_outline, widget.label(r['project_id'], wrapDate: wrapDate), reasonText(r['reason'] ?? r['reason_code']), tone: _ochre)],
              ),
              if (actionable)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: partial,
                  onChanged: sending || invalid ? null : (v) => setState(() => partial = v == true),
                  title: const Text('同意跳过无法处理的记录', style: _body),
                ),
            ]),
          if (actionable && p.protectedCount > 0)
            _box([
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: exemptions,
                onChanged: sending || invalid ? null : (v) => setState(() => exemptions = v == true),
                secondary: compactConsent ? null : const Icon(Icons.shield_outlined, color: _ochre),
                title: Text(
                  '本次也清理受保护的预览图',
                  style: _body.copyWith(color: _ochre, fontWeight: FontWeight.w600),
                ),
              ),
            ]),
          if (error != null) _notice(error!),
        ],
        action: _confirmationActions(
          context,
          TextButton(onPressed: sending ? null : () => Navigator.pop(context, invalid), child: const Text('返回修改')),
          invalid
              ? FilledButton(
                  onPressed: () async {
                    await widget.scope.log(context);
                    if (mounted) Navigator.pop(context, true);
                  },
                  child: const Text('查看清理记录'),
                )
              : actionable
              ? FilledButton(
                  style: d ? FilledButton.styleFrom(backgroundColor: _red, foregroundColor: Colors.white) : null,
                  onPressed: !sending && p.allowed(partial, exemptions) ? _submit : null,
                  child: Text(
                    sending
                        ? '正在提交…'
                        : !p.allowed(partial, exemptions)
                        ? '请先勾选确认范围'
                        : d
                        ? '永久删除'
                        : '确认清理',
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

Widget _confirmationActions(BuildContext context, Widget back, Widget? confirm) {
  if (confirm == null) return back;
  if (MediaQuery.sizeOf(context).width < 380 || MediaQuery.textScalerOf(context).scale(16) > 18) {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [confirm, back]);
  }
  return Row(
    children: [
      back,
      const SizedBox(width: 10),
      Expanded(child: confirm),
    ],
  );
}
