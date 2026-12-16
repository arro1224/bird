import 'dart:math';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'multi_bird_models.dart';

/// Immutable online intent. Retrying never changes its key, versions or body.
class MultiBirdDecisionIntent {
  MultiBirdDecisionIntent({required this.baseline, required this.subjectId, required this.speciesId, required this.species, String? key})
    : key = key ?? 'mb-${List.generate(24, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join()}' {
    final subject = baseline.subject(subjectId);
    if (subject == null || !subject.classification.canEditSpecies) throw const MultiBirdWriteUnavailable('该目标当前只读');
    if (this.key.isEmpty || this.key.length > 128 || this.key.trim() != this.key) throw ArgumentError('无效的请求标识');
    if (speciesId != null && (speciesId!.isEmpty || speciesId!.trim() != speciesId || species == null) || species != null && (species!.isEmpty || species!.trim() != species || species!.runes.length > 256)) {
      throw const ProtocolCompatibilityException('decision', '鸟种必须为规范名称或同时清空 ID 和名称');
    }
  }
  final MultiBirdSnapshot baseline;
  final String subjectId, key;
  final String? speciesId, species;
  Map<String, dynamic> get body => {
    'expected_recognition_revision': baseline.revision,
    'expected_subject_version': baseline.subject(subjectId)!.version,
    'expected_photo_version': baseline.photoVersion,
    'user_species_id': speciesId,
    'user_species': species,
  };
  Map<String, dynamic> toJson() => {'key': key, 'baseline': baseline.toJson(), 'subject_id': subjectId, 'user_species_id': speciesId, 'user_species': species};
  factory MultiBirdDecisionIntent.fromJson(Map<String, dynamic> json) {
    const fields = {'key', 'baseline', 'subject_id', 'user_species_id', 'user_species'};
    if (json.keys.toSet().difference(fields).isNotEmpty || fields.difference(json.keys.toSet()).isNotEmpty) throw const ProtocolCompatibilityException('decision.intent', '请求记录字段缺失或未知，不能改成恢复 AI 请求');
    return MultiBirdDecisionIntent(
      baseline: MultiBirdSnapshot.fromJson(Map<String, dynamic>.from(json['baseline'] as Map)),
      subjectId: json['subject_id'] as String,
      speciesId: json['user_species_id'] as String?,
      species: json['user_species'] as String?,
      key: json['key'] as String,
    );
  }
}

class MultiBirdPendingWrite {
  // Keep the public delivery name while inferring a stage for MB4 callers.
  // ignore: prefer_initializing_formals
  const MultiBirdPendingWrite(this.intent, {this.rejected = false, this.receipt, MultiBirdDelivery? delivery, this.attempts = 0, this.retryAt, this.errorCode, this.undoOf}) : _delivery = delivery;
  final MultiBirdDecisionIntent intent;
  final bool rejected;
  final MultiBirdDecisionReceipt? receipt;
  final MultiBirdDelivery? _delivery;
  final int attempts;
  final DateTime? retryAt;
  final String? errorCode, undoOf;
  MultiBirdDelivery get delivery =>
      _delivery ??
      (rejected
          ? MultiBirdDelivery.conflict
          : receipt != null
          ? MultiBirdDelivery.confirmed
          : MultiBirdDelivery.resultUnknown);
  bool get canCancel => delivery == MultiBirdDelivery.unsent || delivery == MultiBirdDelivery.conflict;

  bool matchesUndo(MultiBirdHistoryEvent event) {
    final snapshot = receipt?.snapshot;
    final before = intent.baseline.subject(intent.subjectId)?.humanDecision;
    final subject = snapshot?.subject(intent.subjectId);
    return undoOf == null &&
        receipt?.operationId == event.operationId &&
        snapshot?.fileId == event.fileId &&
        snapshot?.photoVersion == event.photoVersion &&
        snapshot?.revision == event.revision &&
        intent.subjectId == event.subjectId &&
        subject?.version == event.subjectVersion &&
        before?.speciesId == event.before.speciesId &&
        before?.species == event.before.species &&
        subject?.humanDecision.speciesId == event.after.speciesId &&
        subject?.humanDecision.species == event.after.species;
  }
}

enum MultiBirdDelivery { unsent, resultUnknown, confirmed, conflict, applied }

class MultiBirdSyncReport {
  const MultiBirdSyncReport({this.applied = 0, this.remaining = 0, this.conflicts = 0, this.nextRetryAt});
  final int applied, remaining, conflicts;
  final DateTime? nextRetryAt;
}

abstract interface class MultiBirdOfflineActions {
  Stream<void> get decisionChanges;
  bool get canSynchronizeDecisions;
  List<MultiBirdPendingWrite> pendingDecisions();
  MultiBirdPendingWrite? lastAppliedDecision(String projectId, String fileId);
  bool hasPendingProject(String? projectId);
  Future<MultiBirdPendingWrite> queueDecision(MultiBirdDecisionIntent intent);
  Future<void> cancelDecision(MultiBirdDecisionIntent intent);
  Future<MultiBirdSyncReport> synchronizeDecisions({bool force = false});
  Future<MultiBirdDecisionResult> undoLastDecision(String projectId, String fileId);
}

abstract interface class ConfirmedBirdUndoWriter {
  Future<MultiBirdDecisionResult> undoConfirmedBird(String projectId, String fileId, MultiBirdHistoryEvent event);
}

class MultiBirdDecisionResult {
  const MultiBirdDecisionResult(this.receipt, {this.needsRefresh = false});
  final MultiBirdDecisionReceipt receipt;
  final bool needsRefresh;
}

class MultiBirdWriteUnavailable implements Exception {
  const MultiBirdWriteUnavailable(this.message);
  final String message;
}

class MultiBirdHistoryUnsupported extends MultiBirdWriteUnavailable {
  const MultiBirdHistoryUnsupported() : super('当前盒子不支持逐鸟历史');
}

/// Separate from legacy photo writes and their offline operation enum.
abstract interface class MultiBirdActions {
  MultiBirdPendingWrite? pendingDecision(String projectId, String fileId);
  Future<MultiBirdDecisionResult> submitDecision(MultiBirdDecisionIntent intent);
  Future<void> clearRejectedDecision(MultiBirdDecisionIntent intent);
  Future<MultiBirdHistoryPage> history(String projectId, String fileId, {int after = 0, int? through, int pageSize = 50});
}
