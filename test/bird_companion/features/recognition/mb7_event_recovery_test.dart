import 'dart:async';
import 'package:aves/bird_companion/core/network/event_client.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_endpoints.dart';
import 'package:aves/bird_companion/features/recognition/recognition_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import '../multibird/support.dart';

Map<String, dynamic> event(int seq, {String job = 'job', String project = 'project', String? file}) => {'event_seq': seq, 'recognition_job_id': job, 'project_id': project, 'file_id': file ?? 'file-$seq'};
Map<String, dynamic> page(List<Map<String, dynamic>> items, {String job = 'job', int? high, bool more = false}) => {
  'recognition_job_id': job,
  'items': items,
  'last_event_seq': high ?? (items.isEmpty ? 0 : items.last['event_seq']),
  'has_more': more,
};

class ReplayApi extends ApiClient {
  int calls = 0;
  Future<Map<String, dynamic>> Function(String, int)? next;
  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? queryParameters, Map<String, String>? headers}) async {
    calls++;
    return next!(path, queryParameters?['after_event_seq'] as int? ?? 0);
  }
}

class ReplayEvents extends EventClient {
  final commits = StreamController<DeviceEvent>.broadcast();
  final states = StreamController<EventConnectionState>.broadcast();
  @override
  Stream<DeviceEvent> get events => commits.stream;
  @override
  Stream<EventConnectionState> get connectionStates => states.stream;

  void wake(int generation) => commits.add(
    DeviceEvent(
      type: 'RecognitionResultCommitted',
      payload: {'recognition_job_id': 'job', 'event_seq': 2},
      timestamp: DateTime.now(),
      connectionGeneration: generation,
    ),
  );
}

