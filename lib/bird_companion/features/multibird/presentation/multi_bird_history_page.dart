import 'dart:async';
import 'package:flutter/material.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import '../domain/multi_bird_actions.dart';
import '../domain/multi_bird_models.dart';

class MultiBirdHistoryPageView extends StatefulWidget {
  const MultiBirdHistoryPageView({super.key, required this.actions, required this.deviceId, required this.projectId, required this.fileId, this.isCurrent, this.devices});
  final MultiBirdActions actions;
  final String deviceId, projectId, fileId;
  final bool Function()? isCurrent;
  final Stream<String?>? devices;
  @override
  State<MultiBirdHistoryPageView> createState() => _MultiBirdHistoryPageViewState();
}

class _MultiBirdHistoryPageViewState extends State<MultiBirdHistoryPageView> {
  final _items = <MultiBirdHistoryEvent>[];
  StreamSubscription<String?>? _devices;
  bool _busy = false, _more = true, _invalidated = false;
  int _after = 0, _generation = 0;
  int? _through;
  Object? _error;
  @override
  void initState() {
    super.initState();
    _devices = widget.devices?.listen((device) {
      if (device != widget.deviceId && mounted) {
        setState(() {
          _invalidated = true;
          _generation++;
          _busy = false;
          _items.clear();
        });
      }
    });
    unawaited(_load());
  }

  Future<void> _load({bool reset = false}) async {
    if (_busy || _invalidated) return;
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
      if (reset) {
        _items.clear();
        _after = 0;
        _through = null;
        _more = true;
      }
    });
    try {
      final page = await widget.actions.history(widget.projectId, widget.fileId, after: _after, through: _through);
      if (!mounted || generation != _generation) return;
      if (widget.isCurrent?.call() == false) {
        setState(() {
          _invalidated = true;
          _items.clear();
        });
        return;
      }
      final ids = _items.map((e) => e.eventId).toSet(), ops = _items.map((e) => e.operationId).toSet();
      if (page.deviceId != widget.deviceId ||
          page.projectId != widget.projectId ||
          page.fileId != widget.fileId ||
          _through != null && page.through != _through ||
          page.items.any((e) => e.sequence <= _after || !ids.add(e.eventId) || !ops.add(e.operationId))) {
        throw const ProtocolCompatibilityException('history', '历史分页窗口或事件重复');
      }
      setState(() {
        _items.addAll(page.items);
        _through = page.through;
        _after = page.next;
        _more = page.hasMore;
      });
    } catch (error) {
      if (mounted && generation == _generation) setState(() => _error = error);
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _generation++;
    unawaited(_devices?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.paper,
    appBar: AppBar(title: const Text('逐鸟修改记录')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('这张照片的逐鸟历史，按修改时的目标编号和识别版本展示。', style: TextStyle(color: AppColors.inkMuted)),
          if (_invalidated) const Padding(padding: EdgeInsets.all(16), child: Text('连接已变化，请返回照片重新打开记录。')),
          for (final event in _items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${event.ordinal} 号鸟 · ${event.after.hasOverride ? '人工修正' : '恢复 AI'}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('${event.before.species ?? 'AI 结果'} → ${event.after.species ?? 'AI 结果'}'),
                    Text('修改时识别版本：${event.revision}', style: const TextStyle(color: AppColors.inkMuted)),
                    Text(DateTime.parse(event.occurredAt).toLocal().toString()),
                  ],
                ),
              ),
            ),
          if (!_busy && _items.isEmpty && _error == null && !_invalidated) const Padding(padding: EdgeInsets.all(24), child: Text('暂无逐鸟修改记录')),
          if (_error != null) ...[
            Text(_error is ApiException && (_error as ApiException).statusCode == 410 ? '历史窗口已过期，请重新加载。' : '暂时无法读取逐鸟历史，请重试。'),
            OutlinedButton(
              onPressed: _busy ? null : () => _load(reset: _error is ApiException && (_error as ApiException).statusCode == 410),
              child: const Text('重新加载'),
            ),
          ],
          if (_busy) const Center(child: CircularProgressIndicator()),
          if (_more && !_busy && _error == null && !_invalidated) OutlinedButton(onPressed: _load, child: const Text('加载更多')),
        ],
      ),
    ),
  );
}
