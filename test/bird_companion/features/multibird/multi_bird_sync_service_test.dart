import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_sync_service.dart';

class _Actions implements MultiBirdOfflineActions {
  final events = StreamController<void>.broadcast();
  bool connected = true;
  int calls = 0;
  final forces = <bool>[];
  Future<MultiBirdSyncReport> Function(bool)? run;
  @override
  Stream<void> get decisionChanges => events.stream;
  @override
  bool get canSynchronizeDecisions => connected;
  @override
  Future<MultiBirdSyncReport> synchronizeDecisions({bool force = false}) async {
    calls++;
    forces.add(force);
    return run == null ? const MultiBirdSyncReport() : run!(force);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Actions actions;
  late StreamController<void> sessions, transport, refresh, legacy;
  late MultiBirdSyncService service;
  late DateTime now;
  setUp(() {
    actions = _Actions();
    sessions = StreamController<void>.broadcast();
    transport = StreamController<void>.broadcast();
    refresh = StreamController<void>.broadcast();
    legacy = StreamController<void>.broadcast();
    now = DateTime.utc(2026, 12, 9);
    service = MultiBirdSyncService(actions, sessions: sessions.stream, transports: transport.stream, refreshes: refresh.stream, legacyChanges: legacy.stream, now: () => now);
  });
  tearDown(() async {
    await service.dispose();
    await Future.wait([actions.events.close(), sessions.close(), transport.close(), refresh.close(), legacy.close()]);
  });
  testWidgets('startup and verified reconnect wake the independent queue', (tester) async {
    actions.connected = false;
    var submitted = 0;
    actions.run = (_) async {
      if (actions.connected) submitted++;
      return const MultiBirdSyncReport();
    };
    service.start();
    await tester.pump();
    expect(submitted, 0);
    transport.add(null);
    await tester.pump();
    expect(submitted, 0);
    actions.connected = true;
    sessions.add(null);
    await tester.pump();
    expect(submitted, 1);
  });
  testWidgets('foreground refresh and legacy completion each wake replay', (tester) async {
    service.start();
    await tester.pump();
    final before = actions.calls;
    refresh.add(null);
    await tester.pump();
    legacy.add(null);
    await tester.pump();
    expect(actions.calls, before + 2);
  });
  testWidgets('backoff timer retries at due time and not on every frame', (tester) async {
    actions.run = (_) async => actions.calls == 1 ? MultiBirdSyncReport(remaining: 1, nextRetryAt: now.add(const Duration(seconds: 2))) : const MultiBirdSyncReport();
    service.start();
    await tester.pump();
    expect(actions.calls, 1);
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(actions.calls, 1);
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(actions.calls, 2);
  });
  testWidgets('coalesced wakeups do not issue overlapping drain passes', (tester) async {
    final gate = Completer<MultiBirdSyncReport>();
    actions.run = (_) async => actions.calls == 1 ? gate.future : const MultiBirdSyncReport();
    service.start();
    await tester.pump();
    sessions.add(null);
    transport.add(null);
    refresh.add(null);
    await tester.pump();
    expect(actions.calls, 1);
    gate.complete(const MultiBirdSyncReport(applied: 1));
    await tester.pump();
    expect(actions.calls, 2);
  });
  testWidgets('manual force arriving during a running pass is retained for the next pass', (tester) async {
    final gate = Completer<MultiBirdSyncReport>();
    actions.run = (_) async => actions.calls == 1 ? gate.future : const MultiBirdSyncReport();
    service.start();
    await tester.pump();
    final followup = service.synchronize(force: true);
    gate.complete(const MultiBirdSyncReport(applied: 1));
    await tester.pump();
    final report = await followup;
    expect(actions.forces, [false, true]);
    expect(report.applied, 1);
  });
  testWidgets('new work during the bounded second pass schedules a follow-up rather than being lost', (tester) async {
    actions.run = (_) async {
      if (actions.calls < 3) {
        actions.events.add(null);
        return const MultiBirdSyncReport(remaining: 1);
      }
      return const MultiBirdSyncReport();
    };
    service.start();
    await tester.pump();
    expect(actions.calls, 2);
    now = now.add(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(actions.calls, 3);
  });
  testWidgets('dispose cancels delayed replay and subscriptions', (tester) async {
    actions.run = (_) async => MultiBirdSyncReport(remaining: 1, nextRetryAt: now.add(const Duration(seconds: 5)));
    service.start();
    await tester.pump();
    await tester.runAsync(service.dispose);
    now = now.add(const Duration(seconds: 10));
    sessions.add(null);
    await tester.pump(const Duration(seconds: 10));
    expect(actions.calls, 1);
  });
  testWidgets('background storage error remains handled and waits before retry', (tester) async {
    actions.run = (_) async => throw StateError('storage unavailable');
    service.start();
    await tester.pump();
    expect(actions.calls, 1);
    expect(tester.takeException(), isNull);
    now = now.add(const Duration(seconds: 29));
    await tester.pump(const Duration(seconds: 29));
    expect(actions.calls, 1);
    await tester.runAsync(service.dispose);
  });
}
