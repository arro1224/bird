import 'dart:async';
import 'dart:convert';
import 'package:aves/bird_companion/core/storage/local_cache.dart';
import '../domain/multi_bird_actions.dart';
import '../domain/multi_bird_models.dart';

class MultiBirdJournalEntry {
  const MultiBirdJournalEntry({
    required this.intent,
    required this.delivery,
    required this.sequence,
    required this.createdAt,
    this.attempts = 0,
    this.receipt,
    this.retryAt,
    this.statusCode,
    this.errorCode,
    this.undoOf,
    this.autoRetry = true,
    this.requiresFreshCheck = false,
  });
  final MultiBirdDecisionIntent intent;
  final MultiBirdDelivery delivery;
  final int sequence, attempts;
  final DateTime createdAt;
  final MultiBirdDecisionReceipt? receipt;
  final DateTime? retryAt;
  final int? statusCode;
  final String? errorCode, undoOf;
  final bool autoRetry, requiresFreshCheck;
  MultiBirdPendingWrite get view => MultiBirdPendingWrite(intent, rejected: delivery == MultiBirdDelivery.conflict, receipt: receipt, delivery: delivery, attempts: attempts, retryAt: retryAt, errorCode: errorCode, undoOf: undoOf);
  Map<String, dynamic> toJson() => {
    'intent': intent.toJson(),
    'delivery': delivery.name,
    'sequence': sequence,
    'created_at': createdAt.toUtc().toIso8601String(),
    'attempts': attempts,
    'receipt': receipt?.toJson(),
    'retry_at': retryAt?.toUtc().toIso8601String(),
    'status_code': statusCode,
    'error_code': errorCode,
    'undo_of': undoOf,
    'auto_retry': autoRetry,
    'requires_fresh_check': requiresFreshCheck,
  };
  factory MultiBirdJournalEntry.fromJson(Object? raw) {
    final json = _object(raw);
    _fields(json, {'intent', 'delivery', 'sequence', 'created_at', 'attempts', 'receipt', 'retry_at', 'status_code', 'error_code', 'undo_of', 'auto_retry', 'requires_fresh_check'});
    final delivery = MultiBirdDelivery.values.singleWhere((e) => e.name == json['delivery']);
    final entry = MultiBirdJournalEntry(
      intent: MultiBirdDecisionIntent.fromJson(_object(json['intent'])),
      delivery: delivery,
      sequence: _integer(json['sequence']),
      createdAt: _date(json['created_at']),
      attempts: _integer(json['attempts']),
      receipt: json['receipt'] == null ? null : MultiBirdDecisionReceipt.fromJson(_object(json['receipt'])),
      retryAt: json['retry_at'] == null ? null : _date(json['retry_at']),
      statusCode: json['status_code'] as int?,
      errorCode: json['error_code'] as String?,
      undoOf: json['undo_of'] as String?,
      autoRetry: json['auto_retry'] as bool,
      requiresFreshCheck: json['requires_fresh_check'] as bool,
    );
    if ((delivery == MultiBirdDelivery.confirmed || delivery == MultiBirdDelivery.applied) != (entry.receipt != null) ||
        (delivery == MultiBirdDelivery.resultUnknown || delivery == MultiBirdDelivery.confirmed || delivery == MultiBirdDelivery.applied) && entry.attempts == 0 ||
        delivery == MultiBirdDelivery.unsent && entry.attempts != 0 ||
        entry.statusCode != null && (entry.statusCode! < 400 || entry.statusCode! > 599)) {
      throw StateError('Invalid delivery record');
    }
    return entry;
  }
}

class MultiBirdJournalEnvelope {
  const MultiBirdJournalEnvelope({this.active, this.lastApplied});
  final MultiBirdJournalEntry? active, lastApplied;
  Map<String, dynamic> toJson() => {'journal_version': 2, 'active': active?.toJson(), 'last_applied': lastApplied?.toJson()};
}

