import 'dart:async';
import 'dart:convert';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/storage/local_cache.dart';
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';
import 'package:aves/bird_companion/core/sync/project_write_guard.dart';
import '../domain/multi_bird_models.dart';
import '../domain/multi_bird_actions.dart';
import '../domain/multi_bird_repository.dart';
import '../domain/multi_bird_summaries.dart';
import 'multi_bird_api.dart';
import 'multi_bird_decision_journal.dart';
import 'multi_bird_read_budget.dart';

typedef _Session = ({String device, int apiGeneration, Uri? base, int epoch, bool connected});

/// Multibird reads and explicit online decisions; no legacy offline replay.
class MultiBirdRepositoryImpl implements MultiBirdRepository, MultiBirdActions, MultiBirdOfflineActions, MultiBirdSummaries, ConfirmedBirdUndoWriter {
  MultiBirdRepositoryImpl(
    this._api,
    this._cache, {
    required this.deviceId,
    required this.isConnected,
    PendingOperationStore? projectWrites,
    this.changeBus,
    Stream<AppDataChange>? changes,
    Stream<void>? refreshes,
    DateTime Function()? now,
    this.capabilityTtl = const Duration(seconds: 30),
    this.snapshotMaxAge = const Duration(days: 7),
    this.readBudget = const MultiBirdReadBudget(),
  }) : _projectWrites = projectWrites ?? PendingOperationStore.memory(),
       _now = now ?? DateTime.now {
    readBudget.validate();
    _changes = changes?.listen(_onChange);
    _refreshes = refreshes?.listen((_) => resetForSessionChange());
    _projectWrites.registerProjectGuard(this, _journal.blocksProject);
  }

  final MultiBirdApi _api;
  final LocalCache _cache;
  final PendingOperationStore _projectWrites;
  final AppDataChangeBus? changeBus;
  final _decisionResults = <(String, String), ({String fingerprint, MultiBirdDecisionResult result})>{};
  final _activeDecisions = <Future<MultiBirdDecisionResult>>{};
  final _localTasks = <Future<void>>{};
  final _authBlocked = <String, _Session>{};
  late final _journal = MultiBirdDecisionJournal(_cache, _validateReceipt);
  Future<MultiBirdSyncReport>? _synchronizingDecisions;
  final String? Function() deviceId;
  final bool Function() isConnected;
  final DateTime Function() _now;
  final Duration capabilityTtl, snapshotMaxAge;
  final MultiBirdReadBudget readBudget;
  late final _readLimiter = MultiBirdReadLimiter(readBudget.concurrentReads);
  Future<void>? _cacheMaintenance;
  bool _cacheMaintenanceAgain = false;
  Map<String, int> get readDiagnostics => {'active': _readLimiter.active, 'queued': _readLimiter.queued, 'peak': _readLimiter.peak, 'snapshots': _lastAccepted.length, 'summaries': _lastSummaries.length};
  void _boundMemory() {
    while (_lastAccepted.length > readBudget.snapshotEntries) {
      _lastAccepted.remove(_lastAccepted.keys.first);
    }
    while (_lastSummaries.length > readBudget.summaryEntries) {
      _lastSummaries.remove(_lastSummaries.keys.first);
    }
  }

  Future<T> _limited<T>(_Session scope, String prefix, int epoch, Future<T> Function() read) => _readLimiter.run(() => _current(scope) && (_projectEpochs[prefix] ?? 0) == epoch, read);
  final _caps = <_Session, ({MultiBirdCapabilities value, DateTime at})>{};
  final _capReads = <_Session, Future<MultiBirdCapabilities>>{};
  final _reads = <(_Session, String, String, int, bool, int?), Future<MultiBirdReadResult>>{};
  final _summaryReads = <(_Session, String, int, String, bool), Future<MultiBirdSummaryResult>>{};
  final _writes = <String, Future<void>>{};
  final _invalidations = <String, Future<void>>{};
  final _projectEpochs = <String, int>{};
  final _minimumVersions = <String, int>{};
  final _lastAccepted = <(_Session, String), MultiBirdSnapshot>{};
  final _lastSummaries = <(_Session, String), ({MultiBirdSummary item, int version})>{};
  StreamSubscription<AppDataChange>? _changes;
  StreamSubscription<void>? _refreshes;
  int _epoch = 0, _writeSequence = 0;
  bool _closed = false;
  final String _instance = DateTime.now().microsecondsSinceEpoch.toString();
  static const cachePrefix = 'album:multibird:v1:';
  static const decisionPrefix = MultiBirdDecisionJournal.prefix;
  static String _capabilityKey(String device) => 'multibird:capabilities:v1:${_part(device)}';

  static String _part(String value) => base64Url.encode(utf8.encode(value));
  static String projectCachePrefix(String device, String project) => '$cachePrefix${_part(device)}:${_part(project)}:';
  static String snapshotCacheKey(String device, String project, String file) => '${projectCachePrefix(device, project)}${_part(file)}';

  _Session _capture() {
    if (_closed) throw const MultiBirdSessionChanged();
    final device = deviceId()?.trim();
    if (device == null || device.isEmpty) throw const MultiBirdSessionUnavailable();
    final scope = (device: device, apiGeneration: _api.sessionGeneration, base: _api.baseUri, epoch: _epoch, connected: isConnected());
    _caps.removeWhere((key, _) => key != scope);
    _lastAccepted.removeWhere((key, _) => key.$1 != scope);
    _lastSummaries.removeWhere((key, _) => key.$1 != scope);
    return scope;
  }

  bool _current(_Session s) => !_closed && s.device == deviceId()?.trim() && s.apiGeneration == _api.sessionGeneration && s.base == _api.baseUri && s.epoch == _epoch && s.connected == isConnected();
  void _ensure(_Session s, [String? projectPrefix, int? projectEpoch]) {
    if (!_current(s) || projectPrefix != null && (_projectEpochs[projectPrefix] ?? 0) != projectEpoch) throw const MultiBirdSessionChanged();
  }

  static void _id(String value) {
    if (value.isEmpty || value.trim() != value) throw ArgumentError('项目和照片 ID 必须为有效字符串');
  }

  @override
  Future<MultiBirdCapabilities> capabilities({bool forceRefresh = false}) {
    final scope = _capture();
    if (!scope.connected) throw const MultiBirdSessionUnavailable();
    return _capabilities(scope, forceRefresh);
  }

