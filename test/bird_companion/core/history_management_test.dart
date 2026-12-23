import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';
import 'package:aves/bird_companion/core/sync/pending_operation.dart';
import 'package:aves/bird_companion/core/sync/sync_coordinator.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/batches/data/batch_api.dart';
import 'package:aves/bird_companion/features/history/history_api.dart';
import 'package:aves/bird_companion/simulation/mock_box_server.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryJournal implements HistoryJournal {
  final entries = <String, Payload?>{};
  bool refuse = false;
  @override
  Future<Payload?> read(String device) async => entries[device];
  @override
  Future<void> save(String device, Payload? item) async {
    if (refuse) throw StateError('unwritable');
    entries[device] = item;
  }
}

class UncertainClient extends ApiClient {
  bool timeout = true;
  final keys = <String>[];
  final requests = <Object?>[];
  @override
  Future<Payload> post(String path, {Object? data, String? idempotencyKey, Map<String, String>? headers}) async {
    if (path.endsWith('/confirm')) {
      keys.add(idempotencyKey!);
      requests.add(data);
      if (timeout) throw const ApiException(message: 'timeout', code: 'NETWORK_UNREACHABLE');
    }
    return super.post(path, data: data, idempotencyKey: idempotencyKey, headers: headers);
  }
}

