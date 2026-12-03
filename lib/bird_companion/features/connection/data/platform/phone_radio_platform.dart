import 'dart:async';
import 'package:aves/bird_companion/features/connection/domain/connection_cancellation.dart';
import 'package:aves/bird_companion/features/connection/domain/phone_radio_readiness.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

final class PhoneRadioPlatform implements PhoneRadioReadiness {
  PhoneRadioPlatform({this.channel = const MethodChannel('bird_companion/phone_radios'), this.diagnostic});
  final MethodChannel channel;
  final void Function(Map<String, dynamic>)? diagnostic;
  int _sequence = 0;

  @override
  Future<void> ensurePhoneRadio(PhoneRadio radio, CancelToken cancellation) async {
    cancellation.throwIfCancellationRequested();
    final id = 'radio-${DateTime.now().microsecondsSinceEpoch}-${++_sequence}';
    var active = true;
    unawaited(
      cancellation.whenCancel.then((_) async {
        if (!active) return;
        try {
          await channel.invokeMethod<void>('cancel', {'request_id': id});
        } catch (_) {}
      }),
    );
    try {
      final result = await Future.any([
        channel.invokeMapMethod<String, dynamic>('ensureEnabled', {'radio': radio.name, 'request_id': id}),
        cancellation.whenCancel.then<Map<String, dynamic>?>((error) => throw error),
      ]);
      cancellation.throwIfCancellationRequested();
      if (result == null) throw PhoneRadioException(radio, PhoneRadioFailure.unavailable);
      try {
        diagnostic?.call({
          'event': 'phone_radio_readiness',
          'radio': radio.name,
          for (final key in ['outcome', 'enabled_before', 'enabled_after', 'action', 'component', 'request_generation', 'elapsed_ms', 'window_has_focus'])
            if (result[key] is bool || result[key] is int || result[key] is String && (result[key] as String).length <= 180) key: result[key],
        });
      } catch (_) {}
      if (result['outcome'] == 'ready' && result['enabled_after'] == true) return;
      throw PhoneRadioException(radio, switch (result['outcome']) {
        'declined' => PhoneRadioFailure.declined,
        'permission_denied' => PhoneRadioFailure.permissionDenied,
        'unsupported' => PhoneRadioFailure.unsupported,
        'timeout' => PhoneRadioFailure.timeout,
        _ => PhoneRadioFailure.unavailable,
      });
    } on PlatformException {
      throw PhoneRadioException(radio, PhoneRadioFailure.unavailable);
    } finally {
      active = false;
    }
  }

  @override
  Future<void> openPhoneRadioSettings(PhoneRadio radio) => channel.invokeMethod<void>('openSettings', {'radio': radio.name});

  @override
  Future<void> openNativeWifiProbe() => channel.invokeMethod<void>('openWifiProbe');
}
