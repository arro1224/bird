import 'dart:async';
import 'dart:convert';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_card.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/features/batches/presentation/batch_list_cubit.dart';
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
const _red = Color(0xffa33628);
const _ochre = Color(0xff805208);
const _body = TextStyle(fontSize: 16, height: 1.45, color: AppColors.ink);
Widget _box(List<Widget> children) => BirdSettingsCard(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.symmetric(vertical: 8),
  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
);
Widget _heading(String s) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: Text(s, style: _body.copyWith(fontSize: 20, fontWeight: FontWeight.w800, height: 1.3)),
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
              style: _body.copyWith(color: tone, fontWeight: FontWeight.w800),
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
            minimumSize: const Size(0, 52),
            backgroundColor: AppColors.forestPrimary,
            foregroundColor: Colors.white,
            textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        expansionTileTheme: const ExpansionTileThemeData(shape: Border(), collapsedShape: Border(), tilePadding: EdgeInsets.zero),
      ),
      child: BirdSettingsScaffold(
        title: title,
        titleFontSize: large ? 19 : 22,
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
  final url = batch.cover?.thumbnailUri?.toString();
  const empty = ColoredBox(
    color: AppColors.brandLight,
    child: Icon(Icons.photo_library_outlined, color: AppColors.forestPrimary),
  );
  return ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: SizedBox(
      width: width,
      height: width * .75,
      child: url == null || url.isEmpty ? empty : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, placeholder: (_, _) => empty, errorWidget: (_, _, _) => empty),
    ),
  );
}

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
      final items = state.items.where((b) => states[b.id] != 'deleted' && (!deleting || b.id != state.current?.id)).toList();
      final visible = items.map((b) => b.id).toSet();
      final hidden = selected.keys.where((id) => !visible.contains(id)).length;
      return _screen(
        deleting ? '管理拍摄记录' : '选择大图预览',
        [
          _notice(deleting ? '按整条记录删除，不动相机卡原片和硬盘照片。' : '只清理盒子里的大图，保留小图、记录和标记。'),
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
                        style: TextButton.styleFrom(foregroundColor: state.filter == tab.key ? AppColors.forestPrimary : AppColors.mutedInk),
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
                TextButton(onPressed: active && items.any(_available) ? () => _select(items) : null, child: Text(state.hasMore ? '选中已显示的 ${items.where(_available).length} 条' : '全选（${items.where(_available).length}）')),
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
                  title: Text(states[b.id] == null || states[b.id] == 'active' ? b.name : '${b.name} · ${reasonText(states[b.id])}', style: _body.copyWith(fontSize: 17, fontWeight: FontWeight.bold)),
                  subtitle: Wrap(
                    spacing: 10,
                    children: [
                      Text(_stamp(b.createdAt), style: _body.copyWith(fontSize: 14, color: AppColors.mutedInk)),
                      Text('${b.totalFiles} 张', style: _body.copyWith(fontSize: 15, color: AppColors.mutedInk)),
                      if (exemptions.contains(b.id))
                        Text(
                          '不自动清理',
                          style: _body.copyWith(fontSize: 15, color: AppColors.forestPrimary, fontWeight: FontWeight.bold),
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
              child: Text('已选 ${selected.length} 条', style: _body.copyWith(fontWeight: FontWeight.w700)),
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
  String label(String id) {
    final b = records[id];
    return b == null ? id : '${b.name} · ${_stamp(b.createdAt)}';
  }

  @override
  State<_Confirm> createState() => _ConfirmState();
}

class _ConfirmState extends State<_Confirm> {
  bool partial = false, exemptions = false, sending = false, invalid = false;
  String? error;
  Widget _record(String id) {
    final b = widget.records[id];
    if (b == null) return _notice(id);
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
                Text(b.name, style: _body.copyWith(fontSize: 17, fontWeight: FontWeight.w700)),
                Text(_stamp(b.createdAt), style: _body.copyWith(color: AppColors.mutedInk, fontSize: 15)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _effect(String label, String description, Color tone) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: _body.copyWith(color: tone, fontWeight: FontWeight.bold),
        ),
        const SizedBox(width: 16),
        Expanded(child: Text(description, style: _body)),
      ],
    ),
  );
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
          if (actionable || p.blocked.isNotEmpty)
            _heading(title)
          else
            _box([
              _impact(Icons.check_circle_outline, title, '所选记录没有可清理的大图。小图、拍摄记录和标记仍可查看。'),
              for (final id in p.ids) _record(id),
            ]),
          if (actionable) ...[
            if (p.blocked.isNotEmpty) _notice('已选 ${p.ids.length} 条 · 可处理 ${p.available.length} 条 · 跳过 ${p.blocked.length} 条'),
            if (p.available.length == 1)
              _record(p.available.single)
            else
              ExpansionTile(
                title: Text('查看将处理的 ${p.available.length} 条记录', style: _body),
                children: [for (final id in p.available) _record(id)],
              ),
            const Divider(height: 20, color: AppColors.divider),
            if (d) _effect('会删除', '${p.data["photo_count"] ?? p.data["file_count"]} 张照片的拍摄记录、识别结果、浏览图片和 ${p.data["manual_result_count"] ?? p.data["manual_count"]} 项人工标记。', _red) else _effect('只清理', '盒子里的大图预览。以后看大图可能需要插回相机卡。', _ochre),
            _effect('会保留', d ? '相机卡原片、硬盘上的照片和复制摘要。' : '小图、拍摄记录、人工标记、相机卡原片和已复制的照片。手机里的副本仍可查看。', AppColors.forestPrimary),
            if ((amount(p.data['estimated_allocated_bytes']) ?? 0) > 0) _effect('可腾出', bytesText(p.data['estimated_allocated_bytes']), AppColors.forestPrimary),
            const Divider(height: 20, color: AppColors.divider),
            if (d) ...[
              Text(
                '删除后无法恢复',
                style: _body.copyWith(color: _red, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text('其他手机未上传的修改也无法合并。', style: _body),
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
                children: [for (final r in p.blocked) _impact(Icons.pause_circle_outline, widget.label(r['project_id']), reasonText(r['reason'] ?? r['reason_code']), tone: _ochre)],
              ),
              if (actionable)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: partial,
                  onChanged: sending || invalid ? null : (v) => setState(() => partial = v == true),
                  title: Text(d ? '只删除可处理的 ${p.available.length} 条记录' : '只清理可处理的 ${p.available.length} 条记录中的大图', style: _body),
                ),
            ]),
          if (actionable && p.protectedCount > 0)
            _box([
              _impact(Icons.shield_outlined, '本次涉及不自动清理名单', '手动清理后，名单设置保持不变。', tone: _ochre),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: exemptions,
                onChanged: sending || invalid ? null : (v) => setState(() => exemptions = v == true),
                title: const Text('本次也清理名单内的大图', style: _body),
              ),
            ]),
          if (sending) _notice('正在提交，请不要重复操作'),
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
                        ? '永久删除 ${p.count} 条记录'
                        : '清理 ${p.count} 张大图预览',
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