  Future<MultiBirdCapabilities> _capabilities(_Session scope, bool force) async {
    _ensure(scope);
    final known = _caps[scope];
    final age = known == null ? null : _now().difference(known.at);
    if (!force && known != null && age != null && !age.isNegative && age < capabilityTtl) return known.value;
    final existing = _capReads[scope];
    if (existing != null) return existing;
    final read = _fetchCapabilities(scope);
    _capReads[scope] = read;
    try {
      return await read;
    } finally {
      _capReads.removeWhere((key, value) => key == scope && identical(value, read));
    }
  }

  Future<MultiBirdCapabilities> _fetchCapabilities(_Session scope) async {
    try {
      final value = await _api.capabilities();
      _ensure(scope);
      _caps[scope] = (value: value, at: _now());
      try {
        await _cache.write(_capabilityKey(scope.device), {'cache_version': 1, 'cached_at': _now().toUtc().toIso8601String(), 'data': value.toApiData()});
      } catch (_) {
        /* Fresh online capability remains usable. */
      }
      _ensure(scope);
      return value;
    } catch (_) {
      _ensure(scope);
      rethrow;
    }
  }

  @override
  Future<MultiBirdReadResult> read(String projectId, String fileId, {bool forceRefresh = false, int? expectedPhotoVersion}) async {
    _id(projectId);
    _id(fileId);
    if (expectedPhotoVersion != null && expectedPhotoVersion < 0) throw ArgumentError('照片版本不能为负');
    final scope = _capture();
    final prefix = projectCachePrefix(scope.device, projectId);
    final epoch = _projectEpochs[prefix] ?? 0;
    await _invalidations[prefix];
    _ensure(scope, prefix, epoch);
    final key = (scope, projectId, fileId, epoch, forceRefresh, expectedPhotoVersion);
    final existing = _reads[key];
    if (existing != null) return existing;
    final read = _load(scope, prefix, epoch, projectId, fileId, forceRefresh, expectedPhotoVersion);
    _reads[key] = read;
    try {
      return await read;
    } finally {
      _reads.removeWhere((entryKey, value) => entryKey == key && identical(value, read));
    }
  }

