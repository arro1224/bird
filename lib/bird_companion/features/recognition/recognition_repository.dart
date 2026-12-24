import 'dart:async';
import 'dart:convert';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/event_client.dart';
import 'package:aves/bird_companion/core/network/api_endpoints.dart';
import 'package:aves/bird_companion/core/storage/local_cache.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:flutter/foundation.dart';

/// All business facts come from Python. WS only wakes durable replay.
class RecognitionRepository extends ChangeNotifier {
  RecognitionRepository(this.api, this.cache, this.changes, this.deviceId);
  final ApiClient api;
  final LocalCache cache;
  final AppDataChangeBus changes;
  final String? Function() deviceId;
  final _snapshots = <(String?, String), Map<String, dynamic>>{};
  final _inFlight = <(String?, int, Uri?, String), Future<void>>{};
  final _repeat = <(String?, int, Uri?, String)>{};
  final _cursorWrites = <String, Future<void>>{};
  bool _closed = false;
  StreamSubscription<DeviceEvent>? _events;
  StreamSubscription<EventConnectionState>? _connections;
  final _liveJobs = <(String, String)>{};
  bool get listensForCommits => _events != null;
  void Function(Map<String, dynamic>)? _diagnostic;

  // The Tasks tab is lazy. Delivery of recognition facts must not depend on
  // whether it has ever been mounted. WS wakes REST, never supplies counts.
  void bindEvents(EventClient events, {void Function(Map<String, dynamic>)? diagnostic}) {
    if (_closed || listensForCommits) return;
    _diagnostic = diagnostic;
    void request((String, String) key) {
      if (_closed || key.$1 != deviceId()) return;
      unawaited(
        sync(key.$2).catchError((Object error) {
          _record({'event': 'recognition_replay_failed', 'error_class': error.runtimeType.toString()});
        }),
      );
    }

    _events = events.events.listen((event) {
      if (_closed || !events.isFromCurrentConnection(event)) return;
      final device = deviceId();
      if (device == null || device.isEmpty) return;
      // Completion may follow the last file by several seconds, or the job
      // may produce no matches. Wake the gallery for a final REST snapshot.
      if (event.type == 'job_updated') {
        final nested = event.payload['job'];
        final data = nested is Map ? nested : event.payload;
        if (data['job_type'] != 'analysis' || data['job_state'] != 'completed') return;
        final project = data['source_project_id'];
        final id = data['job_id'];
        if (project is! String || project.trim().isEmpty || id is! String || id.trim().isEmpty || id.trim() != id) return;
        changes.publishChange(AnalysisCompleted(deviceId: device, projectId: project));
        if (_liveJobs.contains((device, id))) request((device, id));
        return;
      }
      if (event.type != 'RecognitionResultCommitted') return;
      final job = event.payload['recognition_job_id'];
      if (job is! String || job.isEmpty || job.trim() != job) return;
      final key = (device, job);
      _liveJobs.remove(key);
      _liveJobs.add(key);
      if (_liveJobs.length > 16) _liveJobs.remove(_liveJobs.first);
      _record({'event': 'recognition_wakeup', if (event.payload['event_seq'] is int) 'event_seq': event.payload['event_seq']});
      request(key);
    });
    _connections = events.connectionStates.listen((state) {
      if (state != EventConnectionState.connected) return;
      for (final key in _liveJobs.toList()) {
        request(key);
      }
    });
  }

  void _record(Map<String, dynamic> fields) {
    try {
      _diagnostic?.call(fields);
    } catch (_) {
      // Telemetry is optional.
    }
  }

  String _key(String id) => '${deviceId()}:$id';
  Map<String, dynamic>? snapshot(String job) => _snapshots[(deviceId(), job)];
  static String _cursorKey(String? device, String job) => 'recognition-cursor:v2:${base64Url.encode(utf8.encode(device ?? ''))}:${base64Url.encode(utf8.encode(job))}';

  Future<Map<String, dynamic>> capabilities() => api.get(ApiEndpoints.recognitionCapabilities);

  Future<void> rememberAnalysisOption(String project, Map<String, dynamic>? config) => cache.write('recognition-option:${_key(project)}', config);
  Map<String, dynamic>? analysisOption(String project) {
    final raw = cache.read<Map>('recognition-option:${_key(project)}');
    return raw == null ? null : Map<String, dynamic>.from(raw);
  }

  Future<void> sync(String job) {
    if (_closed) return Future.value();
    if (job.isEmpty || job.trim() != job) throw ArgumentError('识别任务 ID 无效');
    final key = (deviceId(), api.sessionGeneration, api.baseUri, job);
    final running = _inFlight[key];
    if (running != null) {
      _repeat.add(key);
      return running;
    }
    final request = _sync(job, key);
    _inFlight[key] = request;
    return request.whenComplete(() {
      _inFlight.remove(key);
      if (_repeat.remove(key) && !_closed && key == (deviceId(), api.sessionGeneration, api.baseUri, job)) unawaited(sync(job).catchError((Object _) {}));
    });
  }

