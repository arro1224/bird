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
      try {
        stats = await api.call('storage');
      } on ApiException catch (e) {
        if (e.code != 'cache_budget_busy') rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 750));
        if (!mounted || !api.connected()) rethrow;
        stats = await api.call('storage');
      }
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
    final days = amount(policy?['age_days']);
    final schedule = !enabled || policy == null
        ? '暂不可用'
        : policy!['age_enabled'] != true
        ? '关闭'
        : days != null
        ? '$days 天'
        : '开启';
    final free = amount(disk['available_bytes'] ?? disk['free_bytes']);
    final total = amount(disk['total_bytes']);
    final when = _stamp(stats?['collected_at']);
    String capacity(int size) => bytesText(size).replaceFirst('约 ', '').replaceFirst('.0 ', ' ');
    final usage = free != null && total != null && total > 0 && free >= 0 && free <= total ? (total - free) / total : null;
    Widget summary(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 10,
        children: [
          Text(label, style: _body),
          Text(value, style: _body.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
    Widget link(IconData icon, String label, VoidCallback? tap, {String? value}) => ListTile(
      contentPadding: EdgeInsets.zero,
      minLeadingWidth: 20,
      horizontalTitleGap: 12,
      leading: Icon(icon, color: AppColors.forestPrimary, size: 23),
      title: Text(label, style: SettingsTypography.item),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value != null) Text(value, style: SettingsTypography.caption),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: tap,
      enabled: tap != null,
    );
    return _screen('盒子存储与清理', [
      if (busy) const LinearProgressIndicator(),
      if (error != null) _impact(Icons.info_outline, '暂时无法更新', error!, tone: _ochre),
      if (stats != null)
        _box([
          Row(
            children: [
              if (usage != null) ...[
                SizedBox.square(
                  dimension: 96,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: CircularProgressIndicator(value: usage, strokeWidth: 8, color: AppColors.forestPrimary, backgroundColor: AppColors.mist, semanticsLabel: '盒子已用空间'),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(9),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${(usage * 100).round()}%', style: SettingsTypography.title.copyWith(fontSize: 24)),
                              const Text('已用', style: TextStyle(color: SettingsTypography.secondary, fontSize: 17)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$name · ${api.connected() ? "已连接" : "未连接"}', style: _body.copyWith(fontSize: 17)),
                    Text(free == null ? '可用空间未知' : '可用 ${capacity(free)}', style: SettingsTypography.title.copyWith(fontSize: 26, height: 1.6)),
                    if (total != null) Text('共 ${capacity(total)}', style: SettingsTypography.caption),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!enabled) Text('上次统计 $when', style: SettingsTypography.caption),
          ExpansionTile(
            title: const Text('空间明细', style: SettingsTypography.item),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              summary('放大预览图', size('preview')),
              summary('相册缩略图', size('thumbnail')),
              if (partial) _notice('仅统计盒子已登记的预览图和缩略图，不含原片和其他文件。'),
              for (final k in ['preview', 'thumbnail'])
                if ((amount(objectOf(cache[k])['unknown_entries']) ?? 0) > 0) _notice('${k == "preview" ? "预览图" : "缩略图"}有 ${objectOf(cache[k])["unknown_entries"]} 项大小未知'),
              if (enabled)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('更新于 $when', style: SettingsTypography.caption),
                ),
            ],
          ),
        ]),
      FilledButton(onPressed: enabled ? () => _go(_Select(scope, Cleaning.previews, null)) : null, child: const Text('选择要清理的放大预览图')),
      _notice('相册缩略图、拍摄记录和标记都会保留。'),
      const Divider(height: 20, color: AppColors.divider),
      BirdSettingsCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            link(Icons.update, '定期清理预览图', !enabled || policy == null ? null : () => _go(_Policy(scope, policy!)), value: schedule),
            const Divider(height: 1),
            link(Icons.shield_outlined, '保护预览图免于自动清理', enabled ? () => _go(_Protections(scope)) : null),
            const Divider(height: 1),
            link(Icons.history, '清理记录', () => _go(_HistoryLog(scope))),
            const Divider(height: 1),
            link(Icons.receipt_long_outlined, '已删记录的复制摘要', enabled ? () => _go(_Archive(scope)) : null),
          ],
        ),
      ),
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
          title: Text(enabled ? '自动清理 $days 天未看的预览图？' : '关闭定期清理？'),
          content: Text(enabled ? '当前符合条件的预览图有 $count 张（${bytesText(plan["estimated_allocated_bytes"])}）。' : '空间不足时，未保护的预览图可能被清理。'),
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
  Widget build(BuildContext context) => _screen('定期清理预览图', [
    _box([
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('自动清理', style: SettingsTypography.item),
        value: enabled,
        onChanged: busy ? null : (v) => setState(() => enabled = v),
      ),
    ]),
    if (enabled) _notice('清理期限（从上次放大查看算起）'),
    if (enabled)
      Wrap(
        spacing: 7,
        runSpacing: 5,
        children: [
          for (final d in [30, 90, 180, 365])
            ChoiceChip(
              label: Text('$d 天', style: const TextStyle(fontSize: 17)),
              labelPadding: const EdgeInsets.symmetric(horizontal: 5),
              selected: d == days,
              onSelected: busy ? null : (_) => setState(() => days = d),
            ),
        ],
      ),
    const SizedBox(height: 12),
    _impact(Icons.info_outline, '空间不足时，未保护的预览图可能被清理。', '', tone: _ochre),
  ], action: FilledButton(onPressed: busy ? null : _save, child: const Text('核对设置')));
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
    builder: (c, s) => _screen('保护预览图', [
      _notice('开启后，自动清理会跳过这次拍摄。'),
      if (!busy && protected != null && s.items.isEmpty && s.error == null && error == null) _notice('还没有拍摄记录。'),
      if (error != null)
        _notice(error!)
      else if (s.error != null)
        _notice('无法读取记录，请刷新')
      else if (protected != null) ...[
        for (final item in s.items)
          SwitchListTile(
            secondary: _batchCover(item, width: MediaQuery.sizeOf(c).width < 360 ? 54 : 74),
            contentPadding: EdgeInsets.zero,
            title: Text(item.name, style: SettingsTypography.item),
            subtitle: Text('${item.takenAt} · ${item.photoSummary}', style: SettingsTypography.caption),
            value: protected!.contains(item.id),
            onChanged: busy ? null : (v) => _toggle(item, v),
          ),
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
          title: const Text('复制摘要'),
          content: Text(copyReceiptSummary(r)),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('关闭'))],
        ),
      );
    } catch (e) {
      if (mounted) _message(context, historyError(e));
    }
  }

  @override
  Widget build(BuildContext context) => _screen('已删记录的复制摘要', [
    if (busy) const LinearProgressIndicator(),
    if (error != null) _notice(error!) else if (index == 'building') _notice('部分历史摘要正在整理') else if (index == 'needs_repair') _notice('部分摘要需要核查') else if (!busy && items.isEmpty) _notice('暂未查到复制摘要'),
    for (final row in items.values)
      ListTile(
        title: Text(row['kind'] == 'follow_session' ? '跟随复制' : '普通复制', style: SettingsTypography.item),
        subtitle: Text(_stamp(row['created_at']), style: SettingsTypography.caption),
        onTap: () => _details(row),
      ),
    if (cursor != null) TextButton(onPressed: busy ? null : () => _load(more: true), child: const Text('查看更多')),
  ], reload: _load);
}