  Future<MultiBirdReadResult> _load(_Session scope, String prefix, int epoch, String project, String file, bool force, int? photoVersion) async {
    final key = snapshotCacheKey(scope.device, project, file);
    MultiBirdReadResult? cached(ApiException? error) {
      final record = _cached(scope, project, file, photoVersion);
      if (record == null) return null;
      return MultiBirdReadResult(source: MultiBirdReadSource.cache, snapshot: record.snapshot, capabilities: _cachedCapabilities(scope), cachedAt: record.at, refreshError: error, cachePersisted: true);
    }

    if (!scope.connected) return cached(null) ?? const MultiBirdReadResult(source: MultiBirdReadSource.offlineUnavailable);
    try {
      final capabilities = await _capabilities(scope, force);
      _ensure(scope, prefix, epoch);
      if (!capabilities.snapshot) return MultiBirdReadResult(source: MultiBirdReadSource.unsupported, capabilities: capabilities);
      final value = await _limited(scope, prefix, epoch, () => _api.snapshot(file));
      _ensure(scope, prefix, epoch);
      _checkIdentity(value, scope.device, project, file);
      if (value.subjects.length > capabilities.maximumSubjects! || value.classificationPolicyVersion != capabilities.classificationPolicyVersion) {
        throw const ProtocolCompatibilityException('multibird.capabilities', '快照与能力声明不一致，请刷新能力');
      }
      if (photoVersion != null && value.photoVersion != photoVersion) throw MultiBirdPhotoVersionChanged(photoVersion, value.photoVersion);
      if (value.projectVersion < (_minimumVersions[prefix] ?? 0)) throw const MultiBirdStaleSnapshot();
      if (value.projectVersion > (_minimumVersions[prefix] ?? 0)) _minimumVersions[prefix] = value.projectVersion;
      final persisted = await _persist(scope, prefix, epoch, key, value);
      _ensure(scope, prefix, epoch);
      return MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: value, capabilities: capabilities, cachePersisted: persisted);
    } on ApiException catch (error) {
      _ensure(scope, prefix, epoch);
      if (error.isTransportFailure || error.statusCode == 408 || error.statusCode == 429 || error.statusCode != null && error.statusCode! >= 500) {
        final fallback = cached(error);
        if (fallback != null) return fallback;
      }
      rethrow;
    }
  }

  static void _checkIdentity(MultiBirdSnapshot value, String device, String project, String file) {
    if (value.deviceId != device || value.projectId != project || value.fileId != file) throw const ProtocolCompatibilityException('snapshot.identity', '回包不属于请求的盒子、项目或照片');
  }

  ({MultiBirdSnapshot snapshot, DateTime at})? _cached(_Session scope, String project, String file, int? photoVersion) {
    try {
      final raw = _cache.read<Map>(snapshotCacheKey(scope.device, project, file));
      if (raw == null || raw['cache_version'] != 1) return null;
      final at = DateTime.tryParse(raw['cached_at'] as String);
      if (at == null || _now().difference(at).isNegative || _now().difference(at) > snapshotMaxAge) return null;
      final prefix = projectCachePrefix(scope.device, project);
      final epoch = _projectEpochs[prefix] ?? 0;
      if (epoch > 0 && (raw['instance'] != _instance || raw['project_epoch'] != epoch)) return null;
      final value = MultiBirdSnapshot.fromJson(Map<String, dynamic>.from(raw['snapshot'] as Map));
      _checkIdentity(value, scope.device, project, file);
      if (photoVersion != null && value.photoVersion != photoVersion || value.projectVersion < (_minimumVersions[prefix] ?? 0)) return null;
      return (snapshot: value, at: at);
    } on Object {
      return null;
    }
  }

  Future<bool> _persist(_Session scope, String prefix, int epoch, String key, MultiBirdSnapshot value) => _serialize(key, () async {
    _ensure(scope, prefix, epoch);
    if (value.projectVersion < (_minimumVersions[prefix] ?? 0)) throw const MultiBirdStaleSnapshot();
    final previous = _lastAccepted[(scope, key)] ?? _cached(scope, value.projectId, value.fileId, null)?.snapshot;
    if (previous != null) {
      if (value.photoVersion < previous.photoVersion || value.projectVersion < previous.projectVersion || value.revision == previous.revision && value.snapshotVersion < previous.snapshotVersion) throw const MultiBirdStaleSnapshot();
      if (value.photoVersion == previous.photoVersion && (value.revision != previous.revision || value.snapshotVersion != previous.snapshotVersion)) throw const ProtocolCompatibilityException('snapshot.version', '识别结果变化但照片版本未变化');
      if (value.photoVersion == previous.photoVersion) {
        final oldData = previous.toJson()..remove('project_version');
        final newData = value.toJson()..remove('project_version');
        if (jsonEncode(oldData) != jsonEncode(newData)) throw const ProtocolCompatibilityException('snapshot.version', '相同版本返回了不同目标内容');
      }
    }
    _lastAccepted[(scope, key)] = value;
    _boundMemory();
    final token = '$_instance:${++_writeSequence}';
    var persisted = true;
    try {
      await _cache.write(key, {'cache_version': 1, 'cached_at': _now().toUtc().toIso8601String(), 'instance': _instance, 'project_epoch': epoch, 'write_token': token, 'snapshot': value.toJson()});
    } on Object {
      persisted = false;
    }
    if (!_current(scope) || (_projectEpochs[prefix] ?? 0) != epoch) {
      try {
        if (_cache.read<Map>(key)?['write_token'] == token) await _cache.remove(key);
      } on Object {
        /* Unavailable storage cannot be used as a fresh result. */
      }
      throw const MultiBirdSessionChanged();
    }
    _scheduleCacheMaintenance();
    return persisted;
  });

  static String summaryCacheKey(String device, String project, String file) => '${projectCachePrefix(device, project)}summary:${_part(file)}';

  @override
  Future<bool?> summarySupport() async {
    final scope = _capture();
    if (!scope.connected) return _cachedCapabilities(scope)?.summaries;
    try {
      final caps = await _capabilities(scope, false);
      _ensure(scope);
      return caps.summaries;
    } on ApiException catch (error) {
      _ensure(scope);
      if (error.isTransportFailure || error.statusCode == 408 || error.statusCode == 429 || error.statusCode != null && error.statusCode! >= 500) return _cachedCapabilities(scope)?.summaries;
      rethrow;
    }
  }

  @override
  Future<MultiBirdSummaryResult> summaries(String projectId, {required int expectedProjectVersion, required Map<String, int> photoVersions, bool forceRefresh = false}) async {
    _id(projectId);
    final versions = Map<String, int>.unmodifiable(photoVersions);
    if (versions.isEmpty || versions.length > 60 || expectedProjectVersion < 0 || expectedProjectVersion > 9007199254740991) throw ArgumentError('摘要查询需要 1..60 张照片及有效项目版本');
    for (final entry in versions.entries) {
      _id(entry.key);
      if (entry.value < 0 || entry.value > 9007199254740991) throw ArgumentError('照片版本无效');
    }
    final scope = _capture();
    final prefix = projectCachePrefix(scope.device, projectId);
    final epoch = _projectEpochs[prefix] ?? 0;
    await _invalidations[prefix];
    _ensure(scope, prefix, epoch);
    if (expectedProjectVersion < (_minimumVersions[prefix] ?? 0)) throw MultiBirdSummarySnapshotChanged(_minimumVersions[prefix]);
    final ids = versions.keys.toList()..sort();
    final key = (
      scope,
      prefix,
      epoch,
      jsonEncode([
        expectedProjectVersion,
        {for (final id in ids) id: versions[id]},
      ]),
      forceRefresh,
    );
    final existing = _summaryReads[key];
    if (existing != null) return existing;
    final task = _loadSummaries(scope, prefix, epoch, projectId, expectedProjectVersion, versions, forceRefresh);
    _summaryReads[key] = task;
    try {
      return await task;
    } finally {
      _summaryReads.removeWhere((entryKey, value) => entryKey == key && identical(value, task));
    }
  }

  Future<MultiBirdSummaryResult> _loadSummaries(_Session scope, String prefix, int epoch, String project, int projectVersion, Map<String, int> versions, bool force) async {
    MultiBirdSummaryResult cached() {
      final caps = _cachedCapabilities(scope);
      if (caps != null && !caps.summaries) return MultiBirdSummaryResult(source: MultiBirdReadSource.unsupported);
      final items = <String, MultiBirdSummary>{};
      if (caps?.summaries == true) {
        for (final entry in versions.entries) {
          final record = _cachedSummary(scope, prefix, epoch, project, entry.key);
          if (record != null && record.version == projectVersion && record.item.photoVersion == entry.value) items[entry.key] = record.item;
        }
      }
      return MultiBirdSummaryResult(source: items.isEmpty ? MultiBirdReadSource.offlineUnavailable : MultiBirdReadSource.cache, items: items);
    }

    if (!scope.connected) return cached();
    try {
      final caps = await _capabilities(scope, force);
      _ensure(scope, prefix, epoch);
      if (!caps.summaries) return MultiBirdSummaryResult(source: MultiBirdReadSource.unsupported);
      final page = await _limited(scope, prefix, epoch, () => _api.summaries(project, expectedProjectVersion: projectVersion, fileIds: versions.keys.toList()));
      _ensure(scope, prefix, epoch);
      if (page.deviceId != scope.device || page.projectId != project) throw const ProtocolCompatibilityException('summaries.identity', '摘要不属于当前盒子和项目');
      if (page.projectVersion != projectVersion) {
        if (page.projectVersion > (_minimumVersions[prefix] ?? 0)) _minimumVersions[prefix] = page.projectVersion;
        throw MultiBirdSummarySnapshotChanged(page.projectVersion);
      }
      if (projectVersion < (_minimumVersions[prefix] ?? 0)) throw MultiBirdSummarySnapshotChanged(_minimumVersions[prefix]);
      if (page.items.length != versions.length || page.items.any((s) => !versions.containsKey(s.fileId))) throw const ProtocolCompatibilityException('summaries.items', '每张请求照片必须恰好返回一个摘要');
      for (final item in page.items) {
        if (item.photoVersion != null && item.photoVersion != versions[item.fileId]) throw MultiBirdSummarySnapshotChanged(page.projectVersion);
        if (item.candidateCount != null && item.candidateCount! > caps.maximumSubjects!) throw const ProtocolCompatibilityException('summaries.candidate_count', '摘要目标数超出能力声明');
      }
      if (projectVersion > (_minimumVersions[prefix] ?? 0)) _minimumVersions[prefix] = projectVersion;
      // Validate the whole response before caching any row. A not_found entry
      // must never become reusable metadata for a different photo version.
      for (final item in page.items) {
        await _persistSummary(scope, prefix, epoch, project, projectVersion, item);
      }
      _ensure(scope, prefix, epoch);
      if (projectVersion < (_minimumVersions[prefix] ?? 0)) throw MultiBirdSummarySnapshotChanged(_minimumVersions[prefix]);
      return MultiBirdSummaryResult(source: MultiBirdReadSource.remote, items: {for (final item in page.items) item.fileId: item});
    } on ApiException catch (error) {
      _ensure(scope, prefix, epoch);
      if (error.statusCode == 409 && error.code == 'PROJECT_SNAPSHOT_CHANGED') {
        final version = error.details['current_project_version'];
        if (version is int && version >= 0 && version <= 9007199254740991 && version > (_minimumVersions[prefix] ?? 0)) _minimumVersions[prefix] = version;
        throw MultiBirdSummarySnapshotChanged(version is int && version >= 0 && version <= 9007199254740991 ? version : null);
      }
      if (error.isTransportFailure || error.statusCode == 408 || error.statusCode == 429 || error.statusCode != null && error.statusCode! >= 500) {
        final fallback = cached();
        if (fallback.items.isNotEmpty) return fallback;
      }
      rethrow;
    } catch (_) {
      _ensure(scope, prefix, epoch);
      rethrow;
    }
  }

  ({MultiBirdSummary item, int version})? _cachedSummary(_Session scope, String prefix, int epoch, String project, String file) {
    try {
      final raw = _cache.read<Map>(summaryCacheKey(scope.device, project, file));
      if (raw == null || raw['cache_version'] != 1 || raw['device_id'] != scope.device || raw['project_id'] != project) return null;
      final at = DateTime.parse(raw['cached_at'] as String);
      final age = _now().difference(at);
      if (age.isNegative || age > snapshotMaxAge || epoch > 0 && (raw['instance'] != _instance || raw['project_epoch'] != epoch)) return null;
      final version = raw['project_version'];
      if (version is! int || version < (_minimumVersions[prefix] ?? 0) || version > 9007199254740991) return null;
      final item = MultiBirdSummary.fromJson(Map<String, dynamic>.from(raw['summary'] as Map));
      if (item.fileId != file || item.availability == MultiBirdSummaryAvailability.notFound) return null;
      return (item: item, version: version);
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistSummary(_Session scope, String prefix, int epoch, String project, int version, MultiBirdSummary item) {
    final key = summaryCacheKey(scope.device, project, item.fileId);
    return _serialize(key, () async {
      _ensure(scope, prefix, epoch);
      if (version < (_minimumVersions[prefix] ?? 0)) throw MultiBirdSummarySnapshotChanged(_minimumVersions[prefix]);
      final previous = _lastSummaries[(scope, key)] ?? _cachedSummary(scope, prefix, epoch, project, item.fileId);
      if (previous != null) {
        if (version < previous.version || item.photoVersion != null && item.photoVersion! < previous.item.photoVersion!) throw MultiBirdSummarySnapshotChanged(previous.version);
        if (item.photoVersion == previous.item.photoVersion && jsonEncode(item.toJson()) != jsonEncode(previous.item.toJson())) throw const ProtocolCompatibilityException('summary.version', '相同照片版本的摘要内容发生变化');
      }
      if (item.availability == MultiBirdSummaryAvailability.notFound) {
        _lastSummaries.remove((scope, key));
      } else {
        _lastSummaries[(scope, key)] = (item: item, version: version);
        _boundMemory();
      }
      final token = '$_instance:${++_writeSequence}';
      try {
        if (item.availability == MultiBirdSummaryAvailability.notFound) {
          await _cache.remove(key);
        } else {
          await _cache.write(key, {
            'cache_version': 1,
            'device_id': scope.device,
            'project_id': project,
            'project_version': version,
            'cached_at': _now().toUtc().toIso8601String(),
            'instance': _instance,
            'project_epoch': epoch,
            'write_token': token,
            'summary': item.toJson(),
          });
        }
      } catch (_) {
        /* A fresh, verified read remains usable without disk cache. */
      }
      if (!_current(scope) || (_projectEpochs[prefix] ?? 0) != epoch) {
        try {
          if (_cache.read<Map>(key)?['write_token'] == token) await _cache.remove(key);
        } catch (_) {
          /* Best effort cleanup. */
        }
        throw const MultiBirdSessionChanged();
      }
      _scheduleCacheMaintenance();
    });
  }

  void _scheduleCacheMaintenance() {
    if (_closed) return;
    if (_cacheMaintenance != null) {
      _cacheMaintenanceAgain = true;
      return;
    }
    _cacheMaintenanceAgain = false;
    final task = Future<void>.microtask(() async {
      final rows = <({String key, Object? token, int bytes, String at})>[];
      for (final key in _cache.keysWithPrefix(cachePrefix)) {
        final raw = _cache.read<Map>(key);
        if (raw == null) continue;
        rows.add((key: key, token: raw['write_token'], bytes: utf8.encode(jsonEncode(raw)).length, at: raw['cached_at']?.toString() ?? ''));
      }
      rows.sort((a, b) => a.at.compareTo(b.at));
      var bytes = rows.fold<int>(0, (n, r) => n + r.bytes), count = rows.length;
      for (final row in rows) {
        if (_closed || count <= readBudget.cacheEntries && bytes <= readBudget.cacheBytes) break;
        await _serialize(row.key, () async {
          final current = _cache.read<Map>(row.key);
          // Do not evict a replacement that arrived after the accounting pass.
          if (current != null && current['write_token'] == row.token) await _cache.remove(row.key);
        });
        bytes -= row.bytes;
        count--;
      }
    });
    _cacheMaintenance = task;
    unawaited(
      task.catchError((Object _) {}).whenComplete(() {
        if (identical(_cacheMaintenance, task)) _cacheMaintenance = null;
        if (_cacheMaintenanceAgain) _scheduleCacheMaintenance();
      }),
    );
  }

  Future<void> trimReadCache() async {
    await _cacheMaintenance?.catchError((Object _) {});
    _scheduleCacheMaintenance();
    await _cacheMaintenance?.catchError((Object _) {});
  }

  Future<T> _serialize<T>(String key, Future<T> Function() action) async {
    final prior = _writes[key] ?? Future<void>.value();
    final task = prior.then((_) => action());
    final barrier = task.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _writes[key] = barrier;
    try {
      return await task;
    } finally {
      _writes.removeWhere((entryKey, value) => entryKey == key && identical(value, barrier));
    }
  }

  @override
  Future<void> invalidateProject(String deviceId, String projectId, {int? minimumProjectVersion}) {
    if (_closed) return Future<void>.value();
    final prefix = projectCachePrefix(deviceId, projectId);
    _projectEpochs[prefix] = (_projectEpochs[prefix] ?? 0) + 1;
    _readLimiter.drain();
    _lastSummaries.removeWhere((key, _) => key.$2.startsWith(prefix));
    if (minimumProjectVersion != null && minimumProjectVersion > (_minimumVersions[prefix] ?? 0)) _minimumVersions[prefix] = minimumProjectVersion;
    final previous = _invalidations[prefix] ?? Future<void>.value();
    final task = previous.catchError((Object _) {}).then((_) async {
      final keys = {..._cache.keysWithPrefix(prefix), ..._writes.keys.where((key) => key.startsWith(prefix))};
      await Future.wait(keys.map((key) => _serialize(key, () => _cache.remove(key))));
    });
    _invalidations[prefix] = task;
    return task.whenComplete(() {
      if (identical(_invalidations[prefix], task)) _invalidations.remove(prefix);
    });
  }

  void _onChange(AppDataChange change) {
    if (change.affects(AppDataResource.cache)) resetForSessionChange();
    Future<void>? invalidation;
    if (change is ProjectFilesChanged) {
      invalidation = invalidateProject(change.deviceId, change.projectId, minimumProjectVersion: change.version);
    } else if (change is RecognitionFactsChanged) {
      invalidation = invalidateProject(change.deviceId, change.projectId);
    } else if (change is AnalysisCompleted) {
      invalidation = invalidateProject(change.deviceId, change.projectId);
    } else if (change is ReviewDecisionChanged && change.projectId != null) {
      invalidation = invalidateProject(change.deviceId, change.projectId!);
    } else if (change is BatchReviewDecisionChanged) {
      invalidation = invalidateProject(change.deviceId, change.projectId);
    }
    if (invalidation != null) unawaited(invalidation.catchError((Object _) {}));
  }

  @override
  void resetForSessionChange() {
    _epoch++;
    _readLimiter.drain();
    _caps.clear();
    _lastAccepted.clear();
    _lastSummaries.clear();
    _journal.wake();
  }

  @override
  Future<void> dispose() async {
    _closed = true;
    _epoch++;
    _readLimiter.drain();
    await _cacheMaintenance?.catchError((Object _) {});
    await _changes?.cancel();
    await _refreshes?.cancel();
    await Future.wait([..._writes.values, ..._invalidations.values.map((f) => f.catchError((Object _) {}))]);
    await Future.wait(_activeDecisions.map((f) => f.then<void>((_) {}, onError: (Object _, StackTrace _) {})));
    await Future.wait(_localTasks.toList());
    await _synchronizingDecisions?.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _projectWrites.unregisterProjectGuard(this);
    await _journal.dispose();
    _caps.clear();
    _lastAccepted.clear();
    _lastSummaries.clear();
  }

  @override
  MultiBirdPendingWrite? pendingDecision(String projectId, String fileId) {
    final scope = _capture();
    return _journal.read(scope.device, projectId, fileId).active?.view;
  }

  Future<void> _recordDecision(
    MultiBirdDecisionIntent intent, {
    bool rejected = false,
    MultiBirdDecisionReceipt? receipt,
    MultiBirdDelivery? delivery,
    int? attempts,
    DateTime? retryAt,
    int? statusCode,
    String? errorCode,
    bool autoRetry = true,
    bool? requiresFreshCheck,
    String? undoOf,
  }) {
    final b = intent.baseline;
    final old = _journal.read(b.deviceId, b.projectId, b.fileId).active;
    return _journal.setActive(
      MultiBirdJournalEntry(
        intent: intent,
        delivery:
            delivery ??
            (receipt != null
                ? MultiBirdDelivery.confirmed
                : rejected
                ? MultiBirdDelivery.conflict
                : old?.delivery ?? MultiBirdDelivery.unsent),
        sequence: old?.sequence ?? _journal.nextSequence(b.deviceId, b.projectId),
        createdAt: old?.createdAt ?? _now().toUtc(),
        attempts: attempts ?? old?.attempts ?? 0,
        receipt: receipt,
        retryAt: retryAt,
        statusCode: statusCode,
        errorCode: errorCode,
        autoRetry: autoRetry,
        requiresFreshCheck: requiresFreshCheck ?? old?.requiresFreshCheck ?? false,
        undoOf: undoOf ?? old?.undoOf,
      ),
    );
  }

  @override
  Future<void> clearRejectedDecision(MultiBirdDecisionIntent intent) async {
    final scope = _capture();
    _checkIdentity(intent.baseline, scope.device, intent.baseline.projectId, intent.baseline.fileId);
    await _serializeLocal(scope, intent.baseline.projectId, () async {
      _ensure(scope);
      final old = pendingDecision(intent.baseline.projectId, intent.baseline.fileId);
      if (old == null) return;
      if (old.intent.key != intent.key || !old.rejected) throw const MultiBirdWriteUnavailable('上次请求结果未确认，请先使用原请求重试');
      await _journal.clearActive(intent);
    });
  }

  @override
  Future<MultiBirdDecisionResult> submitDecision(MultiBirdDecisionIntent intent, {bool background = false}) {
    final scope = _capture();
    final before = intent.baseline;
    _checkIdentity(before, scope.device, before.projectId, before.fileId);
    final task = _projectWrites.serializeSubjectProject(scope.device, before.projectId, () async {
      _ensure(scope);
      if (!scope.connected) throw const MultiBirdSessionUnavailable();
      final fingerprint = jsonEncode(intent.toJson());
      final pending = pendingDecision(before.projectId, before.fileId);
      final stored = _journal.read(scope.device, before.projectId, before.fileId).active;
      if (background && stored != null && (stored.delivery == MultiBirdDelivery.conflict || !stored.autoRetry || stored.retryAt?.isAfter(_now()) == true || _authBlocked[scope.device] == scope)) {
        throw const MultiBirdWriteUnavailable('等待下一次同步或人工处理');
      }
      final completed = _decisionResults[(scope.device, intent.key)];
      if (completed != null && pending == null) {
        if (completed.fingerprint != fingerprint) throw const MultiBirdWriteUnavailable('请求标识已用于其他修改');
        return completed.result;
      }
      final archived = _journal.read(scope.device, before.projectId, before.fileId).lastApplied;
      if (pending == null && archived?.intent.key == intent.key) {
        if (jsonEncode(archived!.intent.toJson()) != fingerprint) throw const MultiBirdWriteUnavailable('请求标识已用于其他修改');
        return MultiBirdDecisionResult(archived.receipt!, needsRefresh: true);
      }
      if (pending != null && jsonEncode(pending.intent.toJson()) != fingerprint) throw const MultiBirdWriteUnavailable('这张照片有待确认的逐鸟修改，请先处理上次请求');
      if (pending?.rejected == true) throw const MultiBirdWriteUnavailable('上次请求已被拒绝，请刷新结果后重新确认草稿');
      if (pending == null) {
        if (_projectWrites.readAll().any((p) => p.deviceId == scope.device && (p.projectId == before.projectId || p.projectId == null))) throw const MultiBirdWriteUnavailable('请先完成当前项目的照片同步，再修改鸟种');
        final caps = await _capabilities(scope, true);
        _ensure(scope);
        if (!caps.subjectDecision) throw const MultiBirdWriteUnavailable('当前盒子不支持逐鸟修改');
        // Journal must be durable before POST. It is never sent by legacy sync.
        await _recordDecision(intent);
        _ensure(scope);
      }
      if (stored?.delivery == MultiBirdDelivery.unsent) {
        await _checkQueuedSnapshot(scope, intent);
        _ensure(scope);
      }
      MultiBirdDecisionReceipt receipt;
      if (pending?.receipt != null) {
        receipt = pending!.receipt!;
      } else {
        final attempt = (_journal.read(scope.device, before.projectId, before.fileId).active?.attempts ?? 0) + 1;
        await _recordDecision(intent, delivery: MultiBirdDelivery.resultUnknown, attempts: attempt);
        _ensure(scope);
        try {
          receipt = await _api.decide(intent);
          _validateReceipt(intent, receipt);
        } on ApiException catch (error) {
          // Only definitive pre-commit errors permit a new intent. Timeouts,
          // 5xx, malformed replies and auth recovery retain the original key.
          final rejected = const {400, 404, 409, 410, 422}.contains(error.statusCode) && error.code != 'IDEMPOTENCY_KEY_REUSED';
          if (error.statusCode == 401 || error.statusCode == 403) _authBlocked[scope.device] = scope;
          final retryable = error.isTransportFailure || error.statusCode == 408 || error.statusCode == 429 || error.statusCode != null && error.statusCode! >= 500;
          await _recordDecision(
            intent,
            delivery: rejected ? MultiBirdDelivery.conflict : MultiBirdDelivery.resultUnknown,
            retryAt: retryable ? _now().add(Duration(seconds: (2 << (attempt - 1).clamp(0, 7)).clamp(2, 300))) : null,
            statusCode: error.statusCode,
            errorCode: error.code,
            autoRetry: !rejected && (retryable || error.statusCode == 401 || error.statusCode == 403),
          );
          _ensure(scope);
          rethrow;
        } catch (_) {
          await _recordDecision(intent, delivery: MultiBirdDelivery.resultUnknown, autoRetry: false, errorCode: 'UNVERIFIED_REPLY');
          _ensure(scope);
          rethrow;
        }
        await _recordDecision(intent, receipt: receipt);
      }
      _ensure(scope);
      final value = receipt.snapshot;
      final prefix = projectCachePrefix(scope.device, before.projectId);
      final snapshotKey = snapshotCacheKey(scope.device, before.projectId, before.fileId);
      final known = _lastAccepted[(scope, snapshotKey)] ?? _cached(scope, before.projectId, before.fileId, null)?.snapshot;
      if (known != null) _lastAccepted[(scope, snapshotKey)] = known;
      var needsRefresh = false;
      await invalidateProject(scope.device, before.projectId, minimumProjectVersion: value.projectVersion);
      _ensure(scope);
      try {
        final persisted = await _persist(scope, prefix, _projectEpochs[prefix] ?? 0, snapshotKey, value);
        needsRefresh = !persisted;
      } on MultiBirdStaleSnapshot {
        // An immutable replay receipt can predate a re-run. Never roll back N1.
        needsRefresh = true;
      } on ProtocolCompatibilityException {
        needsRefresh = true;
      }
      _ensure(scope);
      changeBus?.publishChange(RecognitionFactsChanged(deviceId: scope.device, projectId: before.projectId, fileIds: {before.fileId}));
      try {
        await _journal.complete(_journal.read(scope.device, before.projectId, before.fileId).active!);
      } on Object {
        needsRefresh = true;
      }
      _ensure(scope);
      changeBus?.publishChange(MultiBirdDecisionApplied(deviceId: scope.device, projectId: before.projectId, fileId: before.fileId, photoVersion: value.photoVersion, operationId: receipt.operationId));
      final result = MultiBirdDecisionResult(receipt, needsRefresh: needsRefresh);
      _decisionResults[(scope.device, intent.key)] = (fingerprint: fingerprint, result: result);
      if (_decisionResults.length > 64) _decisionResults.remove(_decisionResults.keys.first);
      return result;
    });
    _activeDecisions.add(task);
    return task.whenComplete(() => _activeDecisions.remove(task));
  }

  static void _validateReceipt(MultiBirdDecisionIntent intent, MultiBirdDecisionReceipt receipt) {
    final before = intent.baseline, after = receipt.snapshot;
    _checkIdentity(after, before.deviceId, before.projectId, before.fileId);
    void require(bool value) {
      if (!value) throw const ProtocolCompatibilityException('decision.receipt', '逐鸟回执与原请求或事务规则不一致');
    }

    require(after.revision == before.revision && after.photoVersion == before.photoVersion + 1 && after.snapshotVersion == before.snapshotVersion + 1 && after.projectVersion > before.projectVersion);
    final old = before.toJson()
      ..remove('subjects')
      ..remove('photo_version')
      ..remove('snapshot_version')
      ..remove('project_version');
    final next = after.toJson()
      ..remove('subjects')
      ..remove('photo_version')
      ..remove('snapshot_version')
      ..remove('project_version');
    require(jsonEncode(old) == jsonEncode(next) && before.subjects.length == after.subjects.length);
    for (final subject in before.subjects) {
      final updated = after.subject(subject.id);
      require(updated != null);
      if (subject.id != intent.subjectId) {
        require(jsonEncode(subject.toJson()) == jsonEncode(updated!.toJson()));
        continue;
      }
      require(updated!.version == subject.version + 1 && updated.humanDecision.speciesId == intent.speciesId && updated.humanDecision.species == intent.species);
      final a = subject.toJson()
        ..remove('human_decision')
        ..remove('subject_version');
      final b = updated.toJson()
        ..remove('human_decision')
        ..remove('subject_version');
      require(jsonEncode(a) == jsonEncode(b));
    }
  }

  Future<T> _serializeLocal<T>(_Session scope, String project, Future<T> Function() action) {
    final task = _projectWrites.serializeSubjectProject(scope.device, project, action);
    final barrier = task.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _localTasks.add(barrier);
    unawaited(barrier.whenComplete(() => _localTasks.remove(barrier)));
    return task;
  }

  MultiBirdCapabilities? _cachedCapabilities(_Session scope) {
    try {
      final raw = _cache.read<Map>(_capabilityKey(scope.device));
      if (raw == null || raw['cache_version'] != 1) return null;
      final age = _now().difference(DateTime.parse(raw['cached_at'] as String));
      if (age.isNegative || age > snapshotMaxAge) return null;
      return MultiBirdCapabilities.fromApiData(Map<String, dynamic>.from(raw['data'] as Map));
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<void> get decisionChanges => _journal.changes;
  @override
  bool get canSynchronizeDecisions => !_closed && isConnected() && _api.baseUri != null && deviceId()?.isNotEmpty == true;
  @override
  List<MultiBirdPendingWrite> pendingDecisions() {
    final scope = _capture();
    final list = _journal.records(scope.device, activeOnly: true).map((r) => r.value.active).nonNulls.toList();
    list.sort((a, b) {
      final project = a.intent.baseline.projectId.compareTo(b.intent.baseline.projectId);
      return project != 0
          ? project
          : a.sequence != b.sequence
          ? a.sequence.compareTo(b.sequence)
          : a.intent.key.compareTo(b.intent.key);
    });
    return List.unmodifiable(list.map((e) => e.view));
  }

  @override
  MultiBirdPendingWrite? lastAppliedDecision(String projectId, String fileId) {
    final scope = _capture();
    return _journal.read(scope.device, projectId, fileId).lastApplied?.view;
  }

  @override
  bool hasPendingProject(String? projectId) => _journal.blocksProject(_capture().device, projectId);
  @override
  Future<MultiBirdPendingWrite> queueDecision(MultiBirdDecisionIntent intent) {
    final scope = _capture();
    _checkIdentity(intent.baseline, scope.device, intent.baseline.projectId, intent.baseline.fileId);
    return _serializeLocal(scope, intent.baseline.projectId, () async {
      _ensure(scope);
      return _queueLocked(scope, intent);
    });
  }

  Future<MultiBirdPendingWrite> _queueLocked(_Session scope, MultiBirdDecisionIntent intent, {String? undoOf}) async {
    final b = intent.baseline;
    final old = _journal.read(scope.device, b.projectId, b.fileId).active;
    if (old != null) {
      if (jsonEncode(old.intent.toJson()) == jsonEncode(intent.toJson())) return old.view;
      throw const MultiBirdWriteUnavailable('这张照片已有待处理的逐鸟修改，请先同步或撤销');
    }
    if (_projectWrites.readAll().any((e) => e.deviceId == scope.device && (e.projectId == b.projectId || e.projectId == null))) throw const MultiBirdWriteUnavailable('请先完成当前项目的照片同步，再保存逐鸟修改');
    final caps = _caps[scope]?.value ?? _cachedCapabilities(scope);
    if (caps?.subjectDecision != true || caps!.classificationPolicyVersion != b.classificationPolicyVersion) throw const MultiBirdWriteUnavailable('没有可核对的逐鸟修改能力，请连接盒子重新加载照片');
    final saved = _cached(scope, b.projectId, b.fileId, b.photoVersion)?.snapshot;
    final known = _lastAccepted[(scope, snapshotCacheKey(scope.device, b.projectId, b.fileId))];
    final source = saved ?? (scope.connected ? known : null);
    final actual = source == null ? null : (source.toJson()..remove('project_version'));
    final expected = b.toJson()..remove('project_version');
    if (source == null || jsonEncode(actual) != jsonEncode(expected)) throw const MultiBirdWriteUnavailable('没有匹配的离线识别结果，请重新加载照片');
    await _recordDecision(intent, delivery: MultiBirdDelivery.unsent, attempts: 0, requiresFreshCheck: true, undoOf: undoOf);
    _ensure(scope);
    return pendingDecision(b.projectId, b.fileId)!;
  }

  @override
  Future<void> cancelDecision(MultiBirdDecisionIntent intent) {
    final scope = _capture();
    final b = intent.baseline;
    _checkIdentity(b, scope.device, b.projectId, b.fileId);
    return _serializeLocal(scope, b.projectId, () async {
      _ensure(scope);
      final old = _journal.read(scope.device, b.projectId, b.fileId).active;
      if (old == null) throw const MultiBirdWriteUnavailable('这份修改已处理，请刷新；已同步内容需要撤销上次修改');
      if (old.intent.key != intent.key || !old.view.canCancel) throw const MultiBirdWriteUnavailable('请求可能已提交，请先确认结果，再撤销已同步的修改');
      await _journal.clearActive(intent);
      _ensure(scope);
    });
  }

  Future<void> _checkQueuedSnapshot(_Session scope, MultiBirdDecisionIntent intent) async {
    final b = intent.baseline;
    try {
      final caps = await _capabilities(scope, true);
      _ensure(scope);
      if (!caps.subjectDecision) {
        await _recordDecision(intent, delivery: MultiBirdDelivery.conflict, autoRetry: false, errorCode: 'SUBJECT_READ_ONLY');
        throw const MultiBirdWriteUnavailable('盒子已关闭逐鸟修改，草稿已保留');
      }
      final fresh = await _api.snapshot(b.fileId);
      _ensure(scope);
      _checkIdentity(fresh, scope.device, b.projectId, b.fileId);
      final target = fresh.subject(intent.subjectId);
      if (fresh.revision != b.revision ||
          fresh.photoVersion != b.photoVersion ||
          fresh.snapshotVersion != b.snapshotVersion ||
          target == null ||
          jsonEncode(target.toJson()) != jsonEncode(b.subject(intent.subjectId)!.toJson()) ||
          fresh.classificationPolicyVersion != b.classificationPolicyVersion) {
        await _recordDecision(intent, delivery: MultiBirdDelivery.conflict, autoRetry: false, errorCode: 'LOCAL_SNAPSHOT_CHANGED');
        throw const MultiBirdWriteUnavailable('识别或照片版本已变化，草稿保留，请重新确认目标');
      }
    } on ApiException catch (error) {
      final conflict = const {400, 404, 409, 410, 422}.contains(error.statusCode);
      if (error.statusCode == 401 || error.statusCode == 403) _authBlocked[scope.device] = scope;
      await _recordDecision(
        intent,
        delivery: conflict ? MultiBirdDelivery.conflict : MultiBirdDelivery.unsent,
        retryAt: conflict ? null : _now().add(const Duration(seconds: 30)),
        statusCode: error.statusCode,
        errorCode: error.code,
        autoRetry: !conflict,
      );
      _ensure(scope);
      rethrow;
    } on ProtocolCompatibilityException {
      await _recordDecision(intent, delivery: MultiBirdDelivery.unsent, autoRetry: false, errorCode: 'UNVERIFIED_PREFLIGHT');
      _ensure(scope);
      rethrow;
    }
  }

  @override
  Future<MultiBirdSyncReport> synchronizeDecisions({bool force = false}) {
    final running = _synchronizingDecisions;
    if (running != null) return running;
    final task = _synchronizeDecisions(force);
    _synchronizingDecisions = task;
    return task.whenComplete(() {
      if (identical(_synchronizingDecisions, task)) _synchronizingDecisions = null;
    });
  }

  Future<MultiBirdSyncReport> _synchronizeDecisions(bool force) async {
    if (!canSynchronizeDecisions) {
      if (_closed || deviceId()?.isNotEmpty != true) return const MultiBirdSyncReport();
      final local = pendingDecisions();
      return MultiBirdSyncReport(remaining: local.length, conflicts: local.where((e) => e.rejected).length);
    }
    final scope = _capture();
    var applied = 0;
    final blocked = <String>{};
    DateTime? nextRetry;
    for (final view in pendingDecisions()) {
      if (!_current(scope)) break;
      final b = view.intent.baseline;
      if (_journal.isLegacy(scope.device, b.projectId, b.fileId)) {
        try {
          await _serializeLocal(scope, b.projectId, () async {
            _ensure(scope);
            await _journal.migrateLegacy(scope.device, b.projectId, b.fileId);
            _ensure(scope);
          });
        } catch (_) {
          blocked.add(b.projectId);
          if (_current(scope)) nextRetry = _now().add(const Duration(seconds: 30));
          continue;
        }
      }
      final entry = _journal.read(scope.device, b.projectId, b.fileId).active;
      if (entry == null || blocked.contains(b.projectId)) continue;
      if (entry.delivery == MultiBirdDelivery.conflict || !entry.autoRetry || !force && _authBlocked[scope.device] == scope) {
        blocked.add(b.projectId);
        continue;
      }
      if (!force && entry.retryAt?.isAfter(_now()) == true) {
        if (nextRetry == null || entry.retryAt!.isBefore(nextRetry)) nextRetry = entry.retryAt;
        blocked.add(b.projectId);
        continue;
      }
      try {
        await submitDecision(entry.intent, background: !force);
        applied++;
      } catch (error) {
        blocked.add(b.projectId);
        if (!_current(scope)) break;
        final retained = _journal.read(scope.device, b.projectId, b.fileId).active;
        if (retained?.autoRetry == true && retained?.delivery != MultiBirdDelivery.conflict && _authBlocked[scope.device] != scope) {
          final retry = retained?.retryAt ?? _now().add(const Duration(seconds: 30));
          if (nextRetry == null || retry.isBefore(nextRetry)) nextRetry = retry;
        }
        if (error is ApiException && (error.statusCode == 401 || error.statusCode == 403)) break;
      }
    }
    if (!_current(scope)) return MultiBirdSyncReport(applied: applied);
    final remaining = pendingDecisions();
    return MultiBirdSyncReport(applied: applied, remaining: remaining.length, conflicts: remaining.where((r) => r.rejected).length, nextRetryAt: nextRetry);
  }

  @override
  Future<MultiBirdDecisionResult> undoLastDecision(String projectId, String fileId) => _undoLastDecision(projectId, fileId);

  @override
  Future<MultiBirdDecisionResult> undoConfirmedBird(String projectId, String fileId, MultiBirdHistoryEvent event) => _undoLastDecision(projectId, fileId, expected: event);

  Future<MultiBirdDecisionResult> _undoLastDecision(String projectId, String fileId, {MultiBirdHistoryEvent? expected}) async {
    final scope = _capture();
    if (!scope.connected) throw const MultiBirdWriteUnavailable('已同步修改需要连接原盒子后才能撤销');
    final intent = await _serializeLocal(scope, projectId, () async {
      _ensure(scope);
      final record = _journal.read(scope.device, projectId, fileId);
      final last = record.lastApplied;
      if (last == null || last.undoOf != null) throw const MultiBirdWriteUnavailable('没有可撤销的逐鸟修改');
      if (expected != null && !last.view.matchesUndo(expected)) throw const MultiBirdWriteUnavailable('最近修改已变化，请重新核对修改记录');
      if (record.active != null) {
        if (expected == null && record.active!.undoOf == last.intent.key) return record.active!.intent;
        throw const MultiBirdWriteUnavailable('请先处理当前待同步修改');
      }
      final fresh = await read(projectId, fileId, forceRefresh: true);
      _ensure(scope);
      final snapshot = fresh.snapshot;
      final target = snapshot?.subject(last.intent.subjectId);
      final accepted = last.receipt!.snapshot.subject(last.intent.subjectId)!;
      if (fresh.source != MultiBirdReadSource.remote ||
          snapshot == null ||
          expected != null && snapshot.photoVersion != expected.photoVersion ||
          snapshot.revision != last.intent.baseline.revision ||
          target == null ||
          target.version != accepted.version ||
          jsonEncode(target.humanDecision.toJson()) != jsonEncode(accepted.humanDecision.toJson())) {
        throw const MultiBirdWriteUnavailable('目标已有更新或已重新识别，不能覆盖后续修改；请打开照片核对');
      }
      final before = last.intent.baseline.subject(last.intent.subjectId)!.humanDecision;
      final undo = MultiBirdDecisionIntent(baseline: snapshot, subjectId: target.id, speciesId: before.speciesId, species: before.species);
      await _queueLocked(scope, undo, undoOf: last.intent.key);
      return undo;
    });
    _ensure(scope);
    return submitDecision(intent);
  }

  @override
  Future<MultiBirdHistoryPage> history(String projectId, String fileId, {int after = 0, int? through, int pageSize = 50}) async {
    _id(projectId);
    _id(fileId);
    if (after < 0 || pageSize < 1 || pageSize > 100 || through != null && through < after) throw ArgumentError('无效的历史游标');
    final scope = _capture();
    if (!scope.connected) throw const MultiBirdSessionUnavailable();
    final caps = await _capabilities(scope, false);
    _ensure(scope);
    if (!caps.history) throw const MultiBirdHistoryUnsupported();
    final page = await _readLimiter.run(() => _current(scope), () => _api.history(fileId, after: after, through: through, pageSize: pageSize));
    _ensure(scope);
    if (page.deviceId != scope.device ||
        page.projectId != projectId ||
        page.fileId != fileId ||
        through != null && page.through != through ||
        page.through < after ||
        page.items.any((e) => e.sequence <= after) ||
        page.items.length > pageSize ||
        page.items.isEmpty && page.next != after) {
      throw const ProtocolCompatibilityException('history.query', '历史回包与请求窗口不一致');
    }
    return page;
  }
}
