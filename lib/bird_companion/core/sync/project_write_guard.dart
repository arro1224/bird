import 'dart:async';
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';

class ProjectWriteBlocked implements Exception {
  const ProjectWriteBlocked();
}

final _guards = Expando<Map<Object, bool Function(String, String?)>>('project_write_guards');
final _deviceWrites = Expando<Map<String, Future<void>>>('project_device_write_gate');
Future<T> _deviceWrite<T>(PendingOperationStore store, String device, Future<T> Function() action) async {
  final writes = _deviceWrites[store] ??= <String, Future<void>>{};
  final task = (writes[device] ?? Future<void>.value()).then((_) => action());
  final tail = task.then<void>((_) {}, onError: (Object _, StackTrace _) {});
  writes[device] = tail;
  try {
    return await task;
  } finally {
    if (identical(writes[device], tail)) unawaited(writes.remove(device));
  }
}

/// Additive adapter over the frozen legacy project mutex. All photo writes
/// check the guard inside that same mutex; subject replay uses the mutex itself.
extension GuardedProjectWrites on PendingOperationStore {
  void registerProjectGuard(Object owner, bool Function(String, String?) guard) {
    (_guards[this] ??= <Object, bool Function(String, String?)>{})[owner] = guard;
  }

  void unregisterProjectGuard(Object owner) => _guards[this]?.remove(owner);
  Future<T> serializeSubjectProject<T>(String device, String project, Future<T> Function() action) => _deviceWrite(this, device, () => serializeProject(device, project, action));
  Future<T> serializeProjectGuarded<T>(String device, String? project, Future<T> Function() action) {
    Future<T> guarded() => serializeProject(device, project, () {
      for (final guard in _guards[this]?.values ?? <bool Function(String, String?)>[]) {
        bool blocked;
        try {
          blocked = guard(device, project);
        } catch (_) {
          blocked = true;
        }
        if (blocked) throw const ProjectWriteBlocked();
      }
      return action();
    });
    // Without the multibird module, preserve legacy cross-project concurrency.
    return _guards[this]?.isNotEmpty == true ? _deviceWrite(this, device, guarded) : guarded();
  }
}