/// Same key as MB4, atomically upgraded to v2 in one Hive put. Old clients
/// reject the unknown version instead of replaying it as a photo decision.
class MultiBirdDecisionJournal {
  MultiBirdDecisionJournal(this.cache, this.validateReceipt);
  final LocalCache cache;
  final void Function(MultiBirdDecisionIntent, MultiBirdDecisionReceipt) validateReceipt;
  static const prefix = 'multibird:online-decision:v1:';
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;
  void wake() {
    if (!_changes.isClosed) _changes.add(null);
  }

  static String _part(String value) => base64Url.encode(utf8.encode(value));
  static String devicePrefix(String device) => '$prefix${_part(device)}:';
  static String projectPrefix(String device, String project) => '${devicePrefix(device)}${_part(project)}:';
  static String key(String device, String project, String file) => '${projectPrefix(device, project)}${_part(file)}';
  MultiBirdJournalEnvelope read(String device, String project, String file) {
    try {
      final raw = cache.read<Object?>(key(device, project, file));
      if (raw == null) return const MultiBirdJournalEnvelope();
      final json = _object(raw);
      MultiBirdJournalEnvelope result;
      if (json['journal_version'] == 1) {
        _fields(json, {'journal_version', 'intent', 'rejected', 'receipt'});
        final intent = MultiBirdDecisionIntent.fromJson(_object(json['intent']));
        final receipt = json['receipt'] == null ? null : MultiBirdDecisionReceipt.fromJson(_object(json['receipt']));
        final rejected = json['rejected'] as bool;
        if (rejected && receipt != null) throw StateError('Invalid legacy record');
        result = MultiBirdJournalEnvelope(
          active: MultiBirdJournalEntry(
            intent: intent,
            delivery: receipt != null
                ? MultiBirdDelivery.confirmed
                : rejected
                ? MultiBirdDelivery.conflict
                : MultiBirdDelivery.resultUnknown,
            sequence: 0,
            createdAt: DateTime.utc(1970),
            attempts: 1,
            receipt: receipt,
            autoRetry: !rejected,
          ),
        );
      } else {
        _fields(json, {'journal_version', 'active', 'last_applied'});
        if (json['journal_version'] != 2) throw StateError('Unknown journal version');
        result = MultiBirdJournalEnvelope(active: json['active'] == null ? null : MultiBirdJournalEntry.fromJson(json['active']), lastApplied: json['last_applied'] == null ? null : MultiBirdJournalEntry.fromJson(json['last_applied']));
      }
      for (final entry in [result.active, result.lastApplied].nonNulls) {
        final baseline = entry.intent.baseline;
        if (baseline.deviceId != device || baseline.projectId != project || baseline.fileId != file) throw StateError('Wrong journal owner');
        if (entry.receipt != null) validateReceipt(entry.intent, entry.receipt!);
      }
      if (result.active?.delivery == MultiBirdDelivery.applied || result.lastApplied != null && result.lastApplied!.delivery != MultiBirdDelivery.applied) throw StateError('Invalid journal slot');
      return result;
    } catch (_) {
      throw const MultiBirdWriteUnavailable('本机逐鸟记录无法读取，已保留原记录，请联系维护人员');
    }
  }

  List<({String device, String project, String file, MultiBirdJournalEnvelope value})> records(String device, {String? project, bool activeOnly = false}) {
    final result = <({String device, String project, String file, MultiBirdJournalEnvelope value})>[];
    for (final path in cache.keysWithPrefix(project == null ? devicePrefix(device) : projectPrefix(device, project))) {
      try {
        final parts = path.substring(prefix.length).split(':');
        if (parts.length != 3) throw StateError('Invalid journal key');
        String decode(String value) => utf8.decode(base64Url.decode(value));
        final d = decode(parts[0]), p = decode(parts[1]), f = decode(parts[2]);
        if (d != device || project != null && p != project) throw StateError('Wrong journal key');
        if (activeOnly) {
          final raw = _object(cache.read<Object?>(path));
          if (raw['journal_version'] == 2) {
            _fields(raw, {'journal_version', 'active', 'last_applied'});
            // Completed archives do not participate in the write lane. Avoid
            // decoding two full snapshots per archived photo on every frame.
            if (raw['active'] == null) continue;
          }
        }
        result.add((device: d, project: p, file: f, value: read(d, p, f)));
      } catch (_) {
        throw const MultiBirdWriteUnavailable('本机逐鸟记录无法读取，已停止自动重放并保留资料');
      }
    }
    return result;
  }

