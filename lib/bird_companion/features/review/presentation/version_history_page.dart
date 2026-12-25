import 'dart:async';

import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/widgets/bird_navigation.dart';
import 'package:aves/bird_companion/core/widgets/natural_backdrop.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/review/domain/review_undo_entry.dart';
import 'package:flutter/material.dart';

class VersionHistoryPage extends StatefulWidget {
  const VersionHistoryPage({this.filename, super.key, required this.items, this.loadPhotoHistory, this.birdHistory, this.ownerChanges, this.isCurrent, this.undo, this.startUndo = false});

  final String? filename;
  final List<VersionHistory> items;
  final Future<List<VersionHistory>> Function()? loadPhotoHistory;
  final ({MultiBirdActions actions, String deviceId, String projectId, String fileId})? birdHistory;
  final Stream<void>? ownerChanges;
  final bool Function()? isCurrent;
  final ({Future<int?> Function() currentVersion, String? Function(PhotoHistoryRecord) unavailable, String Function(PhotoHistoryRecord) describe, Future<String> Function(PhotoHistoryRecord) apply})? undo;
  final bool startUndo;

  @override
  State<VersionHistoryPage> createState() => _VersionHistoryPageState();
}

class _VersionHistoryPageState extends State<VersionHistoryPage> {
  late List<VersionHistory> _photos = widget.items;
  final _birds = <MultiBirdHistoryEvent>[];
  StreamSubscription<void>? _ownerChanges;
  var _loadingPhotos = false, _loadingBirds = false, _moreBirds = false, _invalidated = false;
  var _after = 0;
  int? _through;
  Object? _photoError, _birdError;
  int? _currentVersion;
  bool _loadingVersion = false, _confirming = false, _undoing = false, _initialUndoHandled = false;

  @override
  void initState() {
    super.initState();
    _ownerChanges = widget.ownerChanges?.listen((_) => _invalidate());
    unawaited(_loadPhotos());
    unawaited(_loadBirds());
    unawaited(_loadVersion());
  }

  Future<void> _loadVersion() async {
    final undo = widget.undo;
    if (undo == null || _loadingVersion || !_checkOwner()) return;
    setState(() {
      _currentVersion = null;
      _loadingVersion = true;
    });
    try {
      final version = await undo.currentVersion();
      if (_checkOwner()) setState(() => _currentVersion = version);
    } catch (_) {
      _checkOwner();
    } finally {
      if (mounted && !_invalidated) setState(() => _loadingVersion = false);
    }
  }

  String? _undoReason(List<PhotoHistoryRecord> rows) {
    if (_loadingPhotos || _loadingBirds || _loadingVersion) return '正在核对最近修改';
    if (_photoError != null || _birdError != null || widget.loadPhotoHistory == null) return '两路修改记录读取完成后才能确认最近修改';
    if (_moreBirds) return '请先加载剩余修改记录';
    if (rows.isEmpty) return '暂无可撤销的修改';
    final version = _currentVersion;
    if (version == null) return '无法确认盒子当前的照片版本';
    final latest = rows.first;
    if (latest.time == null || latest.version != version || rows.skip(1).any((row) => row.version == version || row.version <= 0 && row.time == null)) {
      return '无法确认最近修改，请刷新记录后重试';
    }
    return widget.undo?.unavailable(latest);
  }