void main() {
  late ReplayApi api;
  late MemoryMultiBirdCache cache;
  late AppDataChangeBus bus;
  late RecognitionRepository repo;
  late StreamSubscription<AppDataChange> subscription;
  final facts = <RecognitionFactsChanged>[];
  setUp(() {
    api = ReplayApi()..configure(Uri.parse('http://box-a.local'));
    cache = MemoryMultiBirdCache();
    bus = AppDataChangeBus();
    facts.clear();
    subscription = bus.changes.where((v) => v is RecognitionFactsChanged).cast<RecognitionFactsChanged>().listen(facts.add);
    repo = RecognitionRepository(api, cache, bus, () => 'box-a');
  });
  tearDown(() async {
    repo.dispose();
    await subscription.cancel();
    await bus.dispose();
    await api.dispose();
  });
  test('album receives paged facts before Tasks opens and replays only unfinished jobs on reconnect', () async {
    final events = ReplayEvents();
    addTearDown(events.dispose);
    addTearDown(events.commits.close);
    addTearDown(events.states.close);
    final cursors = <int>[];
    api.next = (_, cursor) async {
      cursors.add(cursor);
      return page([event(cursor + 1)], high: cursor == 2 ? 3 : 2, more: cursor == 0)..['state'] = cursor == 2 ? 'completed' : 'running';
    };
    repo.bindEvents(events);
    events.wake(1);
    await pumpEventQueue();
    expect(cursors, isEmpty);
    events.wake(0);
    await pumpEventQueue();
    expect(cursors, [0, 1]);
    events.states.add(EventConnectionState.disconnected);
    events.states.add(EventConnectionState.connected);
    await pumpEventQueue();
    events.states.add(EventConnectionState.connected);
    await pumpEventQueue();
    expect(cursors, [0, 1, 2]);
    expect(facts.expand((e) => e.fileIds), ['file-1', 'file-2', 'file-3']);
  });

  test('completion without more matches wakes the gallery for its final snapshot', () async {
    final events = ReplayEvents();
    addTearDown(events.dispose);
    addTearDown(events.commits.close);
    addTearDown(events.states.close);
    repo.bindEvents(events);
    final finished = <AnalysisCompleted>[];
    final sub = bus.changes.where((e) => e is AnalysisCompleted).cast<AnalysisCompleted>().listen(finished.add);
    addTearDown(sub.cancel);
    for (final state in ['running', 'completed']) {
      events.commits.add(
        DeviceEvent(
          type: 'job_updated',
          payload: {
            'job': {'job_type': 'analysis', 'job_id': 'job', 'job_state': state, 'source_project_id': 'project'},
          },
          timestamp: DateTime.now(),
          connectionGeneration: 0,
        ),
      );
    }
    await pumpEventQueue();
    expect(finished.single.projectId, 'project');
    expect(finished.single.deviceId, 'box-a');
    expect(api.calls, 0);
  });

  test('durable replay recovers missing wakeups and duplicate wakeups do not duplicate accepted facts', () async {
    api.next = (_, cursor) async => page(cursor == 0 ? [event(1)] : [], high: 1);
    await Future.wait([repo.sync('job'), repo.sync('job'), repo.sync('job')]);
    await pumpEventQueue();
    expect(facts, hasLength(1));
    expect(facts.single.fileIds, {'file-1'});
    expect(api.calls, lessThanOrEqualTo(2));
  });
  for (final change in ['ABA', 'authentication']) {
    test('late replay after $change cannot advance the cursor or publish facts', () async {
      final pending = Completer<Map<String, dynamic>>();
      api.next = (_, _) => pending.future;
      final work = repo.sync('job');
      await pumpEventQueue();
      if (change == 'ABA') {
        api.configure(Uri.parse('http://box-b.local'));
        api.configure(Uri.parse('http://box-a.local'));
      } else {
        api.setSession(accessToken: 'new-fixture-session');
      }
      pending.complete(page([event(1)]));
      await work;
      await pumpEventQueue();
      expect(facts, isEmpty);
      expect(cache.values, isEmpty);
      expect(repo.snapshot('job'), isNull);
    });
  }
  test('facts spanning projects are invalidated in separate owned project sets', () async {
    api.next = (_, _) async => page([event(1, project: 'a'), event(2, project: 'b'), event(3, project: 'a')]);
    await repo.sync('job');
    await pumpEventQueue();
    expect(facts, hasLength(2));
    expect(facts.singleWhere((v) => v.projectId == 'a').fileIds, {'file-1', 'file-3'});
    expect(facts.singleWhere((v) => v.projectId == 'b').fileIds, {'file-2'});
  });
  for (final invalid in ['gap', 'top job', 'row job', 'no progress', 'missing tail', 'negative', 'fraction', 'wrong paging']) {
    test('malformed $invalid never commits a partial page', () async {
      api.next = (_, _) async {
        final value = page([event(1)]);
        switch (invalid) {
          case 'gap':
            value['items'] = [event(2)];
            value['last_event_seq'] = 2;
          case 'top job':
            value['recognition_job_id'] = 'other';
          case 'row job':
            value['items'] = [event(1, job: 'other')];
          case 'no progress':
            value['items'] = [];
            value['has_more'] = true;
          case 'missing tail':
            value['last_event_seq'] = 2;
          case 'negative':
            value['last_event_seq'] = -1;
          case 'fraction':
            (value['items'] as List).first['event_seq'] = 1.5;
          case 'wrong paging':
            value['has_more'] = 'true';
        }
        return value;
      };
      await expectLater(repo.sync('job'), throwsA(anyOf(isA<StateError>(), isA<ProtocolCompatibilityException>())));
      await pumpEventQueue();
      expect(facts, isEmpty);
      expect(cache.values, isEmpty);
    });
  }
  test('failed cursor storage replays facts without fabricating an advanced durable cursor', () async {
    api.next = (_, cursor) async => page(cursor == 0 ? [event(1)] : [], high: 1);
    cache.failWrites = true;
    await expectLater(repo.sync('job'), throwsStateError);
    await pumpEventQueue();
    expect(facts, hasLength(1));
    cache.failWrites = false;
    await repo.sync('job');
    await pumpEventQueue();
    expect(facts, hasLength(2));
    expect(cache.read<int>('recognition-cursor:box-a:job'), 1);
  });
  test('pagination budget retains the last complete cursor for a later refresh', () async {
    api.next = (_, cursor) async => page([event(cursor + 1)], high: 1000, more: true);
    await expectLater(repo.sync('job'), throwsA(isA<ProtocolCompatibilityException>()));
    expect(api.calls, 200);
    expect(cache.read<int>('recognition-cursor:box-a:job'), 200);
    api.next = (_, cursor) async {
      final end = (cursor + 100).clamp(0, 1000);
      return page([for (var i = cursor + 1; i <= end; i++) event(i)], high: 1000, more: end < 1000);
    };
    await repo.sync('job');
  });
  test('opaque job IDs are encoded as a single URI segment', () {
    expect(ApiEndpoints.recognitionEvents('job/?# 中文'), contains(Uri.encodeComponent('job/?# 中文')));
  });
  test('active job snapshots are bounded while durable cursors remain', () async {
    api.next = (path, _) async => page([], job: Uri.decodeComponent(path.split('/')[4]), high: 0);
    for (var i = 0; i < 70; i++) {
      await repo.sync('job-$i');
    }
    expect(repo.snapshot('job-0'), isNull);
    expect(repo.snapshot('job-69'), isNotNull);
  });
}