  int nextSequence(String device, String project) {
    var maximum = 0;
    for (final record in records(device, project: project, activeOnly: true)) {
      for (final entry in [record.value.active, record.value.lastApplied].nonNulls) {
        if (entry.sequence > maximum) maximum = entry.sequence;
      }
    }
    return maximum + 1;
  }

  bool blocksProject(String device, String? project) {
    try {
      return records(device, project: project, activeOnly: true).any((r) => r.value.active != null);
    } catch (_) {
      return true;
    }
  }

  Future<void> write(String device, String project, String file, MultiBirdJournalEnvelope value) async {
    await cache.write(key(device, project, file), value.toJson());
    if (!_changes.isClosed) _changes.add(null);
  }

  bool isLegacy(String device, String project, String file) {
    final raw = cache.read<Object?>(key(device, project, file));
    return raw is Map && raw['journal_version'] == 1;
  }

  Future<void> migrateLegacy(String device, String project, String file) async {
    if (isLegacy(device, project, file)) await write(device, project, file, read(device, project, file));
  }

  Future<void> setActive(MultiBirdJournalEntry entry) {
    final b = entry.intent.baseline;
    final old = read(b.deviceId, b.projectId, b.fileId);
    if (old.active != null && jsonEncode(old.active!.intent.toJson()) != jsonEncode(entry.intent.toJson())) throw const MultiBirdWriteUnavailable('原请求尚未处理，不能替换请求内容');
    return write(b.deviceId, b.projectId, b.fileId, MultiBirdJournalEnvelope(active: entry, lastApplied: old.lastApplied));
  }

  Future<void> clearActive(MultiBirdDecisionIntent intent) {
    final b = intent.baseline, old = read(intent.baseline.deviceId, intent.baseline.projectId, intent.baseline.fileId);
    if (old.active != null && old.active!.intent.key != intent.key) throw const MultiBirdWriteUnavailable('待处理请求已变化，请刷新后重试');
    return write(b.deviceId, b.projectId, b.fileId, MultiBirdJournalEnvelope(lastApplied: old.lastApplied));
  }

  Future<void> complete(MultiBirdJournalEntry entry) {
    final b = entry.intent.baseline;
    return write(
      b.deviceId,
      b.projectId,
      b.fileId,
      MultiBirdJournalEnvelope(
        lastApplied: MultiBirdJournalEntry(
          intent: entry.intent,
          delivery: MultiBirdDelivery.applied,
          sequence: entry.sequence,
          createdAt: entry.createdAt,
          attempts: entry.attempts,
          receipt: entry.receipt,
          undoOf: entry.undoOf,
          autoRetry: false,
        ),
      ),
    );
  }

  Future<void> dispose() => _changes.close();
}

Map<String, dynamic> _object(Object? raw) {
  if (raw is! Map || raw.keys.any((e) => e is! String)) throw StateError('Expected journal object');
  return Map<String, dynamic>.from(raw);
}

void _fields(Map<String, dynamic> json, Set<String> fields) {
  if (json.keys.toSet().difference(fields).isNotEmpty || fields.difference(json.keys.toSet()).isNotEmpty) throw StateError('Invalid journal fields');
}

int _integer(Object? raw) {
  if (raw is! int || raw < 0 || raw > 9007199254740991) throw StateError('Invalid journal integer');
  return raw;
}

DateTime _date(Object? raw) {
  if (raw is! String || !raw.endsWith('Z')) throw StateError('Invalid journal time');
  final value = DateTime.parse(raw);
  if (value.toUtc().toIso8601String() != raw) throw StateError('Invalid journal time');
  return value;
}