  Future<void> _sync(String job, (String?, int, Uri?, String) scope) async {
    final requestedDevice = scope.$1;
    bool current() => !_closed && scope == (deviceId(), api.sessionGeneration, api.baseUri, job);
    final key = (requestedDevice, job), cursorKey = _cursorKey(requestedDevice, job);
    await _cursorWrites[cursorKey];
    if (!current()) return;
    final legacySafe = requestedDevice != null && !requestedDevice.contains(':') && !job.contains(':');
    var cursor = cache.read<int>(cursorKey) ?? (legacySafe ? cache.read<int>('recognition-cursor:$requestedDevice:$job') : null) ?? 0;
    if (cursor < 0 || cursor > 9007199254740991) throw const ProtocolCompatibilityException('recognition.cursor', '识别游标无效');
    for (var page = 0; page < 200; page++) {
      final response = await api.get(ApiEndpoints.recognitionEvents(job), queryParameters: {'after_event_seq': cursor, 'page_size': 100});
      if (!current()) return;
      final data = response;
      if (data['recognition_job_id'] != job || data['items'] is! List || (data['items'] as List).length > 100 || data['has_more'] is! bool) throw const ProtocolCompatibilityException('recognition.events', '识别事件身份或分页信息不一致');
      final rows = (data['items'] as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
      final high = ProtocolValidation.nonNegativeInt(data, 'last_event_seq');
      final start = cursor;
      final accepted = <Map<String, dynamic>>[];
      for (final row in rows) {
        final seq = ProtocolValidation.nonNegativeInt(row, 'event_seq');
        final project = ProtocolValidation.requiredId(row, 'project_id');
        ProtocolValidation.requiredId(row, 'file_id');
        if (row['recognition_job_id'] != job || project.trim() != project || seq == 0) throw const ProtocolCompatibilityException('recognition.event', '识别事件归属无效');
        if (seq <= cursor) continue;
        if (seq != cursor + 1 || row['recognition_job_id'] != job) throw StateError('识别结果序号不连续，请重新加载');
        accepted.add(row);
        cursor = seq;
      }
      if (high < cursor || data['has_more'] == true && cursor == start || data['has_more'] == false && cursor != high) throw const ProtocolCompatibilityException('recognition.events', '识别分页缺失或没有继续前进');
      final previous = _snapshots[key];
      if (previous != null && high < (previous['last_event_seq'] as int)) throw const ProtocolCompatibilityException('recognition.events', '识别事件高水位倒退');
      _snapshots[key] = Map<String, dynamic>.from(data);
      // Keep active task facts bounded; durable cursors survive eviction.
      while (_snapshots.length > 64) {
        _snapshots.remove(_snapshots.keys.first);
      }
      if (accepted.isNotEmpty && requestedDevice != null) {
        final projects = <String, Set<String>>{};
        for (final row in accepted) {
          projects.putIfAbsent(row['project_id'] as String, () => {}).add(row['file_id'] as String);
        }
        for (final project in projects.entries) {
          changes.publishChange(RecognitionFactsChanged(deviceId: requestedDevice, projectId: project.key, fileIds: project.value));
        }
        // Invalidate before advancing the cursor: a failed save is safely
        // replayed, while a late cursor write cannot suppress an unseen fact.
        final write = () async {
          if (!current()) return;
          await cache.write(cursorKey, cursor);
          if (current() && legacySafe) await cache.write('recognition-cursor:$requestedDevice:$job', cursor);
        }();
        _cursorWrites[cursorKey] = write;
        try {
          await write;
        } finally {
          _cursorWrites.removeWhere((key, value) => key == cursorKey && identical(value, write));
        }
        if (!current()) return;
      }
      _record({'event': 'recognition_replay_page', 'cursor_before': start, 'cursor_after': cursor, 'event_seq': high, 'changed_count': accepted.length, 'has_more': data['has_more']});
      if (requestedDevice != null && data['has_more'] == false && const {'completed', 'failed', 'cancelled'}.contains(data['state'])) {
        _liveJobs.remove((requestedDevice, job));
      }
      final session = data['smart_follow_session_id'] as String?;
      if (session != null) {
        final sessionData = await api.get(ApiEndpoints.smartFollowSession(session));
        if (!current()) return;
        final retained = _snapshots[key];
        if (retained == null) return;
        final old = previous?['smart_follow'] as Map?;
        retained['smart_follow'] = old == null || (sessionData['state_version'] as int) >= (old['state_version'] as int) ? sessionData : old;
      }
      if (!current()) return;
      notifyListeners();
      if (data['has_more'] != true) return;
      if (!current()) return;
    }
    throw const ProtocolCompatibilityException('recognition.events', '识别分页超过本次读取预算，请再次刷新继续读取');
  }

  /// 旧版跟随入口（原 `RecognitionPanel` 已删除，仅保留给既有契约测试）。
  ///
  /// **新代码不要用这三个方法**：传裸 Map、动作不做白名单校验，也没有
  /// `state_version` 合并、创建超时查询与幂等键规则。页面一律走
  /// `SmartFollowRepository`（`features/smart_follow/data/`）。
  Future<void> startFollow(String job, Map<String, dynamic> config) async {
    await api.post(ApiEndpoints.startSmartFollow(job), data: config, idempotencyKey: 'follow-start-$job');
    await sync(job);
  }

  Future<List<Map<String, dynamic>>> childJobs(String session) async {
    final data = await api.get(ApiEndpoints.smartFollowCopyJobs(session));
    return (data['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> action(String job, String action) async {
    final session = snapshot(job)?['smart_follow'] as Map;
    await api.post(
      ApiEndpoints.smartFollowActions(session['session_id'] as String),
      data: {'action': action, 'expected_state_version': session['state_version']},
      idempotencyKey: '${session['session_id']}-$action-${session['state_version']}',
    );
    await sync(job);
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_events?.cancel());
    unawaited(_connections?.cancel());
    _liveJobs.clear();
    super.dispose();
  }
}
