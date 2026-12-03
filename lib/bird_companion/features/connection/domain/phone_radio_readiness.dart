import 'package:dio/dio.dart';

enum PhoneRadio { bluetooth, wifi }

enum PhoneRadioFailure { declined, unavailable, permissionDenied, unsupported, timeout }

/// Local Android outcome. Never added to the box BLE error vocabulary.
final class PhoneRadioException implements Exception {
  const PhoneRadioException(this.radio, this.failure);
  final PhoneRadio radio;
  final PhoneRadioFailure failure;
  @override
  String toString() => 'PhoneRadioException(${radio.name}, ${failure.name})';
}

abstract interface class PhoneRadioReadiness {
  Future<void> ensurePhoneRadio(PhoneRadio radio, CancelToken cancellation);
  Future<void> openPhoneRadioSettings(PhoneRadio radio);
  Future<void> openNativeWifiProbe();
}
