part of 'history_pages.dart';

Future<Set<String>> _protected(HistoryApi api) async {
  final ids = <String>{}, seen = <String>{};
  String? cursor;
  do {
    final page = await api.call('protections', query: {'page_size': 30, 'cursor': ?cursor});
    final items = page['items'] ?? page['protections'];
    if (items is! List) throw const FormatException();
    for (final r in rows(items)) {
      if (r['exempt'] != false) ids.add(validId(r['project_id']) ?? (throw const FormatException()));
    }
    cursor = page['next_cursor'] as String?;
    if (cursor != null && !seen.add(cursor)) throw const FormatException();
  } while (cursor != null);
  return ids;
}

class _Storage extends StatefulWidget {
  const _Storage(this.scope);
  final HistoryScope scope;
  @override
  State<_Storage> createState() => _StorageState();
}

class _StorageState extends State<_Storage> {
  late final scope = widget.scope;
  late final api = scope.api;
  late final key = 'history:stats:${Uri.encodeComponent(api.device)}';
  late final name = scope.deps.deviceSessionCubit.state.device?.name ?? '盒子';
  Payload? stats, policy;
  bool busy = false, ready = false;
  String? error;
  StreamSubscription<dynamic>? changes;
  @override
  void initState() {
    super.initState();
    final cached = scope.deps.cache.read<String>(key);
    if (cached != null) {
      try {
        stats = objectOf(jsonDecode(cached));
      } on FormatException {
        stats = null;
      }
    }
    changes = scope.deps.deviceSessionCubit.stream.listen((_) {
      if (!mounted) return;
      if (!api.connected()) {
        setState(() {
          ready = false;
          error = '未连接原盒子，以下为上次统计';
        });
      } else if (!ready && !busy) {
        _load();
      }
    });
    _load();
  }

