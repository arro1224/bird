import 'package:aves/bird_companion/features/connection/domain/ble_connection_diagnostics.dart';
import 'package:aves/bird_companion/features/connection/data/ble/ble_critical_event_policy.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:aves/bird_companion/core/diagnostics/http_request_diagnostics.dart';
import 'package:aves/bird_companion/features/connection/data/platform/phone_radio_platform.dart';
import 'package:aves/bird_companion/features/connection/domain/connection_cancellation.dart';
import 'package:aves/bird_companion/features/connection/domain/phone_radio_readiness.dart';
import 'package:aves/bird_companion/features/connection/domain/provisioning_models.dart';
import 'package:aves/bird_companion/features/connection/presentation/network_provisioning_cubit.dart';
import 'package:aves/bird_companion/features/connection/presentation/provisioning_cubit.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fakes/fake_provisioning_repository.dart';

class _RadioRepository extends FakeProvisioningRepository implements PhoneRadioReadiness {
  final ready = Completer<void>();
  CancelToken? token;
  int readinessCalls = 0;
  @override
  Future<void> ensurePhoneRadio(PhoneRadio radio, CancelToken cancellation) async {
    readinessCalls++;
    token = cancellation;
    await Future.any([ready.future, cancellation.whenCancel.then<void>((e) => throw e)]);
    cancellation.throwIfCancellationRequested();
  }

  @override
  Future<void> openPhoneRadioSettings(PhoneRadio radio) async {}
  @override
  Future<void> openNativeWifiProbe() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final info = ProvisioningDeviceInfo.fromJson(jsonDecode(File('test/contracts/fixtures/ble-device-info.rc4.json').readAsStringSync()) as Map<String, dynamic>);

  test('B1 native monotonic clock and unknown SMP reason survive diagnostic export', () {
    final event = BleConnectionDiagnosticEvent.fromPlatform({
      'traceId': 'test-trace',
      'eventType': 'bond_state_changed',
      'occurredAtMs': 1796286000000,
      'nativeElapsedRealtimeMs': 12345,
      'connectionGeneration': 2,
      'sanitizedMessage': 'android_bond_reason=7',
      'resultCode': 'public_bonding_to_not_bonded',
    });
    final restored = BleConnectionDiagnosticEvent.fromJson(event.toJson());
    expect(restored.nativeElapsedRealtimeMs, 12345);
    expect(restored.sanitizedMessage, 'android_bond_reason=7');
    expect(BleCriticalEventPolicy.isCritical(event.toJson()), isTrue);
  });

  test('B0 keeps actual UUID v1 response ID and new diagnostic routes', () {
    final diagnostics = HttpRequestDiagnostics();
    final events = <Map<String, dynamic>>[];
    diagnostics.record = events.add;
    final options = RequestOptions(path: 'http://box/api/v1/feedback-capabilities');
    diagnostics.onRequest(options, RequestInterceptorHandler());
    diagnostics.onResponse(
      Response(
        requestOptions: options,
        statusCode: 200,
        headers: Headers.fromMap({
          'x-request-id': ['550e8400-e29b-11d4-a716-446655440000'],
        }),
      ),
      ResponseInterceptorHandler(),
    );
    expect(events.last['response_request_id'], '550e8400-e29b-11d4-a716-446655440000');
    expect(events.last['route'], '/api/v1/feedback-capabilities');
    expect(HttpRequestDiagnostics.safeRoute(Uri.parse('http://box/api/v1/jobs/private-id/round-cancellation')), '/api/v1/jobs/{id}/round-cancellation');
  });

  test('Wi-Fi readiness precedes every board AP start', () async {
    final repository = _RadioRepository();
    final cubit = NetworkProvisioningCubit(repository);
    addTearDown(cubit.close);
    addTearDown(repository.dispose);
    final start = cubit.startDirectAp(info);
    await Future<void>.delayed(Duration.zero);
    expect(repository.calls, isNot(contains('startDirectAp')));
    repository.ready.complete();
    await start;
    expect(repository.calls.where((call) => call == 'startDirectAp'), hasLength(1));
  });
  test('Wi-Fi decline never switches the board', () async {
    final repository = _RadioRepository();
    final cubit = NetworkProvisioningCubit(repository);
    addTearDown(cubit.close);
    addTearDown(repository.dispose);
    final start = cubit.startDirectAp(info);
    repository.ready.completeError(const PhoneRadioException(PhoneRadio.wifi, PhoneRadioFailure.declined));
    await start;
    expect(repository.calls, isNot(contains('startDirectAp')));
    expect(cubit.state.error, isA<PhoneRadioException>());
  });
  test('leaving Wi-Fi page cancels pending system continuation', () async {
    final repository = _RadioRepository();
    final cubit = NetworkProvisioningCubit(repository);
    addTearDown(cubit.close);
    addTearDown(repository.dispose);
    final start = cubit.startDirectAp(info);
    await Future<void>.delayed(Duration.zero);
    cubit.backToMethodSelection();
    repository.ready.complete();
    await start;
    expect(repository.token!.isCancelled, isTrue);
    expect(repository.calls, isNot(contains('startDirectAp')));
  });
  test('Bluetooth enable taps coalesce and success resumes scanning once', () async {
    final repository = _RadioRepository();
    final cubit = ProvisioningCubit(repository);
    addTearDown(cubit.close);
    addTearDown(repository.dispose);
    final first = cubit.enableBluetooth();
    await cubit.enableBluetooth();
    expect(repository.readinessCalls, 1);
    repository.ready.complete();
    await first;
    expect(repository.calls.where((call) => call == 'discover'), hasLength(1));
  });
  test('Bluetooth decline preserves explicit failure and never loops', () async {
    final repository = _RadioRepository();
    final cubit = ProvisioningCubit(repository);
    addTearDown(cubit.close);
    addTearDown(repository.dispose);
    final first = cubit.enableBluetooth();
    repository.ready.completeError(const PhoneRadioException(PhoneRadio.bluetooth, PhoneRadioFailure.declined));
    await first;
    expect(repository.readinessCalls, 1);
    expect(repository.calls, isNot(contains('discover')));
    expect(cubit.state.error, isA<PhoneRadioException>());
  });
  test('native cancelled request is scoped and late ready cannot continue', () async {
    const channel = MethodChannel('test/phone-radios');
    final calls = <MethodCall>[];
    final native = Completer<Map<String, dynamic>>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'ensureEnabled' ? native.future : null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final platform = PhoneRadioPlatform(channel: channel);
    final cancellation = CancelToken();
    final request = platform.ensurePhoneRadio(PhoneRadio.wifi, cancellation);
    final failure = expectLater(request, throwsA(isA<DioException>()));
    await Future<void>.delayed(Duration.zero);
    cancellation.cancel();
    await failure;
    await Future<void>.delayed(Duration.zero);
    native.complete({'outcome': 'ready', 'enabled_after': true});
    expect(calls.where((call) => call.method == 'cancel'), hasLength(1));
    expect(calls.last.arguments['request_id'], calls.first.arguments['request_id']);
  });
}
