import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';
import 'package:aves/bird_companion/core/sync/pending_operation.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_repository_impl.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'mb4_support.dart';
import 'support.dart';

void main() {
  late ActionApi api;
  late MemoryMultiBirdCache cache;
  late PendingOperationStore lock;
  late MultiBirdRepositoryImpl repo;
  String device = 'test-box-a';
  bool connected = true;
  MultiBirdRepositoryImpl make() => MultiBirdRepositoryImpl(api, cache, deviceId: () => device, isConnected: () => connected, projectWrites: lock);
  setUp(() {
    api = ActionApi();
    cache = MemoryMultiBirdCache();
    lock = PendingOperationStore.memory();
    device = 'test-box-a';
    connected = true;
    repo = make();
  });
  tearDown(() => repo.dispose());
  test('request only replaces current human species and stores receipt before view cache', () async {
    final request = intentFor();
    final result = await repo.submitDecision(request);
    expect(request.body.keys, unorderedEquals(['expected_recognition_revision', 'expected_subject_version', 'expected_photo_version', 'user_species_id', 'user_species']));
    expect(result.receipt.snapshot.subjects[1].humanDecision.species, '夜鹭');
    expect(result.receipt.snapshot.subjects.first.toJson(), request.baseline.subjects.first.toJson());
    expect(result.receipt.snapshot.photoScore, isNull);
    expect(repo.pendingDecision('test-project', 'test-file'), isNull);
    expect(lock.readAll(), isEmpty);
    await repo.submitDecision(request);
    expect(api.submitted, hasLength(1));
  });
  test('restore AI sends both null fields and retains original candidates', () async {
    final before = receiptFor(intentFor()).snapshot;
    final request = intentFor(baseline: before, name: null, id: null);
    final result = await repo.submitDecision(request);
    expect(request.body['user_species_id'], isNull);
    expect(request.body['user_species'], isNull);
    expect(result.receipt.snapshot.subjects[1].humanDecision.hasOverride, isFalse);
    expect(result.receipt.snapshot.subjects[1].classification.toJson(), before.subjects[1].classification.toJson());
  });
  for (final status in [null, 401, 403, 429, 500, 503]) {
    test('ambiguous/auth $status retains immutable intent across repository restart', () async {
      api.decideWith = (_) async => throw ApiException(message: 'fixture', statusCode: status, code: status == null ? 'NETWORK_UNREACHABLE' : 'FIXTURE');
      final request = intentFor();
      await expectLater(repo.submitDecision(request), throwsA(isA<ApiException>()));
      expect(repo.pendingDecision('test-project', 'test-file')!.rejected, isFalse);
      await expectLater(repo.submitDecision(intentFor(name: '新草稿', id: null)), throwsA(isA<MultiBirdWriteUnavailable>()));
      expect(api.submitted, hasLength(1));
      await repo.dispose();
      repo = make();
      api.decideWith = null;
      final pending = repo.pendingDecision('test-project', 'test-file')!;
      await repo.submitDecision(pending.intent);
      expect(api.submitted.last.key, request.key);
      expect(api.submitted.last.body, request.body);
    });
  }
  test('conflict cannot be retried under a new key until explicitly cleared', () async {
    api.decideWith = (_) async => throw const ApiException(message: 'conflict', statusCode: 409, code: 'VERSION_CONFLICT');
    final request = intentFor();
    await expectLater(repo.submitDecision(request), throwsA(isA<ApiException>()));
    expect(repo.pendingDecision('test-project', 'test-file')!.rejected, isTrue);
    await expectLater(repo.submitDecision(request), throwsA(isA<MultiBirdWriteUnavailable>()));
    await repo.clearRejectedDecision(request);
    expect(repo.pendingDecision('test-project', 'test-file'), isNull);
  });
  test('an idempotency collision is retained for investigation, never silently replaced', () async {
    api.decideWith = (_) async => throw const ApiException(message: 'collision', statusCode: 409, code: 'IDEMPOTENCY_KEY_REUSED');
    final request = intentFor();
    await expectLater(repo.submitDecision(request), throwsA(isA<ApiException>()));
    expect(repo.pendingDecision('test-project', 'test-file')!.rejected, isFalse);
    await expectLater(repo.clearRejectedDecision(request), throwsA(isA<MultiBirdWriteUnavailable>()));
  });
  test('journal failure before POST prevents any write', () async {
    cache.failWrites = true;
    await expectLater(repo.submitDecision(intentFor()), throwsStateError);
    expect(api.submitted, isEmpty);
  });
  test('receipt storage failure replays the original key after recovery', () async {
    final request = intentFor();
    api.decideWith = (intent) async {
      cache.failWrites = true;
      return receiptFor(intent);
    };
    await expectLater(repo.submitDecision(request), throwsStateError);
    cache.failWrites = false;
    api.decideWith = null;
    await repo.submitDecision(repo.pendingDecision('test-project', 'test-file')!.intent);
    expect(api.submitted.map((e) => e.key), [request.key, request.key]);
  });
  test('confirmed receipt survives view cache failure and is not called failed', () async {
    cache.beforeWrite = (key, value) async {
      if (key.startsWith(MultiBirdRepositoryImpl.cachePrefix)) throw StateError('view cache');
    };
    final result = await repo.submitDecision(intentFor());
    expect(result.needsRefresh, isTrue);
    expect(result.receipt.snapshot.photoVersion, 13);
  });
  test('unknown intent cannot be silently cleared', () async {
    api.decideWith = (_) async => throw const ApiException(message: 'timeout', code: 'NETWORK_UNREACHABLE');
    final request = intentFor();
    await expectLater(repo.submitDecision(request), throwsA(isA<ApiException>()));
    await expectLater(repo.clearRejectedDecision(request), throwsA(isA<MultiBirdWriteUnavailable>()));
  });
  test('device ABA rejects late result but keeps receipt under original owner', () async {
    final gate = Completer<MultiBirdDecisionReceipt>();
    api.decideWith = (_) => gate.future;
    final request = intentFor();
    final save = repo.submitDecision(request);
    await Future<void>.delayed(Duration.zero);
    device = 'other';
    api.generation++;
    device = 'test-box-a';
    api.generation++;
    gate.complete(receiptFor(request));
    await expectLater(save, throwsA(isA<MultiBirdSessionChanged>()));
    expect(repo.pendingDecision('test-project', 'test-file')!.receipt, isNotNull);
    api.decideWith = null;
    await repo.submitDecision(request);
    expect(api.submitted, hasLength(1));
  });
  test('late replay receipt does not roll back a newer revision', () async {
    final request = intentFor();
    api.decideWith = (_) async => throw const ApiException(message: 'timeout', code: 'NETWORK_UNREACHABLE');
    await expectLater(repo.submitDecision(request), throwsA(isA<ApiException>()));
    api.readSnapshot = (_) async => testSnapshot(photoVersion: 14, snapshotVersion: 3, projectVersion: 32, revision: 'new-run');
    await repo.read('test-project', 'test-file', forceRefresh: true);
    await repo.dispose();
    repo = make();
    api.decideWith = null;
    final result = await repo.submitDecision(request);
    expect(result.needsRefresh, isTrue);
    expect((await repo.read('test-project', 'test-file', forceRefresh: true)).snapshot!.revision, 'new-run');
  });
  test('project lock delays submission until existing photo write completes', () async {
    final gate = Completer<void>();
    final holding = lock.serializeProject('test-box-a', 'test-project', () => gate.future);
    final save = repo.submitDecision(intentFor());
    await Future<void>.delayed(Duration.zero);
    expect(api.submitted, isEmpty);
    gate.complete();
    await holding;
    await save;
    expect(api.submitted, hasLength(1));
  });
  test('pending legacy photo write prevents a new subject request', () async {
    await lock.save(PendingOperation(id: 'legacy-photo-write', type: PendingOperationType.updateReview, payload: const {}, createdAt: DateTime(2026), deviceId: 'test-box-a', projectId: 'test-project'));
    await expectLater(repo.submitDecision(intentFor()), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(api.submitted, isEmpty);
    expect(repo.pendingDecision('test-project', 'test-file'), isNull);
  });
  test('offline and missing decision capability cannot create a new intent', () async {
    connected = false;
    await expectLater(repo.submitDecision(intentFor()), throwsA(isA<MultiBirdSessionUnavailable>()));
    connected = true;
    final json = Map<String, dynamic>.from(fixtureValue('capabilities_supported')['data'] as Map);
    (json['multibird'] as Map)['subject_decision'] = false;
    api.readCapabilities = () async => MultiBirdCapabilities.fromApiData(json);
    await expectLater(repo.submitDecision(intentFor()), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(api.submitted, isEmpty);
  });
  for (final mutation in ['identity', 'version', 'other_subject', 'ai', 'primary', 'score', 'desired_species']) {
    test('receipt rejects unrelated or partial mutation: $mutation', () async {
      api.decideWith = (intent) async {
        final json = receiptFor(intent).toJson();
        final snapshot = json['snapshot'] as Map<String, dynamic>;
        switch (mutation) {
          case 'identity':
            snapshot['file_id'] = 'other';
          case 'version':
            snapshot['photo_version'] = 44;
          case 'other_subject':
            (snapshot['subjects'] as List)[0]['subject_version'] = 3;
          case 'ai':
            (snapshot['subjects'] as List)[1]['classification']['species_topn'][0]['confidence'] = .9;
          case 'primary':
            snapshot['primary_subject_id'] = (snapshot['subjects'] as List)[1]['subject_id'];
          case 'score':
            snapshot['photo_score'] = {'value': 4, 'scale_max': 5, 'source': 'fake', 'policy_version': 'fake', 'derived_from_subject_id': null};
          case 'desired_species':
            (snapshot['subjects'] as List)[1]['human_decision']['user_species'] = 'other';
        }
        return MultiBirdDecisionReceipt.fromJson(json);
      };
      await expectLater(repo.submitDecision(intentFor()), throwsA(isA<ProtocolCompatibilityException>()));
      expect(repo.pendingDecision('test-project', 'test-file')!.rejected, isFalse);
    });
  }
  test('history fixes the high water and validates requested page bounds', () async {
    api.historyWith = (after, through, size) async => historyFixture(after == 0 ? 'history_has_more' : 'history_second_page');
    final first = await repo.history('test-project', 'test-file');
    final next = await repo.history('test-project', 'test-file', after: first.next, through: first.through);
    expect(next.next, 2);
    expect(api.queries.last.through, 2);
    await expectLater(repo.history('test-project', 'test-file', after: 2, through: 1), throwsArgumentError);
  });
  test('history cursor drift/old items and ownership are rejected', () async {
    await expectLater(repo.history('test-project', 'test-file', after: 1, through: 2), throwsA(isA<ProtocolCompatibilityException>()));
    await expectLater(repo.history('wrong-project', 'test-file'), throwsA(isA<ProtocolCompatibilityException>()));
  });
}
