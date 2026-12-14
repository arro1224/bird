part of 'history_pages.dart';

const _done = {'completed', 'completed_partial', 'failed', 'rejected'};
String _status(Payload data, Cleaning kind) {
  final states = rows(data['children']).map((e) => e['state']);
  return switch (data['state']) {
    'completed' => kind.deleting ? '拍摄记录已删除' : '大图预览已清理',
    'completed_partial' => '部分完成',
    'failed' => '处理失败',
    'rejected' => '盒子未受理',
    'waiting_idle' || 'waiting' => '等待盒子空闲或安全核验',
    'running' => kind.deleting ? '正在删除拍摄记录' : '正在清理大图',
    'accepted' || 'queued' =>
      states.contains('running')
          ? '正在删除拍摄记录'
          : states.contains('waiting')
          ? '等待盒子核验'
          : '已受理，盒子将继续处理',
    _ => '正在核对任务状态',
  };
}

class _Progress extends StatefulWidget {
  const _Progress(this.scope, this.ticket);
  final HistoryScope scope;
  final Payload ticket;
  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> with WidgetsBindingObserver {
  late final id = widget.ticket['task'] as String;
  late final kind = Cleaning.values.byName(widget.ticket['kind']);
  Timer? timer;
  Payload data = {};
  bool busy = false, foreground = true, settled = false;
  String? error;
  int delay = 2;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _poll();
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      timer?.cancel();
    } else {
      _poll();
    }
  }

  Future<void> _poll() async {
    if (busy || settled || !mounted) return;
    timer?.cancel();
    busy = true;
    final scope = widget.scope;
    try {
      final result = await scope.api.call('tasks/${segment(id)}');
      if (kind.taskId(result) != id || result['state'] is! String) throw const FormatException();
      final terminal = _done.contains(result['state']);
      if (terminal) {
        await scope.refresh(widget.ticket, result);
        await scope.api.finish(id);
      }
      data = result;
      error = null;
      settled = terminal;
      delay = 2;
    } catch (e) {
      error = historyError(e);
      delay = (delay * 2).clamp(2, 30);
    } finally {
      busy = false;
      if (mounted) {
        setState(() {});
        if (foreground && !settled) timer = Timer(Duration(seconds: delay), _poll);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final totals = {...data, ...objectOf(data['result'])};
    final children = rows(data['children']);
    return _screen(
      '清理进度',
      [
        _heading(kind.title),
        _box([
          _heading(error != null ? '连接后更新进度' : _status(data, kind)),
          if (error != null) _notice(error!) else if (!settled) const LinearProgressIndicator(),
          if (!settled) _notice('返回不会取消任务，可从「清理记录」继续查看。'),
          if (data['reason'] != null || data['waiting_reason'] != null) _notice(reasonText(data['reason'] ?? data['waiting_reason'])),
          if (children.isNotEmpty) _notice('已完成 ${children.where((c) => c["state"] == "completed").length} / ${children.length} 条'),
          for (final r in children) _notice('${r["name"] ?? r["project_name"] ?? r["project_id"]} · ${reasonText(r["waiting_reason"] ?? r["phase"] ?? r["state"])}'),
          if (!kind.deleting && settled) ...[
            for (final e in const {'removed': '本次清理', 'already_absent': '原本就没有', 'skipped': '已跳过', 'failed': '失败', 'remaining': '剩余'}.entries)
              ListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(e.value), trailing: Text('${amount(totals[e.key]) ?? "未知"} 张')),
            _notice('本次移除 ${bytesText(totals["unlinked_allocated_bytes"])}，实际可用空间以盒子统计为准。'),
          ],
          for (final e in objectOf(totals['reason_counts']).entries) _notice('${reasonText(e.key)} · ${amount(e.value) ?? "未知"}'),
        ]),
        _notice(kind.deleting ? '相机卡原片和硬盘照片保留。' : '列表小图、拍摄记录和标记保留。'),
        SelectableText('任务编号 $id'),
      ],
      reload: settled ? null : _poll,
      action: FilledButton(onPressed: () => Navigator.pop(context), child: Text(settled ? '完成' : '返回，稍后查看')),
    );
  }
}

class _HistoryLog extends StatefulWidget {
  const _HistoryLog(this.scope);
  final HistoryScope scope;
  @override
  State<_HistoryLog> createState() => _HistoryLogState();
}

class _HistoryLogState extends State<_HistoryLog> {
  late final scope = widget.scope;
  Payload? last;
  final tasks = <String, Payload>{};
  bool busy = false;
  String? error, cursor;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      last = await scope.api.pending();
      final r = await scope.api.call('tasks', query: {'page_size': 30, if (more && cursor != null) 'cursor': cursor});
      if (!more) tasks.clear();
      if ((r['items'] ?? r['tasks']) is! List) throw const FormatException();
      for (final item in rows(r['items'] ?? r['tasks'])) {
        final id = validId(item['group_id'] ?? item['task_id']);
        if (id != null) tasks[id] = item;
      }
      cursor = r['next_cursor'] as String?;
    } catch (e) {
      error = historyError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _resume({bool resend = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final t = await scope.api.recover(resend: resend);
      if (mounted) await scope.progress(context, t);
    } catch (e) {
      if (mounted) _message(context, historyError(e));
    } finally {
      busy = false;
      if (mounted) await _load();
    }
  }

  Widget _tile(String id, Payload d) {
    final name = (d['kind'] ?? d['type'] ?? d['operation'] ?? '').toString();
    final k = name.contains('preview')
        ? Cleaning.previews
        : name.contains('delet') || d['group_id'] != null
        ? Cleaning.records
        : null;
    return Card(
      child: ListTile(
        title: Text(k?.title ?? '维护任务'),
        subtitle: Text('${_stamp(d["created_at"])}\n${k == null ? "状态待核对" : _status(d, k)}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: k == null
            ? null
            : () async {
                await scope.progress(context, {'kind': k.name, 'task': id, 'ids': d['project_ids'] ?? []});
                if (mounted) await _load();
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _screen('清理记录', [
    if (busy) const LinearProgressIndicator(),
    if (last?['step'] == 'confirm' || last?['step'] == 'task')
      _box([
        _heading(last?['step'] == 'task' ? '上次清理' : '正在核对盒子是否已受理'),
        FilledButton(onPressed: busy ? null : _resume, child: const Text('查询原任务')),
        if (last?['step'] == 'confirm') TextButton(onPressed: busy ? null : () => _resume(resend: true), child: const Text('未受理时重试原确认')),
      ]),
    if (error != null) _notice(error!),
    for (final e in tasks.entries)
      if (e.key != last?['task']) _tile(e.key, e.value),
    if (error == null && !busy && tasks.isEmpty && last?['step'] != 'task' && last?['step'] != 'confirm') _notice('暂无清理记录'),
    if (cursor != null) TextButton(onPressed: busy ? null : () => _load(more: true), child: const Text('查看更多')),
  ], reload: _load);
}
