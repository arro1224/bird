import 'dart:async';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/network/event_client.dart';

/// WebSocket notifications invalidate a bound project; REST supplies its data.
/// A queued event from an old connection cannot acquire the new device ID.
final class ProjectFilesEventBridge {
  ProjectFilesEventBridge({required EventClient events, required AppDataChangeBus changes, required String? Function() connectedDeviceId, void Function(Map<String, dynamic>)? diagnostic}) {
    _subscription = events.events.where((event) => event.type == 'project_updated').listen((event) {
      final deviceId = connectedDeviceId();
      final projectId = event.payload['project_id'];
      final version = event.payload['version'];
      if (!events.isFromCurrentConnection(event) || deviceId == null || deviceId.isEmpty || projectId is! String || projectId.isEmpty || version is! int || version < 0 || event.payload['resource'] != 'files') return;
      changes.publishChange(ProjectFilesChanged(deviceId: deviceId, projectId: projectId, version: version));
      try {
        diagnostic?.call({'event': 'gallery_project_event_received', 'device_id': deviceId, 'project_id': projectId, 'returned_project_version': version});
      } catch (_) {}
    });
  }
  late final StreamSubscription<DeviceEvent> _subscription;
  Future<void> cancel() => _subscription.cancel();
}
