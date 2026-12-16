import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';
import 'package:aves/bird_companion/core/sync/project_write_guard.dart';
import 'package:aves/bird_companion/core/sync/pending_operation.dart';
import 'package:aves/bird_companion/core/sync/sync_coordinator.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_repository_impl.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_decision_journal.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'mb4_support.dart';
import 'support.dart';

void main() {
  late ActionApi api;
  late MemoryMultiBirdCache cache;
  late PendingOperationStore locks;
  late MultiBirdRepositoryImpl repo;
  late DateTime now;
  String device = 'test-box-a';
  bool connected = true;
  MultiBirdRepositoryImpl make() => MultiBirdRepositoryImpl(api, cache, deviceId: () => device, isConnected: () => connected, projectWrites: locks, now: () => now);
  Future<void> seed() async {
    await repo.read('test-project', 'test-file');
  }

  String key() => MultiBirdDecisionJournal.key('test-box-a', 'test-project', 'test-file');
  setUp(() {
    api = ActionApi();
    cache = MemoryMultiBirdCache();
    locks = PendingOperationStore.memory();
    now = DateTime.utc(2026, 12, 9);
    device = 'test-box-a';
    connected = true;
    repo = make();
  });
  tearDown(() async {
    await repo.dispose();
    await locks.dispose();
  });
  test('offline intent persists independently, survives restart and is not legacy photo work', () async {
    await seed();
    connected = false;
    final request = intentFor();
    await repo.queueDecision(request);
    expect(repo.pendingDecision('test-project', 'test-file')!.delivery, MultiBirdDelivery.unsent);
    expect(api.submitted, isEmpty);
    expect(locks.readAll(), isEmpty);
    await repo.dispose();
    repo = make();
    final cached = await repo.read('test-project', 'test-file');
    expect(cached.source, MultiBirdReadSource.cache);
    expect(cached.capabilities!.subjectDecision, isTrue);
    expect(repo.pendingDecisions().single.intent.body, request.body);
    connected = true;
    expect((await repo.synchronizeDecisions()).applied, 1);
    expect(api.submitted.single.key, request.key);
    expect(repo.lastAppliedDecision('test-project', 'test-file')!.receipt, isNotNull);
  });
  test('same-project photos are replayed in durable order and keep their own frozen photo versions', () async {
    final first = testSnapshot(), secondJson = testSnapshot().toJson()..['file_id'] = 'second-file';
    final second = MultiBirdSnapshot.fromJson(secondJson);
    final snapshots = {'test-file': first, 'second-file': second};
    api.readSnapshot = (id) async => snapshots[id]!;
    await seed();
    await repo.read('test-project', 'second-file');
    final one = intentFor(baseline: first), two = intentFor(baseline: second);
    await repo.queueDecision(one);
    await repo.queueDecision(two);
    var projectVersion = 30;
    api.decideWith = (intent) async {
      final json = receiptFor(intent).toJson();
      (json['snapshot'] as Map)['project_version'] = ++projectVersion;
      return MultiBirdDecisionReceipt.fromJson(json);
    };
    final result = await repo.synchronizeDecisions();
    expect(result.applied, 2);
    expect(api.submitted.map((e) => e.baseline.fileId), ['test-file', 'second-file']);
    expect(api.submitted.map((e) => e.body['expected_photo_version']), [12, 12]);
  });
  test('a conflict blocks later work in its project without changing a queued body', () async {
    final secondJson = testSnapshot().toJson()..['file_id'] = 'second-file';
    final second = MultiBirdSnapshot.fromJson(secondJson);
    api.readSnapshot = (id) async => id == 'test-file' ? testSnapshot() : second;
    await seed();
    await repo.read('test-project', 'second-file');
    final one = intentFor(), two = intentFor(baseline: second);
    await repo.queueDecision(one);
    await repo.queueDecision(two);
    api.readSnapshot = (id) async => id == 'test-file' ? testSnapshot(photoVersion: 13, snapshotVersion: 2, projectVersion: 31) : second;
    final result = await repo.synchronizeDecisions();
    expect(result.conflicts, 1);
    expect(api.submitted, isEmpty);
    expect(repo.pendingDecision('test-project', 'second-file')!.intent.body, two.body);
    await repo.cancelDecision(one);
    expect((await repo.synchronizeDecisions()).applied, 1);
    expect(api.submitted.single.key, two.key);
  });
  test('crash between preparing and marking sent resumes an unsent record with preflight', () async {
    final request = intentFor();
    cache.beforeWrite = (path, value) async {
      if (path == key() && (value as Map)['active']?['delivery'] == 'resultUnknown') throw StateError('crash');
    };
    await expectLater(repo.submitDecision(request), throwsStateError);
    expect(api.submitted, isEmpty);
    cache.beforeWrite = null;
    await repo.dispose();
    repo = make();
    api.readSnapshot = (_) async => testSnapshot(photoVersion: 14, revision: 'new-run');
    await repo.synchronizeDecisions();
    expect(api.submitted, isEmpty);
    expect(repo.pendingDecisions().single.rejected, isTrue);
  });
  test('cancel unsent only removes local draft and leaves original snapshot intact', () async {
    await seed();
    connected = false;
    final request = intentFor();
    await repo.queueDecision(request);
    await repo.cancelDecision(request);
    expect(repo.pendingDecisions(), isEmpty);
    expect(api.submitted, isEmpty);
    expect((await repo.read('test-project', 'test-file')).snapshot!.toJson(), request.baseline.toJson());
  });
  test('expired or missing verified capability cannot authorize an offline edit', () async {
    await seed();
    now = now.add(const Duration(days: 8));
    connected = false;
    await expectLater(repo.queueDecision(intentFor()), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(repo.pendingDecisions(), isEmpty);
  });
  test('different photo version cannot be queued against cached snapshot', () async {
    await seed();
    connected = false;
    await expectLater(repo.queueDecision(intentFor(baseline: testSnapshot(photoVersion: 13))), throwsA(isA<MultiBirdWriteUnavailable>()));
  });
  test('one photo cannot silently replace an unresolved intent', () async {
    await seed();
    final original = intentFor();
    await repo.queueDecision(original);
    await expectLater(repo.queueDecision(intentFor(name: '另一鸟种', id: null)), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(repo.pendingDecisions().single.intent.key, original.key);
  });
  test('queued intent detects rerun before POST and keeps draft as conflict', () async {
    await seed();
    final request = intentFor();
    await repo.queueDecision(request);
    api.readSnapshot = (_) async => testSnapshot(photoVersion: 14, snapshotVersion: 3, projectVersion: 32, revision: 'new-run');
    final result = await repo.synchronizeDecisions();
    expect(result.conflicts, 1);
    expect(api.submitted, isEmpty);
    expect(repo.pendingDecisions().single.intent.key, request.key);
    expect(repo.pendingDecisions().single.rejected, isTrue);
  });
  test('queued same-revision photo update still requires explicit reconfirmation', () async {
    await seed();
    await repo.queueDecision(intentFor());
    api.readSnapshot = (_) async => testSnapshot(photoVersion: 13, snapshotVersion: 2, projectVersion: 31);
    await repo.synchronizeDecisions();
    expect(api.submitted, isEmpty);
    expect(repo.pendingDecisions().single.rejected, isTrue);
  });
  test('disabled capability blocks queued POST without losing draft', () async {
    await seed();
    await repo.queueDecision(intentFor());
    final caps = Map<String, dynamic>.from(fixtureValue('capabilities_supported')['data'] as Map);
    (caps['multibird'] as Map)['subject_decision'] = false;
    api.readCapabilities = () async => MultiBirdCapabilities.fromApiData(caps);
    await repo.synchronizeDecisions();
    expect(api.submitted, isEmpty);
    expect(repo.pendingDecisions().single.rejected, isTrue);
  });
  test('unknown outcome replays original request before checking new revision or capability', () async {
    await seed();
    final request = intentFor();
    await repo.queueDecision(request);
    api.decideWith = (_) async => throw const ApiException(message: 'timeout', code: 'NETWORK_UNREACHABLE');
    await repo.synchronizeDecisions();
    final oldReads = api.snapshotCalls, oldCaps = api.capabilityCalls;
    api.readSnapshot = (_) async => throw StateError('must not preflight sent intent');
    api.readCapabilities = () async => throw StateError('must not gate receipt lookup');
    api.decideWith = null;
    now = now.add(const Duration(seconds: 3));
    await repo.synchronizeDecisions();
    expect(api.snapshotCalls, oldReads);
    expect(api.capabilityCalls, oldCaps);
    expect(api.submitted.map((e) => e.key), [request.key, request.key]);
  });
  test('backoff prevents immediate background retry while explicit retry uses same key', () async {
    await seed();
    final request = intentFor();
    await repo.queueDecision(request);
    api.decideWith = (_) async => throw const ApiException(message: 'busy', statusCode: 503, code: 'DEVICE_BUSY');
    final first = await repo.synchronizeDecisions();
    expect(first.nextRetryAt, now.add(const Duration(seconds: 2)));
    await repo.synchronizeDecisions();
    expect(api.submitted, hasLength(1));
    now = now.add(const Duration(seconds: 3));
    await repo.synchronizeDecisions();
    expect(api.submitted, hasLength(2));
    expect(repo.pendingDecisions().single.retryAt, now.add(const Duration(seconds: 4)));
    api.decideWith = null;
    await repo.synchronizeDecisions(force: true);
    expect(api.submitted.last.key, request.key);
  });
  test('authentication failure suspends auto retry until verified session changes', () async {
    await seed();
    await repo.queueDecision(intentFor());
    api.decideWith = (_) async => throw const ApiException(message: 'auth', statusCode: 401, code: 'SESSION_EXPIRED');
    await repo.synchronizeDecisions();
    now = now.add(const Duration(hours: 1));
    await repo.synchronizeDecisions();
    expect(api.submitted, hasLength(1));
    api.generation++;
    api.decideWith = null;
    await repo.synchronizeDecisions();
    expect(api.submitted, hasLength(2));
  });
  test('unknown intent cannot be canceled as if it were unsent', () async {
    api.decideWith = (_) async => throw const ApiException(message: 'timeout', code: 'NETWORK_UNREACHABLE');
    final request = intentFor();
    await expectLater(repo.submitDecision(request), throwsA(isA<ApiException>()));
    await expectLater(repo.cancelDecision(request), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(repo.pendingDecisions().single.delivery, MultiBirdDelivery.resultUnknown);
  });
  test('cancel racing with acknowledged sync never falsely reports local rollback', () async {
    await seed();
    final request = intentFor();
    await repo.queueDecision(request);
    await repo.synchronizeDecisions();
    await expectLater(repo.cancelDecision(request), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(repo.lastAppliedDecision('test-project', 'test-file')!.receipt, isNotNull);
  });
  test('sent status is durable before N2 and storage failure prevents sending', () async {
    await seed();
    await repo.queueDecision(intentFor());
    cache.beforeWrite = (path, value) async {
      if (path == key() && (value as Map)['active']?['delivery'] == 'resultUnknown') {
        expect(api.submitted, isEmpty);
        throw StateError('disk failed');
      }
    };
    await repo.synchronizeDecisions();
    expect(api.submitted, isEmpty);
    expect(repo.pendingDecisions().single.delivery, MultiBirdDelivery.unsent);
  });
  test('confirmed receipt recovery never issues a second POST after local completion failure', () async {
    final request = intentFor();
    cache.beforeWrite = (path, value) async {
      if (path == key() && (value as Map)['active'] == null) throw StateError('complete failure');
    };
    final accepted = await repo.submitDecision(request);
    expect(accepted.needsRefresh, isTrue);
    expect(repo.pendingDecisions().single.delivery, MultiBirdDelivery.confirmed);
    cache.beforeWrite = null;
    await repo.dispose();
    repo = make();
    await repo.synchronizeDecisions();
    expect(api.submitted, hasLength(1));
    expect(repo.pendingDecisions(), isEmpty);
  });
  test('MB4 v1 unknown records migrate conservatively with immutable key and body', () async {
    final request = intentFor();
    cache.values[key()] = {'journal_version': 1, 'intent': request.toJson(), 'rejected': false, 'receipt': null};
    expect(repo.pendingDecisions().single.delivery, MultiBirdDelivery.resultUnknown);
    api.readSnapshot = (_) async => throw StateError('no preflight');
    await repo.synchronizeDecisions();
    expect(api.submitted.single.body, request.body);
    expect(api.submitted.single.key, request.key);
    expect((cache.values[key()] as Map)['journal_version'], 2);
  });
  test('MB4 confirmed record migrates and completes without HTTP', () async {
    final request = intentFor();
    cache.values[key()] = {'journal_version': 1, 'intent': request.toJson(), 'rejected': false, 'receipt': receiptFor(request).toJson()};
    await repo.synchronizeDecisions();
    expect(api.submitted, isEmpty);
    expect(api.snapshotCalls, 0);
    expect(repo.lastAppliedDecision('test-project', 'test-file')!.receipt, isNotNull);
  });
  test('terminal rejected MB4 draft is atomically upgraded without replay', () async {
    final request = intentFor();
    cache.values[key()] = {'journal_version': 1, 'intent': request.toJson(), 'rejected': true, 'receipt': null};
    final result = await repo.synchronizeDecisions();
    expect(result.conflicts, 1);
    expect(api.submitted, isEmpty);
    expect((cache.values[key()] as Map)['journal_version'], 2);
  });
  for (final damage in ['missing_intent_field', 'sent_zero_attempts', 'unexpected_receipt', 'future_stage', 'bad_time', 'unknown_field', 'negative_sequence']) {
    test('damaged v2 record $damage is retained and never replayed', () async {
      await seed();
      await repo.queueDecision(intentFor());
      final raw = cloneJson(Map<String, dynamic>.from(cache.values[key()] as Map));
      final active = raw['active'] as Map;
      switch (damage) {
        case 'missing_intent_field':
          (active['intent'] as Map).remove('user_species');
        case 'sent_zero_attempts':
          active['delivery'] = 'resultUnknown';
        case 'unexpected_receipt':
          active['receipt'] = receiptFor(intentFor()).toJson();
        case 'future_stage':
          active['delivery'] = 'future';
        case 'bad_time':
          active['created_at'] = '2026-02-30T00:00:00.000Z';
        case 'unknown_field':
          active['future'] = true;
        case 'negative_sequence':
          active['sequence'] = -1;
      }
      cache.values[key()] = raw;
      final before = jsonEncode(raw);
      await expectLater(repo.synchronizeDecisions(), throwsA(isA<MultiBirdWriteUnavailable>()));
      expect(api.submitted, isEmpty);
      expect(jsonEncode(cache.values[key()]), before);
    });
  }
  test('migration storage failure retains old record and makes no POST', () async {
    final request = intentFor();
    final old = {'journal_version': 1, 'intent': request.toJson(), 'rejected': false, 'receipt': null};
    cache.values[key()] = old;
    cache.failWrites = true;
    await repo.synchronizeDecisions();
    expect(api.submitted, isEmpty);
    expect(cache.values[key()], old);
  });
  test('corrupt or future record is retained and blocks writes instead of becoming photo work', () async {
    cache.values[key()] = {'journal_version': 999, 'payload': 'keep this'};
    final old = jsonEncode(cache.values[key()]);
    await expectLater(repo.synchronizeDecisions(), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(api.submitted, isEmpty);
    expect(jsonEncode(cache.values[key()]), old);
    await expectLater(locks.serializeProjectGuarded('test-box-a', 'test-project', () async => true), throwsA(isA<ProjectWriteBlocked>()));
    expect(locks.readAll(), isEmpty);
  });
  test('records of other boxes, including corrupt ones, are not replayed', () async {
    cache.values[MultiBirdDecisionJournal.key('other-device', 'test-project', 'test-file')] = {'journal_version': 999};
    expect((await repo.synchronizeDecisions()).remaining, 0);
    expect(api.submitted, isEmpty);
  });
  test('device ABA retains late receipt without applying into new session', () async {
    final gate = Completer<MultiBirdDecisionReceipt>();
    final request = intentFor();
    api.decideWith = (_) => gate.future;
    final submit = repo.submitDecision(request);
    await Future<void>.delayed(Duration.zero);
    device = 'other';
    api.generation++;
    device = 'test-box-a';
    api.generation++;
    gate.complete(receiptFor(request));
    await expectLater(submit, throwsA(isA<MultiBirdSessionChanged>()));
    expect(repo.pendingDecisions().single.delivery, MultiBirdDelivery.confirmed);
    await repo.synchronizeDecisions();
    expect(api.submitted, hasLength(1));
  });
  test('pending bird blocks both scoped and unscoped legacy photo writes, cancel releases lane', () async {
    await seed();
    final request = intentFor();
    await repo.queueDecision(request);
    var ran = false;
    await expectLater(
      locks.serializeProjectGuarded('test-box-a', 'test-project', () async {
        ran = true;
      }),
      throwsA(isA<ProjectWriteBlocked>()),
    );
    await expectLater(locks.serializeProjectGuarded('test-box-a', null, () async {}), throwsA(isA<ProjectWriteBlocked>()));
    expect(ran, isFalse);
    await repo.cancelDecision(request);
    await locks.serializeProjectGuarded('test-box-a', 'test-project', () async {
      ran = true;
    });
    expect(ran, isTrue);
  });
  test('legacy pending project prevents adding bird work and avoids cross-lane deadlock', () async {
    await seed();
    await locks.save(PendingOperation(id: 'old', type: PendingOperationType.updateReview, payload: const {}, createdAt: now, deviceId: 'test-box-a', projectId: 'test-project'));
    await expectLater(repo.queueDecision(intentFor()), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(repo.pendingDecisions(), isEmpty);
  });
  test('in-flight legacy write without project context cannot race a new bird intent', () async {
    await seed();
    final gate = Completer<void>();
    final photo = locks.serializeProjectGuarded('test-box-a', null, () async {
      await gate.future;
      await locks.save(PendingOperation(id: 'unscoped', type: PendingOperationType.updateReview, payload: const {}, createdAt: now, deviceId: 'test-box-a'));
    });
    await Future<void>.delayed(Duration.zero);
    final queued = repo.queueDecision(intentFor());
    await Future<void>.delayed(Duration.zero);
    expect(repo.pendingDecisions(), isEmpty);
    gate.complete();
    await photo;
    await expectLater(queued, throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(api.submitted, isEmpty);
  });
  test('sync coordinator defers guarded legacy write without dropping or misclassifying it', () async {
    await seed();
    await repo.queueDecision(intentFor());
    final old = PendingOperation(id: 'old', type: PendingOperationType.updateReview, payload: const {}, createdAt: now, deviceId: 'test-box-a', projectId: 'test-project');
    await locks.save(old);
    final result = await SyncCoordinator(locks).synchronize((op) => locks.serializeProjectGuarded('test-box-a', 'test-project', () async {}));
    expect(result.syncedCount, 0);
    expect(result.failedOperations, isEmpty);
    expect(locks.read('old'), old);
  });
  test('undo confirmed write is a new versioned compensation and preserves other fields', () async {
    final first = intentFor();
    final saved = await repo.submitDecision(first);
    final history = Map<String, dynamic>.from(fixtureValue('history_first_page')['data'] as Map);
    final eventJson = (history['items'] as List).first as Map;
    eventJson['operation_id'] = saved.receipt.operationId;
    final event = MultiBirdHistoryPage.fromJson(history).items.single;

    api.readSnapshot = (_) async => saved.receipt.snapshot;
    final undo = await repo.undoConfirmedBird('test-project', 'test-file', event);
    final request = api.submitted.last;
    expect(request.key, isNot(first.key));
    expect(request.body['expected_photo_version'], 13);
    expect(request.species, isNull);
    expect(request.speciesId, isNull);
    expect(undo.receipt.snapshot.photoVersion, 14);
    expect(undo.receipt.snapshot.subjects.first.toJson(), saved.receipt.snapshot.subjects.first.toJson());
    expect(repo.lastAppliedDecision('test-project', 'test-file')!.undoOf, first.key);
    await expectLater(repo.undoLastDecision('test-project', 'test-file'), throwsA(isA<MultiBirdWriteUnavailable>()));
  });
  test('combined history bird undo refuses a newer whole-photo version even when the bird is unchanged', () async {
    final saved = await repo.submitDecision(intentFor());
    final history = Map<String, dynamic>.from(fixtureValue('history_first_page')['data'] as Map);
    ((history['items'] as List).first as Map)['operation_id'] = saved.receipt.operationId;
    final event = MultiBirdHistoryPage.fromJson(history).items.single;
    final newer = saved.receipt.snapshot.toJson()..['photo_version'] = 14;
    newer['project_version'] = 32;
    api.readSnapshot = (_) async => MultiBirdSnapshot.fromJson(newer);
    await expectLater(repo.undoConfirmedBird('test-project', 'test-file', event), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(api.submitted, hasLength(1));
  });
  test('undo restores exact prior manual value including free-text null ID', () async {
    final initial = receiptFor(intentFor(name: '原人工鸟种', id: null)).snapshot;
    final edit = intentFor(baseline: initial, name: '另一鸟种', id: null);
    final saved = await repo.submitDecision(edit);
    api.readSnapshot = (_) async => saved.receipt.snapshot;
    await repo.undoLastDecision('test-project', 'test-file');
    expect(api.submitted.last.species, '原人工鸟种');
    expect(api.submitted.last.speciesId, isNull);
  });
  for (final change in ['new_revision', 'later_subject_write']) {
    test('undo does not overwrite $change', () async {
      final saved = await repo.submitDecision(intentFor());
      final json = saved.receipt.snapshot.toJson();
      json['photo_version'] = 14;
      json['snapshot_version'] = 3;
      json['project_version'] = 32;
      if (change == 'new_revision') {
        json['recognition_revision'] = 'new-run';
      } else {
        (json['subjects'] as List)[1]['subject_version'] = 2;
      }
      api.readSnapshot = (_) async => MultiBirdSnapshot.fromJson(json);
      await expectLater(repo.undoLastDecision('test-project', 'test-file'), throwsA(isA<MultiBirdWriteUnavailable>()));
      expect(api.submitted, hasLength(1));
    });
  }
  test('confirmed undo requires original online box while local unsent cancel works offline', () async {
    await repo.submitDecision(intentFor());
    connected = false;
    await expectLater(repo.undoLastDecision('test-project', 'test-file'), throwsA(isA<MultiBirdWriteUnavailable>()));
    expect(api.submitted, hasLength(1));
  });
  test('clearing album snapshots preserves pending and committed undo records', () async {
    final saved = await repo.submitDecision(intentFor());
    api.readSnapshot = (_) async => saved.receipt.snapshot;
    await repo.read('test-project', 'test-file');
    final next = intentFor(baseline: saved.receipt.snapshot, name: '待同步', id: null);
    await repo.queueDecision(next);
    for (final path in cache.keysWithPrefix('album:')) {
      await cache.remove(path);
    }
    expect(repo.pendingDecisions().single.intent.key, next.key);
    expect(repo.lastAppliedDecision('test-project', 'test-file')!.receipt, isNotNull);
  });
}