void main() {
  const first = 'mock-batch-history-01', second = 'mock-batch-history-02', busy = 'mock-batch-history-03';
  late MockBoxServer server;
  late MemoryJournal memory;
  late HistoryApi api;
  late ApiClient client;
  late bool connected;
  late DateTime now;
  setUp(() async {
    now = DateTime.utc(2026, 12, 14);
    server = MockBoxServer(logRequests: false, photoCount: 12, clock: () => now);
    final base = await server.start();
    client = ApiClient()..configure(base);
    memory = MemoryJournal();
    connected = true;
    api = HistoryApi(client, 'test-a', () => connected, journal: memory);
  });
  tearDown(() => server.close());

  PendingOperation edit(String id, String device, String project) => PendingOperation(
    id: id,
    deviceId: device,
    projectId: project,
    type: PendingOperationType.updateReview,
    createdAt: now,
    payload: const {'tag': '保留', 'file_id': 'photo-1'},
  );
  test('only completed children of the selected deletion affect local data', () {
    final ticket = {
      'kind': 'records',
      'ids': [first, second],
    };
    final partial = {
      'state': 'completed_partial',
      'children': [
        {'project_id': first, 'state': 'completed'},
        {'project_id': second, 'state': 'failed'},
      ],
    };
    expect(completedRecords(ticket, partial), {first});
    expect(completedRecords({...ticket, 'kind': 'previews'}, partial), isEmpty);
    expect(() => completedRecords(ticket, {...partial, 'state': 'completed'}), throwsFormatException);
    expect(
      () => completedRecords({
        ...ticket,
        'ids': [second],
      }, partial),
      throwsFormatException,
    );
  });
  test('deleted record edits survive with their payload and never replay to another import or device', () async {
    final store = PendingOperationStore.memory();
    addTearDown(store.dispose);
    await store.save(edit('old', 'A', first));
    await store.save(edit('other', 'B', first));
    await store.save(edit('new', 'A', second));
    await store.markDeletedRecords('A', {first});
    final submitted = <String>[];
    await SyncCoordinator(store).synchronize((op) async {
      submitted.add(op.id);
    });
    expect(submitted, unorderedEquals(['other', 'new']));
    expect(store.read('old')?.payload['tag'], '保留');
    expect(store.read('old')?.status, PendingOperationStatus.conflict);
    expect(store.read('old')?.failureReason, PendingOperationStore.deletedRecordMessage);
  });
  test('410 stops automatic replay for edits, 404 alone does not prove deletion', () async {
    final store = PendingOperationStore.memory();
    addTearDown(store.dispose);
    await store.save(edit('gone', 'A', first));
    await store.save(edit('unknown', 'A', second));
    await SyncCoordinator(store).synchronize((op) async {
      throw ApiException(message: 'unavailable', statusCode: op.id == 'gone' ? 410 : 404);
    });
    expect(store.read('gone')?.status, PendingOperationStatus.conflict);
    expect(store.read('unknown')?.status, PendingOperationStatus.failed);
    expect(store.read('unknown')?.failureReason, isNot(PendingOperationStore.deletedRecordMessage));
    expect(store.readAll(), hasLength(2));
  });
  Future<Payload> advance(Payload ticket, int seconds) async {
    now = now.add(Duration(seconds: seconds));
    return api.call('tasks/${ticket["task"]}');
  }

  test('deleting latest idle batch advances current; preview cleanup retains the next batch', () async {
    final batches = BatchApi(client);
    final before = (await batches.current())!;
    final plan = await api.plan(Cleaning.records, [before.id]);
    final ticket = await api.submit(plan, false, false);
    final result = await advance(ticket, 5);
    expect(completedRecords(ticket, result), {before.id});
    await api.finish(ticket['task']);
    final latest = (await batches.current())!;
    expect(latest.id, first);
    expect((await batches.page()).items.first.id, first);
    final clean = await api.plan(Cleaning.previews, [first]);
    final t = await api.submit(clean, false, false);
    await advance(t, 5);
    final after = (await batches.current())!;
    expect(after.id, first);
    expect(after.totalFiles, latest.totalFiles);
    expect(after.previewCount, 0);
    expect(after.thumbnailCount, latest.thumbnailCount);
  });

  test('storage, history and cleanup plan agree on preview and thumbnail counts', () async {
    final batches = BatchApi(client);
    final items = (await batches.page()).items;
    final storage = objectOf((await api.call('storage'))['cache']);
    expect(objectOf(storage['preview'])['count'], items.fold<int>(0, (sum, batch) => sum + batch.previewCount!));
    expect(objectOf(storage['thumbnail'])['count'], items.fold<int>(0, (sum, batch) => sum + batch.thumbnailCount!));

    final plan = await api.plan(Cleaning.previews, [first]);
    final batch = items.singleWhere((batch) => batch.id == first);
    expect(plan.count, batch.previewCount);
    final ticket = await api.submit(plan, false, false);
    final result = await advance(ticket, 5);
    expect(result['removed'], batch.previewCount);
    final after = objectOf((await api.call('storage'))['cache']);
    expect(objectOf(after['preview'])['count'], (objectOf(storage['preview'])['count'] as int) - batch.previewCount!);
    expect(after['thumbnail'], storage['thumbnail']);
  });

  test('delete only accepted subset, poll group and refresh authoritative history', () async {
    final p = await api.plan(Cleaning.records, [first, first, busy]);
    expect(p.ids, [first, busy]);
    expect(p.count, 1);
    expect(p.allowed(false, false), isFalse);
    expect(p.body(true, true).keys, unorderedEquals(['confirmation_token', 'accept_available']));
    final t = await api.submit(p, true, false);
    expect(t.containsKey('body'), isFalse);
    expect(t['ids'], [first]);
    expect((await advance(t, 0))['state'], 'accepted');
    expect((await advance(t, 2))['state'], 'running');
    expect((await advance(t, 3))['state'], 'completed');
    final ids = (await BatchApi(client).page()).items.map((e) => e.id);
    final states = await api.recordStates([first, busy, ...List.generate(201, (i) => 'unknown-$i')]);
    expect(states[first], 'deleted');
    expect(states[busy], 'active');
    expect(states['unknown-200'], 'not_found');
    expect(ids, isNot(contains(first)));
    expect(ids, contains(busy));
    expect(ids, contains(second));
    expect(rows((await api.call('archived-copy-history'))['items']), hasLength(1));
    await api.finish(t['task']);
    expect(await api.pending(), isNull);
  });
  test('preview retains history and exemptions, requires two independent consents', () async {
    final p = await api.plan(Cleaning.previews, [second, busy]);
    expect(p.allowed(true, false), isFalse);
    expect(p.allowed(false, true), isFalse);
    expect(p.body(true, true), {'accept_available': true, 'acknowledge_exemptions': true});
    final t = await api.submit(p, true, true);
    final result = await advance(t, 5);
    expect(result['removed'], 12);
    expect(result['state'], 'completed');
    expect((await BatchApi(client).page()).items.map((p) => p.id), contains(second));
    expect((await api.call('projects/$second/protection'))['exempt'], true);
    await api.finish(t['task']);
    final empty = await api.plan(Cleaning.previews, [second]);
    expect(empty.count, 0);
    expect(empty.allowed(true, true), isFalse);
  });
  test('zero, >200, wrong range and blocked-only never confirm', () async {
    await expectLater(api.plan(Cleaning.previews, []), throwsA(isA<HistoryNotice>()));
    await expectLater(api.plan(Cleaning.records, List.generate(201, (i) => 'p$i')), throwsA(isA<HistoryNotice>()));
    expect(
      () => HistoryPlan(
        Cleaning.records,
        [first],
        {
          'plan_id': 'x',
          'blocked_projects': [second],
          'eligible_projects': [],
        },
      ),
      throwsFormatException,
    );
    final current = await BatchApi(client).current();
    expect(current, isNotNull);
    expect((await api.plan(Cleaning.records, [current!.id])).allowed(true, true), isTrue);
    final plan = await api.plan(Cleaning.records, [busy]);
    expect(() => plan.body(true, true), throwsA(isA<HistoryNotice>()));
    expect((await api.call('tasks'))['items'], isEmpty);
  });
  test('device switch and unwritable journal stop submission', () async {
    final p = await api.plan(Cleaning.records, [first]);
    connected = false;
    await expectLater(api.submit(p, false, false), throwsA(isA<HistoryNotice>()));
    connected = true;
    memory.refuse = true;
    await expectLater(api.submit(p, false, false), throwsStateError);
    expect((await api.call('tasks'))['items'], isEmpty);
  });
  test('unknown response: restored screen looks up original task, cannot submit twice', () async {
    final p = await api.plan(Cleaning.previews, [first]);
    final t = await api.submit(p, false, false);
    await memory.save('test-a', {...t, 'step': 'confirm'}..remove('task'));
    final other = HistoryApi(client, 'test-a', () => true, journal: memory);
    expect((await other.recover())['task'], t['task']);
    await expectLater(other.submit(p, false, false), throwsA(isA<HistoryNotice>()));
    expect((await api.call('tasks'))['items'], hasLength(1));
  });
  test('lost confirm before delivery: replay only original request with same key', () async {
    final offline = UncertainClient()..configure(client.baseUri!);
    final h = HistoryApi(offline, 'test-a', () => true, journal: memory);
    final p = await h.plan(Cleaning.records, [first]);
    await expectLater(h.submit(p, false, false), throwsA(isA<ApiException>()));
    await expectLater(h.recover(), throwsA(isA<HistoryNotice>()));
    expect(offline.keys, hasLength(1));
    offline.timeout = false;
    await h.recover(resend: true);
    expect(offline.keys.last, offline.keys.first);
    expect(offline.requests.last, offline.requests.first);
    expect((await api.call('tasks'))['items'], hasLength(1));
  });
  test('changed protection version invalidates preflight and requires a new decision', () async {
    final p = await api.plan(Cleaning.previews, [first]);
    final protection = await api.call('projects/$first/protection');
    await api.call('projects/$first/protection', put: true, body: {'expected_version': protection['version'], 'exempt': true});
    await expectLater(api.submit(p, false, false), throwsA(isA<ApiException>()));
    expect(await api.pending(), isNull);
    expect((await api.plan(Cleaning.previews, [first])).protectedCount, 1);
  });
  test('policy changes only on explicit confirmation', () async {
    final policy = await api.call('policy');
    expect(policy['age_enabled'], false);
    final plan = await api.call('policy/plans', body: {'expected_version': policy['version'], 'age_enabled': true, 'age_days': 90});
    expect((await api.call('policy'))['age_enabled'], false);
    await api.call('policy/plans/${plan["plan_id"]}/confirm', body: {'confirmation_token': plan['confirmation_token']});
    expect((await api.call('policy'))['age_enabled'], true);
  });
}
