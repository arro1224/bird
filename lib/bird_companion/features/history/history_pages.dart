import 'dart:async';
import 'dart:convert';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/features/batches/presentation/batch_list_cubit.dart';
import 'package:aves/bird_companion/features/batches/presentation/widgets/batch_filter_bar.dart';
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
  Future<void> progress(BuildContext context, Payload ticket) => _push(context, _Progress(this, ticket));
  Future<void> refresh(Payload t, Payload result) async {
    await invalidate(completedRecords(t, result));
    notify();
  }

  Future<void> invalidate(Set<String> ids) async {
    if (ids.isEmpty) return;
    await deps.pendingOperationStore.markDeletedRecords(api.device, ids);
    await deps.cache.invalidateDeletedRecords(api.device, ids);
  }

  void notify() {
    if (api.connected()) deps.dataChangeBus.publish({AppDataResource.batches, AppDataResource.photos, AppDataResource.cache}, reason: 'history-maintenance');
  }
}

Future<void> _push(BuildContext context, Widget page) => Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(builder: (_) => page));
Widget _box(List<Widget> children) => Card(
  margin: const EdgeInsets.only(bottom: 14),
  child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  ),
);
Widget _heading(String s) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 8),
  child: Text(s, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19)),
);
Widget _notice(String text) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 10),
  child: Text(text, style: const TextStyle(fontSize: 16, height: 1.48)),
);
Widget _screen(String title, List<Widget> children, {Widget? action, VoidCallback? reload, Widget? trailing}) => Scaffold(
  appBar: AppBar(
    title: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
    actions: [
      ?trailing,
      if (reload != null) IconButton(onPressed: reload, tooltip: '刷新', icon: const Icon(Icons.refresh)),
    ],
  ),
  body: SafeArea(
    child: ListView(padding: const EdgeInsets.all(16), children: children),
  ),
  bottomNavigationBar: action == null
      ? null
      : SafeArea(
          child: Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 12), child: action),
        ),
);
void _message(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));
String _stamp(Object? v) {
  final d = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
  return d == null ? '时间未知' : d.toString().substring(0, 16);
}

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
  final selected = <String, String>{};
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
      selected.removeWhere((id, _) => states[id] != 'active' || (widget.kind.deleting && id == list.state.current?.id));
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

  bool _available(BatchSummary b) => !b.countsFromCache && states[b.id] == 'active' && (!widget.kind.deleting || b.id != list.state.current?.id);
  void _select(Iterable<BatchSummary> items) {
    final next = {
      ...selected,
      for (final b in items)
        if (_available(b)) b.id: '${b.name} · ${_stamp(b.createdAt)}',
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
      final items = state.items.where((b) => states[b.id] != 'deleted' && (!deleting || b.id != state.current?.id)).toList();
      final visible = items.map((b) => b.id).toSet();
      final hidden = selected.keys.where((id) => !visible.contains(id)).length;
      return _screen(
        deleting ? '管理拍摄记录' : '选择大图预览',
        [
          _notice(deleting ? '只能删除过去的拍摄记录。相机卡原片和已复制到硬盘的照片保留。' : '只清盒子里的大图预览。小图、拍摄记录和人工标记保留。'),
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
            BatchFilterBar(
              value: state.filter,
              onChanged: (v) {
                if (busy || v == filter) return;
                filter = v;
                _load();
              },
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton(onPressed: active && items.any(_available) ? () => _select(items) : null, child: const Text('选择已加载记录')),
                TextButton(onPressed: active && selected.isNotEmpty ? () => setState(selected.clear) : null, child: const Text('清空选择')),
              ],
            ),
            if (hidden > 0)
              ExpansionTile(
                title: Text('已选 ${selected.length} 条，其中 $hidden 条不在当前列表'),
                children: [
                  for (final entry in selected.entries.where((e) => !visible.contains(e.key)))
                    ListTile(
                      title: Text(entry.value),
                      trailing: TextButton(onPressed: active ? () => setState(() => selected.remove(entry.key)) : null, child: const Text('取消选择')),
                    ),
                ],
              ),
            if (state.loading) const LinearProgressIndicator() else if (state.error != null) _notice('无法读取拍摄记录，请刷新') else if (items.isEmpty) _notice('当前没有符合条件的拍摄记录'),
            for (final b in items)
              Card(
                child: CheckboxListTile(
                  key: ValueKey('history-${b.id}'),
                  value: selected.containsKey(b.id),
                  title: Text(states[b.id] == null || states[b.id] == 'active' ? b.name : '${b.name} · ${reasonText(states[b.id])}'),
                  subtitle: Text('${b.createdAt.toLocal().toString().split(" ").first} · ${b.totalFiles} 张${exemptions.contains(b.id) ? " · 不自动清理" : ""}'),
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
        action: FilledButton(onPressed: active && selected.isNotEmpty ? _review : null, child: Text(busy ? '正在核对…' : '${deleting ? "核对删除" : "核对清理"}（${selected.length} 条记录）')),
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
  const _Confirm(this.scope, this.plan, this.names);
  final HistoryScope scope;
  final HistoryPlan plan;
  final Map<String, String> names;
  @override
  State<_Confirm> createState() => _ConfirmState();
}

class _ConfirmState extends State<_Confirm> {
  bool partial = false, exemptions = false, sending = false, invalid = false;
  String? error;
  Future<void> _submit() async {
    if (sending || invalid) return;
    setState(() => sending = true);
    final api = widget.scope.api;
    try {
      final t = await api.submit(widget.plan, partial, exemptions);
      if (mounted) await widget.scope.progress(context, t);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        invalid = true;
        error = e is ApiException && e.isTransportFailure ? '连接中断，正在核对盒子是否已受理。请从清理记录查询原任务。' : historyError(e);
        _message(context, error!);
      });
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.plan, d = p.kind.deleting;
    final actionable = p.available.isNotEmpty && p.count > 0;
    final title = !actionable
        ? (p.blocked.isNotEmpty ? '当前没有可处理的记录' : '没有需要清理的大图')
        : d
        ? '永久删除 ${p.count} 条拍摄记录？'
        : '清理 ${p.count} 张大图预览？';
    return PopScope(
      canPop: !sending,
      child: _screen(
        d ? '核对删除范围' : '核对清理范围',
        [
          _heading(title),
          if (actionable)
            _box([
              _notice(d ? '删除后，拍摄记录、识别结果、人工标记和浏览图片将不可恢复。其他手机未同步的修改不会合并到已删除记录。' : '保留列表小图、拍摄记录和人工标记。手机已有副本仍可显示。以后查看大图可能需要插回相机卡。'),
              const Text('相机卡原片和硬盘上的照片都保留。', style: TextStyle(fontWeight: FontWeight.bold)),
              if (d) _notice('照片 ${amount(p.data["photo_count"] ?? p.data["file_count"]) ?? "待核对"} 张 · 人工标记 ${amount(p.data["manual_result_count"] ?? p.data["manual_count"]) ?? "待核对"} 项'),
              _notice('预计移除 ${bytesText(p.data["estimated_allocated_bytes"])}'),
              for (final id in p.available) Text('• ${widget.names[id] ?? id}'),
            ]),
          if (p.blocked.isNotEmpty)
            _box([
              _heading('${p.blocked.length} 条记录暂不能处理'),
              for (final r in p.blocked) _notice('${widget.names[r["project_id"]] ?? r["project_id"]} · ${reasonText(r["reason"] ?? r["reason_code"])}'),
              if (p.blocked.any((r) => ['busy', 'in_use', 'project_busy', 'active_job'].contains(r['reason'] ?? r['reason_code']))) const Text('暂停任务仍可能占用照片。'),
              if (actionable) CheckboxListTile(contentPadding: EdgeInsets.zero, value: partial, onChanged: sending ? null : (v) => setState(() => partial = v == true), title: Text('仅${d ? "删除" : "处理"}可处理的 ${p.available.length} 条记录')),
            ]),
          if (actionable && p.protectedCount > 0)
            _box([_notice('涉及不自动清理名单（${p.protectedCount}）。手动清理不会更改名单。'), CheckboxListTile(value: exemptions, onChanged: sending ? null : (v) => setState(() => exemptions = v == true), title: const Text('本次也清理名单内的大图'))]),
          if (sending) _notice('正在提交，请不要重复操作'),
          if (error != null) _notice(error!),
        ],
        action: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (invalid)
              FilledButton(
                onPressed: () async {
                  await widget.scope.log(context);
                  if (mounted) Navigator.pop(context, true);
                },
                child: const Text('查看清理记录'),
              )
            else if (actionable)
              FilledButton(
                style: d ? FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error) : null,
                onPressed: !sending && p.allowed(partial, exemptions) ? _submit : null,
                child: Text(d ? '永久删除 ${p.count} 条记录' : '清理 ${p.count} 张大图预览'),
              ),
            TextButton(onPressed: sending ? null : () => Navigator.pop(context, invalid), child: const Text('返回修改')),
          ],
        ),
      ),
    );
  }
}
