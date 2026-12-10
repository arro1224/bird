import 'dart:async';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/network/event_client.dart';

/// WebSocket notifications invalidate a bound project; REST supplies its data.
/// A queued event from an old connection cannot acquire the new device ID.
final class ProjectFilesEventBridge {
  final _versions = <(String, int?, String), int>{};
  ProjectFilesEventBridge({required EventClient events, required AppDataChangeBus changes, required String? Function() connectedDeviceId, void Function(Map<String, dynamic>)? diagnostic}) {
    void reject(String reason, {String? deviceId, Object? projectId, Object? version}) {
      try {
        diagnostic?.call({
          'event': 'gallery_project_event_ignored',
          'release_reason': reason,
          'device_id': deviceId,
          'project_id': projectId is String ? projectId : null,
          'returned_project_version': version is int ? version : null,
        });
      } catch (_) {}
    }

    _subscription = events.events.where((event) => event.type == 'project_updated').listen((event) {
      final deviceId = connectedDeviceId();
      final projectId = event.payload['project_id'];
      final version = event.payload['version'];
      // 被丢弃的通知也要留痕：现场「旧回调覆盖/首屏不刷新」需要区分是代次、
      // 设备绑定还是字段问题，不能只看接受了哪些事件。
      if (!events.isFromCurrentConnection(event)) {
        reject('stale_connection', deviceId: deviceId, projectId: projectId, version: version);
        return;
      }
      if (deviceId == null || deviceId.isEmpty) {
        reject('no_device', projectId: projectId, version: version);
        return;
      }
      if (projectId is! String || projectId.isEmpty || projectId.trim() != projectId) {
        reject('missing_project', deviceId: deviceId, version: version);
        return;
      }
      if (version is! int || version < 0 || version > 9007199254740991) {
        reject('missing_version', deviceId: deviceId, projectId: projectId);
        return;
      }
      if (event.payload['resource'] != 'files') {
        reject('other_resource', deviceId: deviceId, projectId: projectId, version: version);
        return;
      }
      final key = (deviceId, event.connectionGeneration, projectId);
      if (version <= (_versions[key] ?? -1)) {
        reject('duplicate_or_older_version', deviceId: deviceId, projectId: projectId, version: version);
        return;
      }
      _versions.remove(key);
      _versions[key] = version;
      while (_versions.length > 256) {
        _versions.remove(_versions.keys.first);
      }
      changes.publishChange(ProjectFilesChanged(deviceId: deviceId, projectId: projectId, version: version));
      try {
        diagnostic?.call({'event': 'gallery_project_event_received', 'device_id': deviceId, 'project_id': projectId, 'returned_project_version': version});
      } catch (_) {}
    });
  }
  late final StreamSubscription<DeviceEvent> _subscription;
  Future<void> cancel() => _subscription.cancel();
}
