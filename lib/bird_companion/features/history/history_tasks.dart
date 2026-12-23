part of 'history_pages.dart';

const _done = {'completed', 'completed_partial', 'failed', 'rejected'};
String _status(Payload data, Cleaning kind) {
  final states = rows(data['children']).map((e) => e['state']);
  return switch (data['state']) {
    'completed' => '已完成',
    'completed_partial' => '部分完成',
    'failed' => '处理失败',
    'rejected' => '盒子未受理',
    'waiting_idle' || 'waiting' => '等待盒子空闲或安全核验',
    'running' => kind.deleting ? '正在删除拍摄记录' : '正在清理预览图',
    'accepted' || 'queued' =>
      states.contains('running')
          ? (kind.deleting ? '正在删除拍摄记录' : '正在清理预览图')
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
    final result = objectOf(data['result']);
    final totals = {...data, ...result, ...objectOf(data['counts']), ...objectOf(result['counts'])};
    String name(Payload row) => (objectOf(widget.ticket['labels'])[row['project_id']] ?? row['project_name'] ?? row['name'] ?? '拍摄记录').toString();
    final children = rows(data['children']);
    final success = data['state'] == 'completed' && error == null;
    final failed = data['state'] == 'failed' || data['state'] == 'rejected';
    final count = success && kind.deleting ? completedRecords(widget.ticket, data).length : children.where((c) => c['state'] == 'completed').length;
    final selected = (widget.ticket['selected'] as List?)?.length;
    final accepted = (widget.ticket['ids'] as List?)?.length;
    final removed = amount(totals['removed']);
    final bytes = amount(totals['unlinked_allocated_bytes']);
    final singleName = success && children.length == 1
        ? name(children.single)
        : success && children.isEmpty && accepted == 1
        ? name({'project_id': (widget.ticket['ids'] as List).single})
        : null;
    final showProgress = children.isNotEmpty && !success;
    final reasons = objectOf(totals['reason_counts']);
    final stateLabel = error != null ? '暂时无法更新进度' : _status(data, kind);
    return _screen(
      kind.deleting ? (settled ? '删除结果' : '删除进度') : (settled ? '清理结果' : '清理进度'),
      [
        _box([
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              children: [
                Icon(
                  success
                      ? Icons.check_circle_rounded
                      : failed
                      ? Icons.error_outline
                      : Icons.schedule,
                  size: 48,
                  color: success
                      ? AppColors.forestPrimary
                      : failed
                      ? _red
                      : _ochre,
                ),
                const SizedBox(height: 12),
                Text(
                  success && kind.deleting && count > 0
                      ? '已删除 $count 条拍摄记录'
                      : success && !kind.deleting && removed != null
                      ? '已清理 $removed 张预览图'
                      : stateLabel,
                  textAlign: TextAlign.center,
                  style: SettingsTypography.title.copyWith(fontSize: 24),
                ),
                if (singleName != null) _notice(singleName.toString()),
                if (settled && !kind.deleting && bytes != null && bytes > 0) _notice('已移除${bytesText(bytes)}'),
                if (selected != null && accepted != null && selected > accepted) _notice('已选 $selected 条，跳过 ${selected - accepted} 条'),
              ],
            ),
          ),
          if (error != null) _notice(error!) else if (!settled) const LinearProgressIndicator(),
          if (!settled) _notice('返回不会中断任务。可在「清理记录」继续查看。'),
          if (data['reason'] != null || data['waiting_reason'] != null) _notice(reasonText(data['reason'] ?? data['waiting_reason'])),
          if (showProgress)
            ExpansionTile(
              initiallyExpanded: true,
              title: Text('已完成 $count / ${children.length} 条记录', style: SettingsTypography.item),
              children: [
                for (final r in children) Align(alignment: Alignment.centerLeft, child: _notice('${name(r)} · ${reasonText(r["waiting_reason"] ?? r["reason"] ?? r["phase"] ?? r["state"])}')),
              ],
            ),
          if (!kind.deleting && settled && !success && removed != null) _heading('本次清理 $removed 张预览图'),
          for (final e in reasons.entries) _notice('${reasonText(e.key)} · ${amount(e.value) ?? "未知"}'),
        ]),
        ExpansionTile(
          key: ValueKey((settled, success)),
          title: const Text('任务详情', style: SettingsTypography.item),
          initiallyExpanded: settled && !success,
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (success && singleName == null)
              for (final r in children) _notice('${name(r)} · ${reasonText(r["state"])}'),
            if (!kind.deleting && settled)
              for (final e in const {'already_absent': '清理前已不存在', 'skipped': '已跳过', 'failed': '失败', 'remaining': '剩余'}.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.value, style: SettingsTypography.body),
                  trailing: Text('${amount(totals[e.key]) ?? "未知"} 张', style: SettingsTypography.body),
                ),
            SelectableText('任务编号 $id'),
          ],
        ),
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
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(vertical: 6),
        leading: Icon(k == Cleaning.records ? Icons.inventory_2_outlined : Icons.photo_outlined, color: AppColors.forestPrimary),
        title: Text(k == Cleaning.previews ? '清理预览图' : k?.title ?? '维护任务', style: SettingsTypography.item),
        subtitle: Text('${_stamp(d["created_at"])} · ${k == null ? "状态待核对" : _status(d, k)}', style: SettingsTypography.caption),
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
    if (error == null && !busy && tasks.isEmpty && last?['step'] != 'task' && last?['step'] != 'confirm') _impact(Icons.history, '还没有清理记录', ''),
    if (cursor != null) TextButton(onPressed: busy ? null : () => _load(more: true), child: const Text('查看更多')),
  ], reload: _load);
}