  Future<void> _confirmUndo(PhotoHistoryRecord record) async {
    final undo = widget.undo;
    if (undo == null || _confirming || _undoing || !_checkOwner()) return;
    final before = _timeline();
    if (_undoReason(before) != null || !record.sameEntry(before.first)) {
      setState(() {});
      return;
    }
    setState(() => _confirming = true);
    await _loadVersion();
    if (!_checkOwner()) return;
    final refreshed = _timeline();
    if (_undoReason(refreshed) != null || !record.sameEntry(refreshed.first)) {
      setState(() => _confirming = false);
      return;
    }
    final description = undo.describe(record);
    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) {
        final actionStyle = FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            letterSpacing: 0.4,
            fontWeight: FontWeight.w700,
          ),
        );
        return AlertDialog(
          title: const Text('撤销上次修改？'),
          content: Text([?widget.filename, record.scope, description].join('\n')),
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          actions: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: actionStyle,
                      child: const Text('取消', textAlign: TextAlign.center),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: actionStyle,
                      child: const Text('撤销这项', textAlign: TextAlign.center),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    setState(() => _confirming = false);
    if (confirmed != true || !_checkOwner()) return;
    final rows = _timeline();
    final reason = _undoReason(rows);
    if (reason != null || !record.sameEntry(rows.first)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason ?? '最近修改已变化，请重新核对修改记录')));
      return;
    }
    setState(() => _undoing = true);
    String message;
    try {
      message = await undo.apply(record);
    } on ReviewUndoUnavailable catch (error) {
      message = error.message;
    } on MultiBirdWriteUnavailable catch (error) {
      message = error.message;
    } catch (_) {
      message = '暂时无法确认撤销结果，请刷新记录后核对';
    }
    if (!_checkOwner()) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    await _refreshHistory();
    if (mounted) setState(() => _undoing = false);
  }

  Future<void> _refreshHistory() async {
    await Future.wait([_loadPhotos(), _loadBirds(restart: true), _loadVersion()]);
  }

  bool _checkOwner() {
    if (!mounted || _invalidated) return false;
    if (widget.isCurrent?.call() != false) return true;
    _invalidate();
    return false;
  }

  void _invalidate() {
    if (!mounted || _invalidated) return;
    setState(() {
      _invalidated = true;
      _photos = const [];
      _birds.clear();
    });
  }

  Future<void> _loadPhotos() async {
    final load = widget.loadPhotoHistory;
    if (load == null || _loadingPhotos || !_checkOwner()) return;
    setState(() {
      _loadingPhotos = true;
      _photoError = null;
    });
    try {
      final rows = await load();
      if (_checkOwner()) setState(() => _photos = rows);
    } catch (error) {
      if (_checkOwner()) setState(() => _photoError = error);
    } finally {
      if (mounted && !_invalidated) setState(() => _loadingPhotos = false);
    }
  }

  Future<void> _loadBirds({bool restart = false}) async {
    final scope = widget.birdHistory;
    if (scope == null || _loadingBirds || !_checkOwner()) return;
    final after = restart ? 0 : _after;
    final through = restart ? null : _through;
    setState(() {
      _loadingBirds = true;
      _birdError = null;
    });
    try {
      final page = await scope.actions.history(scope.projectId, scope.fileId, after: after, through: through);
      if (!_checkOwner()) return;
      final ids = restart ? <String>{} : _birds.map((item) => item.eventId).toSet();
      final operations = restart ? <String>{} : _birds.map((item) => item.operationId).toSet();
      if (page.deviceId != scope.deviceId ||
          page.projectId != scope.projectId ||
          page.fileId != scope.fileId ||
          through != null && page.through != through ||
          page.through < after ||
          page.items.isEmpty && page.next != after ||
          page.items.any((item) => item.sequence <= after || !ids.add(item.eventId) || !operations.add(item.operationId))) {
        throw const ProtocolCompatibilityException('history', '历史分页窗口或事件重复');
      }
      setState(() {
        if (restart) _birds.clear();
        _birds.addAll(page.items);
        _through = page.through;
        _after = page.next;
        _moreBirds = page.hasMore;
      });
    } on MultiBirdHistoryUnsupported {
      if (_checkOwner()) setState(() => _moreBirds = false);
    } catch (error) {
      if (_checkOwner()) setState(() => _birdError = error);
    } finally {
      if (mounted && !_invalidated) setState(() => _loadingBirds = false);
    }
  }

  List<PhotoHistoryRecord> _timeline() {
    final birdEvents = {for (final item in _birds) item.eventId: item};
    final birdOperations = {for (final item in _birds) item.operationId: item};

    bool mirrored(VersionHistory row) {
      final byEvent = birdEvents[row.eventId];
      final byOperation = birdOperations[row.operationId];
      if (byEvent != null && row.operationId != null && byEvent.operationId != row.operationId) return false;
      final linked = byEvent ?? byOperation;
      return linked != null && (row.version <= 0 || row.version == linked.photoVersion);
    }

    final rows = [
      for (final item in _birds.reversed)
        PhotoHistoryRecord(
          scope: '第 ${item.ordinal} 只鸟',
          title: item.after.hasOverride ? '改了鸟名' : '恢复了 AI 结果',
          detail: '${item.before.species ?? 'AI 结果'} → ${item.after.species ?? 'AI 结果'}',
          time: DateTime.parse(item.occurredAt),
          bird: item,
        ),
      for (final item in _photos)
        if (!mirrored(item)) PhotoHistoryRecord(scope: '整张照片', title: _photoSummary(item), time: item.updatedAt, photo: item),
    ].indexed.toList();
    rows.sort((a, b) {
      final first = a.$2.time;
      final second = b.$2.time;
      if (first == null && second != null) return 1;
      if (first != null && second == null) return -1;
      final timeOrder = first == null ? 0 : second!.compareTo(first);
      if (timeOrder != 0) return timeOrder;
      final versionOrder = b.$2.version.compareTo(a.$2.version);
      return versionOrder == 0 ? a.$1.compareTo(b.$1) : versionOrder;
    });
    return rows.map((entry) => entry.$2).toList(growable: false);
  }

  @override
  void dispose() {
    unawaited(_ownerChanges?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _timeline();
    final busy = _loadingPhotos || _loadingBirds;
    final undoReason = widget.undo == null || _invalidated ? null : _undoReason(rows);
    if (widget.undo != null && widget.startUndo && !_initialUndoHandled && !busy && !_loadingVersion && !_invalidated) {
      _initialUndoHandled = true;
      if (undoReason == null) {
        final latest = rows.first;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ModalRoute.isCurrentOf(context) != false) unawaited(_confirmUndo(latest));
        });
      }
    }
    final birdError = _birdError;
    final expired = birdError is ApiException && birdError.statusCode == 410;
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: BirdSecondaryAppBar(title: '修改记录'),
      body: NaturalBackdrop(
        dense: true,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_invalidated)
              const Text('连接已变化，请返回照片重新打开修改记录。')
            else ...[
              for (final row in rows) _HistoryTile(row: row),
              if (rows.isEmpty && !busy && _photoError == null && _birdError == null)
                const Center(
                  child: Padding(padding: EdgeInsets.all(24), child: Text('暂无修改记录')),
                ),
              if (_photoError != null) _HistoryIssue(message: '暂时无法读取照片修改记录', action: '重试照片记录', onPressed: _loadPhotos),
              if (_birdError != null)
                _HistoryIssue(
                  message: expired ? '逐鸟历史窗口已过期，请重新加载。' : '暂时无法读取逐鸟修改记录',
                  action: expired ? '重新加载' : '重试逐鸟记录',
                  onPressed: () => _loadBirds(restart: expired),
                ),
              if (busy)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(semanticsLabel: '正在读取修改记录'),
                  ),
                ),
              if (_moreBirds && !_loadingBirds && _birdError == null) OutlinedButton(onPressed: _loadBirds, child: const Text('加载更多')),
              if (widget.undo != null) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: undoReason == null && !_confirming && !_undoing ? () => _confirmUndo(rows.first) : null,
                    icon: const Icon(Icons.undo_rounded),
                    label: Text(_undoing ? '正在撤销' : '撤销上次'),
                  ),
                ),
                if (undoReason != null) Text(undoReason, style: const TextStyle(color: AppColors.inkMuted)),
                if (!busy && !_loadingVersion && !_undoing && _photoError == null && _birdError == null && !_moreBirds && undoReason != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: _refreshHistory, child: const Text('刷新修改记录')),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _HistoryIssue extends StatelessWidget {
  const _HistoryIssue({required this.message, required this.action, required this.onPressed});

  final String message, action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message),
          TextButton(onPressed: onPressed, child: Text(action)),
        ],
      ),
    ),
  );
}

