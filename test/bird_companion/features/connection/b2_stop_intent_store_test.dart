import 'package:aves/bird_companion/features/connection/data/direct_ap_pending_store.dart';
import 'package:aves/bird_companion/features/connection/data/direct_ap_stop_intent_store.dart';
import 'package:aves/bird_companion/features/connection/domain/direct_ap_stop_intent.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final first = DirectApStopIntent(deviceId: 'box-a', requestId: 'request-a', requestedAt: DateTime.utc(2026, 12, 3));
  final next = DirectApStopIntent(deviceId: 'box-a', requestId: 'request-b', requestedAt: DateTime.utc(2026, 12, 3, 1));

  test('B2 stop record survives reopening without an AP profile and mode remains separate from acceptance', () async {
    final storage = MemoryDirectApAuthorizationStore();
    final store = DirectApStopIntentStore(storage);
    await store.write(first);
    await store.observe('box-a', 'request-a', operationId: 'operation-a');
    final reopened = DirectApStopIntentStore(storage);
    expect((await reopened.read('box-a'))!.operationId, 'operation-a');
    expect((await reopened.read('box-a'))!.confirmedMode, isNull);
    await reopened.observe('box-a', 'request-a', mode: 'infrastructure_sta');
    expect((await reopened.read('box-a'))!.confirmedMode, 'infrastructure_sta');
    expect(await reopened.read('box-b'), isNull);
  });

  test('B2 late ack and clear for an old request cannot change a newer stop', () async {
    final store = DirectApStopIntentStore(MemoryDirectApAuthorizationStore());
    await store.write(first);
    final write = store.write(next);
    final observe = store.observe('box-a', 'request-a', operationId: 'old-op', mode: 'none');
    final clear = store.clear('box-a', 'request-a');
    await Future.wait([write, observe, clear]);
    final current = (await store.read('box-a'))!;
    expect(current.requestId, 'request-b');
    expect(current.operationId, isNull);
    expect(current.confirmedMode, isNull);
  });

  test('B2 corrupt or cross-device record fails closed', () {
    expect(() => DirectApStopIntent.fromJson(first.toJson(), 'box-b'), throwsFormatException);
    expect(() => DirectApStopIntent.fromJson({...first.toJson(), 'confirmed_mode': 'direct_ap'}, 'box-a'), throwsFormatException);
  });
}
