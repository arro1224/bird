/// The user's stop intention survives lost BLE receipts and App restarts.
/// A confirmed mode is distinct from a verified HTTP/business connection.
final class DirectApStopIntent {
  const DirectApStopIntent({required this.deviceId, required this.requestId, required this.requestedAt, this.operationId, this.confirmedMode});
  final String deviceId, requestId;
  final DateTime requestedAt;
  final String? operationId, confirmedMode;

  DirectApStopIntent observed({String? operationId, String? mode}) => DirectApStopIntent(
    deviceId: deviceId,
    requestId: requestId,
    requestedAt: requestedAt,
    operationId: operationId ?? this.operationId,
    confirmedMode: mode ?? confirmedMode,
  );
  Map<String, dynamic> toJson() => {'schema_version': 1, 'device_id': deviceId, 'request_id': requestId, 'requested_at': requestedAt.toUtc().toIso8601String(), 'operation_id': operationId, 'confirmed_mode': confirmedMode};
  factory DirectApStopIntent.fromJson(Map<String, dynamic> json, String expectedDevice) {
    final at = DateTime.tryParse(json['requested_at']?.toString() ?? '');
    if (json['schema_version'] != 1 ||
        json['device_id'] != expectedDevice ||
        json['request_id'] is! String ||
        (json['request_id'] as String).isEmpty ||
        at == null ||
        (json['operation_id'] != null && (json['operation_id'] is! String || (json['operation_id'] as String).isEmpty)) ||
        !{null, 'infrastructure_sta', 'none'}.contains(json['confirmed_mode'])) {
      throw const FormatException('Invalid AP stop intent');
    }
    return DirectApStopIntent(deviceId: expectedDevice, requestId: json['request_id'] as String, requestedAt: at, operationId: json['operation_id'] as String?, confirmedMode: json['confirmed_mode'] as String?);
  }
}

abstract interface class DirectApStopIntentRepository {
  Future<DirectApStopIntent?> readStopIntent(String deviceId);
}
