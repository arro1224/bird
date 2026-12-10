import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'support.dart';

MultiBirdDecisionIntent intentFor({MultiBirdSnapshot? baseline, String? subjectId, String? name = '夜鹭', String? id = 'night-heron', String? key}) {
  final snapshot = baseline ?? testSnapshot();
  return MultiBirdDecisionIntent(baseline: snapshot, subjectId: subjectId ?? snapshot.subjects[1].id, speciesId: id, species: name, key: key);
}

MultiBirdDecisionReceipt receiptFor(MultiBirdDecisionIntent intent) {
  final json = intent.baseline.toJson();
  json['photo_version'] = intent.baseline.photoVersion + 1;
  json['snapshot_version'] = intent.baseline.snapshotVersion + 1;
  json['project_version'] = intent.baseline.projectVersion + 1;
  final subject = (json['subjects'] as List).cast<Map<String, dynamic>>().singleWhere((s) => s['subject_id'] == intent.subjectId);
  subject['subject_version'] = (subject['subject_version'] as int) + 1;
  subject['human_decision'] = {'user_species_id': intent.speciesId, 'user_species': intent.species, 'updated_at': '2026-12-09T09:00:00+08:00'};
  return MultiBirdDecisionReceipt.fromJson({'applied': true, 'operation_id': 'operation-${intent.key}', 'snapshot': json});
}

MultiBirdHistoryPage historyFixture(String id) => MultiBirdHistoryPage.fromJson(Map<String, dynamic>.from(fixtureValue(id)['data'] as Map));

class ActionApi extends FakeMultiBirdApi {
  final submitted = <MultiBirdDecisionIntent>[];
  final queries = <({int after, int? through, int size})>[];
  Future<MultiBirdDecisionReceipt> Function(MultiBirdDecisionIntent)? decideWith;
  Future<MultiBirdHistoryPage> Function(int after, int? through, int size)? historyWith;
  @override
  Future<MultiBirdDecisionReceipt> decide(MultiBirdDecisionIntent intent) async {
    submitted.add(intent);
    return decideWith == null ? receiptFor(intent) : decideWith!(intent);
  }

  @override
  Future<MultiBirdHistoryPage> history(String fileId, {required int after, int? through, required int pageSize}) async {
    queries.add((after: after, through: through, size: pageSize));
    return historyWith == null ? historyFixture('history_first_page') : historyWith!(after, through, pageSize);
  }
}

class ActionRepository implements MultiBirdRepository, MultiBirdActions {
  MultiBirdSnapshot value = testSnapshot();
  MultiBirdPendingWrite? pending;
  final submitted = <MultiBirdDecisionIntent>[];
  final queries = <({int after, int? through})>[];
  Future<MultiBirdDecisionResult> Function(MultiBirdDecisionIntent)? decideWith;
  Future<MultiBirdHistoryPage> Function(int after, int? through)? historyWith;
  bool failPending = false;
  @override
  MultiBirdPendingWrite? pendingDecision(String projectId, String fileId) {
    if (failPending) throw StateError('broken journal');
    return pending;
  }

  @override
  Future<MultiBirdDecisionResult> submitDecision(MultiBirdDecisionIntent intent) async {
    submitted.add(intent);
    pending ??= MultiBirdPendingWrite(intent);
    if (decideWith != null) return decideWith!(intent);
    final result = MultiBirdDecisionResult(receiptFor(intent));
    value = result.receipt.snapshot;
    pending = null;
    return result;
  }

  @override
  Future<void> clearRejectedDecision(MultiBirdDecisionIntent intent) async {
    if (pending?.rejected != true || pending?.intent.key != intent.key) throw StateError('not rejected');
    pending = null;
  }

  @override
  Future<MultiBirdReadResult> read(String projectId, String fileId, {bool forceRefresh = false, int? expectedPhotoVersion}) async => MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: value, capabilities: testCapabilities());
  @override
  Future<MultiBirdCapabilities> capabilities({bool forceRefresh = false}) async => testCapabilities();
  @override
  Future<MultiBirdHistoryPage> history(String projectId, String fileId, {int after = 0, int? through, int pageSize = 50}) async {
    queries.add((after: after, through: through));
    return historyWith == null ? historyFixture('history_first_page') : historyWith!(after, through);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
