import 'dart:async';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/data/project_files_event_bridge.dart';
import 'package:aves/bird_companion/core/network/event_client.dart';
import 'package:flutter_test/flutter_test.dart';

class _Events extends EventClient {
  final controller = StreamController<DeviceEvent>.broadcast();
  int generation = 7;
  @override
  Stream<DeviceEvent> get events => controller.stream;
  @override
  bool isFromCurrentConnection(DeviceEvent event) => event.connectionGeneration == generation;
}

void main() {
  late _Events events;
  late AppDataChangeBus bus;
  late ProjectFilesEventBridge bridge;
  late StreamSubscription<AppDataChange> subscription;
  final received = <ProjectFilesChanged>[];
  String? device = 'box-a';
  setUp(() {
    events = _Events();
    bus = AppDataChangeBus();
    device = 'box-a';
    received.clear();
    subscription = bus.changes.where((e) => e is ProjectFilesChanged).cast<ProjectFilesChanged>().listen(received.add);
    bridge = ProjectFilesEventBridge(events: events, changes: bus, connectedDeviceId: () => device);
  });
  tearDown(() async {
    await bridge.cancel();
    await subscription.cancel();
    await events.controller.close();
    await events.dispose();
    await bus.dispose();
  });
  void send(Object? version, {Object? project = 'project', int? generation, String resource = 'files'}) =>
      events.controller.add(DeviceEvent(type: 'project_updated', payload: {'version': version, 'project_id': project, 'resource': resource}, timestamp: DateTime.utc(2026, 12, 10), connectionGeneration: generation ?? events.generation));
  test('duplicate and older project versions cannot trigger a refresh storm', () async {
    send(31);
    send(31);
    send(30);
    send(32);
    await pumpEventQueue();
    expect(received.map((e) => e.version), [31, 32]);
  });
  test('queued old socket callback cannot acquire the new device owner', () async {
    device = 'box-b';
    events.generation++;
    send(31, generation: 7);
    await pumpEventQueue();
    expect(received, isEmpty);
  });
  test('a verified new connection may replay its high-water notification for REST recovery', () async {
    send(31);
    await pumpEventQueue();
    events.generation++;
    send(31);
    await pumpEventQueue();
    expect(received, hasLength(2));
  });
  test('malformed versions and project IDs are not invalidations', () async {
    for (final version in [-1, 1.5, null, 9007199254740992]) {
      send(version);
    }
    send(1, project: ' project');
    await pumpEventQueue();
    expect(received, isEmpty);
  });
  test('unknown resources and disconnected device notifications are ignored', () async {
    send(31, resource: 'subjects');
    device = null;
    send(32);
    await pumpEventQueue();
    expect(received, isEmpty);
  });
}