class PhotoHistoryRecord {
  const PhotoHistoryRecord({required this.scope, required this.title, required this.time, this.detail, this.photo, this.bird});

  final String scope, title;
  final String? detail;
  final DateTime? time;
  final VersionHistory? photo;
  final MultiBirdHistoryEvent? bird;
  int get version => bird?.photoVersion ?? photo?.version ?? 0;
  bool sameEntry(PhotoHistoryRecord other) => photo == other.photo && bird == other.bird;
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.row});
  final PhotoHistoryRecord row;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(
                row.scope,
                style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.w800),
              ),
              Text(_time(row.time), style: const TextStyle(color: AppColors.inkMuted)),
            ],
          ),
          const SizedBox(height: 4),
          Text(row.title, style: const TextStyle(fontWeight: FontWeight.w800)),
          if (row.detail case final detail?) Text(detail, style: const TextStyle(color: AppColors.inkMuted)),
        ],
      ),
    ),
  );

  String _time(DateTime? value) {
    if (value == null) return '修改时间未知';
    final local = value.toLocal();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final hours = '${two(local.hour)}:${two(local.minute)}';
    if (local.year == now.year && local.month == now.month && local.day == now.day) return '今天 $hours';
    return '${local.year}年${two(local.month)}月${two(local.day)}日 $hours';
  }
}

String _photoSummary(VersionHistory item) {
  final original = item.summary?.trim() ?? '';
  if (original.isEmpty) return '更新了照片信息';
  final lower = original.toLowerCase();
  final action = switch (lower) {
    String text when text.contains('featured') => '设为精选',
    String text when text.contains('pending') => '设为未标记',
    String text when text.contains('discard') => '标记为不用',
    String text when text.contains('keep') => '标记为保留',
    _ => null,
  };
  if (action != null && (lower.contains('bulk') || original.contains('批量操作'))) return '批量$action';
  return original
      .replaceAll(RegExp(r'\buser_species_id\b'), '人工鸟种编号')
      .replaceAll(RegExp(r'\buser_species\b'), '人工鸟种')
      .replaceAll(RegExp(r'\buser_score\b'), '人工评分')
      .replaceAll(RegExp(r'\buser_tags\b'), '标签')
      .replaceAll(RegExp(r'\bkeep_state\b'), '保留状态')
      .replaceAll(RegExp(r'\bupdated_at\b'), '修改时间')
      .replaceAll(RegExp(r'\bversion\b'), '版本')
      .replaceAll(RegExp(r'\bnull\b'), '已清除')
      .replaceAll(RegExp(r'\bfeatured\b', caseSensitive: false), '精选')
      .replaceAll(RegExp(r'\bpending\b', caseSensitive: false), '未标记')
      .replaceAll(RegExp(r'\bdiscard\b', caseSensitive: false), '不用')
      .replaceAll(RegExp(r'\bkeep\b', caseSensitive: false), '保留');
}
