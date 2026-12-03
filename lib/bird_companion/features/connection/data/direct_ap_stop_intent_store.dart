import 'dart:async';
import 'package:aves/bird_companion/features/connection/data/direct_ap_pending_store.dart';
import 'package:aves/bird_companion/features/connection/domain/direct_ap_stop_intent.dart';

/// Separate encrypted record also works when the old AP profile is absent.
/// Serialization and request comparison prevent a late ack clearing a new stop.
final class DirectApStopIntentStore {
  DirectApStopIntentStore(this.storage);
  final DirectApAuthorizationStore storage;
  Future<void> _writes = Future<void>.value();
  Future<T> _serial<T>(Future<T> Function() work) {
    final next = _writes.then((_) => work());
    _writes = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  String _key(String device) => 'stop-intent-v1:$device';
  Future<DirectApStopIntent?> read(String device) => _serial(() async {
    final value = await storage.load(_key(device));
    return value == null ? null : DirectApStopIntent.fromJson(value, device);
  });
  Future<void> write(DirectApStopIntent intent) => _serial(() => storage.write(_key(intent.deviceId), intent.toJson()));
  Future<void> observe(String device, String request, {String? operationId, String? mode}) => _serial(() async {
    final value = await storage.load(_key(device));
    if (value == null) return;
    final current = DirectApStopIntent.fromJson(value, device);
    if (current.requestId != request) return;
    await storage.write(_key(device), current.observed(operationId: operationId, mode: mode).toJson());
  });
  Future<void> clear(String device, String request) => _serial(() async {
    final value = await storage.load(_key(device));
    if (value != null && DirectApStopIntent.fromJson(value, device).requestId == request) await storage.remove(_key(device));
  });
}