  @override
  void dispose() {
    changes?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (busy) return;
    setState(() {
      busy = true;
      ready = false;
      error = null;
    });
    try {
      await api.ready();
      stats = await api.call('storage');
      await scope.deps.cache.write(key, jsonEncode(stats));
      try {
        policy = await api.call('policy');
      } catch (_) {
        policy = null;
      }
      api.check();
      ready = true;
    } catch (e) {
      error = historyError(e);
    } finally {
      busy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _go(Widget page) async {
    await _push(context, page);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final disk = objectOf(stats?['internal_disk']), cache = objectOf(stats?['cache']);
    final partial = stats?['scan_state'] == 'partial' || cache['scan_state'] == 'partial';
    String size(String k) {
      final node = objectOf(cache[k]);
      return '${amount(node["count"]) ?? "未知"} 张 · ${bytesText(node["allocated_bytes"])}';
    }

    final enabled = ready && api.connected();
    return _screen('盒子存储与清理', [
      _heading('$name · ${api.connected() ? "已连接" : "未连接"}'),
      if (busy) const LinearProgressIndicator(),
      if (error != null) _notice(error!),
      if (stats != null)
        _box([
          _notice('${enabled ? "统计" : "上次统计"}时间　${_stamp(stats?["collected_at"])}'),
          Text('盒子总容量　${bytesText(disk["total_bytes"])}'),
          _heading('可用 ${bytesText(disk["available_bytes"] ?? disk["free_bytes"])}'),
          _notice('大图预览　${size("preview")}\n列表小图　${size("thumbnail")}'),
          if (partial) _notice('图片统计范围有限，部分项目暂不可统计。'),
        ]),
      _notice('只清盒子里的大图。拍摄记录、小图和人工标记保留。以后查看大图可能需要插回相机卡。'),
      FilledButton(onPressed: enabled ? () => _go(_Select(scope, Cleaning.previews, null)) : null, child: const Text('释放大图预览空间')),
      ListTile(
        title: const Text('自动清理大图预览'),
        subtitle: Text(
          !enabled || policy == null
              ? '暂不可用'
              : policy!['age_enabled'] == true
              ? '${policy!["age_days"]} 天'
              : '按时间清理已关闭',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: !enabled || policy == null ? null : () => _go(_Policy(scope, policy!)),
      ),
      ListTile(title: const Text('不自动清理的大图'), subtitle: const Text('按拍摄记录选择需要保护的大图'), trailing: const Icon(Icons.chevron_right), onTap: enabled ? () => _go(_Protections(scope)) : null),
      ListTile(title: const Text('清理记录'), trailing: const Icon(Icons.history), onTap: () => _go(_HistoryLog(scope))),
      ListTile(title: const Text('已删记录的复制摘要'), subtitle: const Text('仅供查看，不会重新复制'), onTap: enabled ? () => _go(_Archive(scope)) : null),
    ], reload: busy ? null : _load);
  }
}

class _Policy extends StatefulWidget {
  const _Policy(this.scope, this.policy);
  final HistoryScope scope;
  final Payload policy;
  @override
  State<_Policy> createState() => _PolicyState();
}

class _PolicyState extends State<_Policy> {
  late bool enabled = widget.policy['age_enabled'] == true;
  late int days = enabled ? amount(widget.policy['age_days']) ?? 90 : 90;
  bool busy = false;
  Future<void> _save() async {
    if (busy) return;
    setState(() => busy = true);
    final api = widget.scope.api;
    try {
      final version = amount(widget.policy['version']) ?? (throw const FormatException());
      final plan = await api.call('policy/plans', body: {'expected_version': version, 'age_enabled': enabled, 'age_days': days});
      if (!mounted) return;
      final count = amount(plan['candidate_preview_count']) ?? (throw const FormatException());
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(enabled ? '设置 $days 天自动清理？' : '关闭按时间清理？'),
          content: Text('本次可能涉及 $count 张大图预览，${bytesText(plan["estimated_allocated_bytes"])}。小图、记录、人工标记和原片都保留。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('确认设置')),
          ],
        ),
      );
      if (yes != true || !mounted) return;
      final token = plan['confirmation_token'];
      if (token is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(token)) throw const FormatException();
      await api.call('policy/plans/${segment(plan["plan_id"])}/confirm', body: {'confirmation_token': token});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        _message(context, historyError(e));
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _screen('自动清理大图预览', [
    SwitchListTile(title: const Text('按时间清理'), value: enabled, onChanged: busy ? null : (v) => setState(() => enabled = v)),
    if (enabled)
      Wrap(
        spacing: 10,
        children: [
          for (final d in [30, 90, 180, 365]) ChoiceChip(label: Text('$d 天'), selected: d == days, onSelected: busy ? null : (_) => setState(() => days = d)),
        ],
      ),
    _notice('从每张大图上次实际查看时算起。只翻看相册小图不算。盒子开机空闲时检查。'),
    _notice('关闭按时间清理，不会关闭空间不足时的保护。未设置不自动清理的大图可能提前回收。'),
  ], action: FilledButton(onPressed: busy ? null : _save, child: const Text('核对影响范围')));
}

class _Protections extends StatefulWidget {
  const _Protections(this.scope);
  final HistoryScope scope;
  @override
  State<_Protections> createState() => _ProtectionsState();
}

class _ProtectionsState extends State<_Protections> {
  late final list = BatchListCubit(widget.scope.deps.batchRepository);
  Set<String>? protected;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    list.close();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      protected = await _protected(widget.scope.api);
      if (mounted) await list.load();
    } catch (e) {
      error = historyError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(BatchSummary item, bool next) async {
    setState(() => busy = true);
    final path = 'projects/${segment(item.id)}/protection', api = widget.scope.api;
    try {
      final old = await api.call(path);
      if (old['exempt'] != !next) throw const HistoryNotice('另一台手机已更改设置，请刷新后核对');
      await api.call(path, put: true, body: {'expected_version': amount(old['version']) ?? (throw const FormatException()), 'exempt': next});
      if (next) {
        protected!.add(item.id);
      } else {
        protected!.remove(item.id);
      }
    } catch (e) {
      if (mounted) {
        _message(context, historyError(e));
        await _refresh();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<BatchListCubit, BatchListState>(
    bloc: list,
    builder: (c, s) => _screen('不自动清理的大图', [
      _notice('打开开关可防止自动清理。不会恢复已清理的大图，不影响手动清理或永久删除。'),
      if (error != null)
        _notice(error!)
      else if (s.error != null)
        _notice('无法读取记录，请刷新')
      else if (protected != null) ...[
        for (final item in s.items) SwitchListTile(title: Text(item.name), subtitle: Text(protected!.contains(item.id) ? '已保护' : '允许自动清理'), value: protected!.contains(item.id), onChanged: busy ? null : (v) => _toggle(item, v)),
        if (s.hasMore) TextButton(onPressed: busy ? null : list.loadMore, child: const Text('加载更多记录')),
      ],
      if (busy) const LinearProgressIndicator(),
    ], reload: busy ? null : _refresh),
  );
}

class _Archive extends StatefulWidget {
  const _Archive(this.scope);
  final HistoryScope scope;
  @override
  State<_Archive> createState() => _ArchiveState();
}

class _ArchiveState extends State<_Archive> {
  String? cursor, error, index;
  final items = <String, Payload>{};
  bool busy = false;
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
      final page = await widget.scope.api.call('archived-copy-history', query: {'page_size': 30, if (more) 'cursor': cursor});
      if (!more) items.clear();
      index = page['index_state'] as String?;
      cursor = page['next_cursor'] as String?;
      if (page['items'] is! List) throw const FormatException();
      for (final row in rows(page['items'])) {
        items['${row["kind"]}/${row["source_id"] ?? row["history_key"]}'] = row;
      }
    } catch (e) {
      error = historyError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _details(Payload row) async {
    try {
      final r = await widget.scope.api.call('archived-copy-history/${segment(row["history_key"])}');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('仅保留复制摘要'),
          content: Text('原拍摄记录已删除。\n已复制 ${amount(r["copied_count"] ?? r["success_count"]) ?? "未知"} 个文件\n${r["verified"] == true ? "凭证已验证" : "凭证状态待核对"}'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('关闭'))],
        ),
      );
    } catch (e) {
      if (mounted) _message(context, historyError(e));
    }
  }

  @override
  Widget build(BuildContext context) => _screen('复制摘要', [
    if (busy) const LinearProgressIndicator(),
    if (error != null) _notice(error!) else if (index == 'building') _notice('部分历史摘要正在整理') else if (index == 'needs_repair') _notice('部分摘要需要核查') else if (!busy && items.isEmpty) _notice('暂未查到复制摘要'),
    for (final row in items.values) ListTile(title: Text(row['kind'] == 'follow_session' ? '跟随复制' : '普通复制'), subtitle: Text('原拍摄记录已删除 · ${_stamp(row["created_at"])}'), onTap: () => _details(row)),
    if (cursor != null) TextButton(onPressed: busy ? null : () => _load(more: true), child: const Text('查看更多')),
  ], reload: _load);
}
