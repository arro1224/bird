import 'dart:async';
import 'package:aves/bird_companion/features/connection/domain/provisioning_error.dart';
import 'package:aves/bird_companion/core/models/device_models.dart';
import 'package:aves/bird_companion/core/storage/diagnostic_storage.dart';
import '../domain/connection_attempt.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/storage/cache_schema_migrator.dart';
import 'package:aves/bird_companion/features/connection/data/connection_api.dart';
import 'package:aves/bird_companion/features/connection/data/device_discovery_source.dart';
import 'package:aves/bird_companion/features/connection/domain/connection_repository.dart';
import 'package:dio/dio.dart';
import 'package:aves/bird_companion/features/connection/domain/connection_cancellation.dart';
import 'package:aves/bird_companion/core/session/session_coordinator.dart';

class ConnectionRepositoryImpl implements ConnectionRepository, CurrentEndpointDiscovery {
  ConnectionRepositoryImpl(
    this._api,
    this._cache,
    this._discoverySource, {
    this.savedProbeBudget = const Duration(seconds: 3),
    this.discoveryBudget = const Duration(seconds: 4),
    this.endpointBudget = const Duration(seconds: 12),
  });
  final Duration savedProbeBudget, discoveryBudget, endpointBudget;
  // Probe only public identity within the short stale-address budget. A healthy
  // endpoint still receives the full auth/WS budget after that probe succeeds.
  Future<void> Function(DeviceConnection device, CancelToken cancellation)? probeSavedEndpoint;
  Future<Uri?> Function(String deviceId, CancelToken cancellation)? resolveAuthorizedStaEndpoint;
  Future<void> Function(CancelToken cancellation)? beforeEndpointChange;
  void Function(Map<String, dynamic>)? diagnostic;

  Future<T> _bounded<T>(Duration budget, CancelToken? parent, Future<T> Function(CancelToken) work) async {
    parent?.throwIfCancellationRequested();
    final child = CancelToken();
    final deadline = Completer<T>();
    var active = true;
    if (parent != null) {
      unawaited(
        parent.whenCancel.then((error) {
          if (active) child.cancel(error);
        }),
      );
    }
    final timer = Timer(budget, () {
      deadline.completeError(TimeoutException('Endpoint read deadline'));
      child.cancel('Endpoint read deadline');
    });
    try {
      return await Future.any([work(child), deadline.future, if (parent != null) parent.whenCancel.then<T>((error) => throw error)]);
    } finally {
      active = false;
      timer.cancel();
      child.cancel('Endpoint read finished');
    }
  }

  @override
  Future<List<DeviceConnection>> discoverCurrent({CancelToken? cancelToken}) => _bounded(discoveryBudget, cancelToken, (_) => _discoverySource.discover());

  final ConnectionApi _api;
  final DiagnosticStorage _cache;
  Future<void> _writes = Future<void>.value();

  Future<void> _persist(Future<void> Function() operation) {
    final write = _writes.catchError((Object _) {}).then((_) => operation());
    _writes = write;
    return write;
  }

  final DeviceDiscoverySource _discoverySource;

  @override
  Future<List<DeviceConnection>> discover() async {
    final discovered = await _discoverySource.discover();
    return _unique([...discovered, ...await recentDevices()]);
  }

  @override
  Future<List<DeviceConnection>> recentDevices() async {
    final raw =
        _cache.read<List<dynamic>>(CacheSchemaMigrator.recentDevicesKey) ??
        _cache.read<List<dynamic>>(
          CacheSchemaMigrator.legacyRecentDevicesKey,
        ) ??
        const [];
    return raw.whereType<Map>().map((value) => DeviceConnection.fromJson(Map<String, dynamic>.from(value))).where((device) => device.baseUri.host.isNotEmpty).toList();
  }

  @override
  Future<DeviceConnection?> savedDevice() async {
    final raw = _cache.read<Map>(CacheSchemaMigrator.activeDeviceKey) ?? _cache.read<Map>(CacheSchemaMigrator.legacyActiveDeviceKey);
    if (raw == null) return null;
    final device = DeviceConnection.fromJson(Map<String, dynamic>.from(raw));
    return device.baseUri.host.isEmpty ? null : device;
  }

  @override
  Future<DeviceStatus> connect(
    Uri baseUri, {
    required NetworkMode networkMode,
    CancelToken? cancelToken,
  }) async {
    final status = await _api.handshake(baseUri, networkMode, cancelToken: cancelToken);
    await _save(status, cancelToken);
    return status;
  }

  Future<DeviceStatus> connectExpected(Uri baseUri, {required NetworkMode networkMode, required String expectedDeviceId, CancelToken? cancelToken}) async {
    final status = await _api.handshake(baseUri, networkMode, expectedDeviceId: expectedDeviceId, cancelToken: cancelToken);
    await _save(status, cancelToken);
    return status;
  }

  @override
  Future<DeviceStatus> pair(
    Uri baseUri, {
    required NetworkMode networkMode,
    required String pairingCode,
    CancelToken? cancelToken,
  }) async {
    final status = await _api.pair(
      baseUri,
      networkMode,
      pairingCode: pairingCode,
      cancelToken: cancelToken,
    );
    await _save(status, cancelToken);
    return status;
  }

  Future<void> _save(
    DeviceStatus status,
    CancelToken? cancelToken,
  ) => _persist(
    () => ConnectionAttempt.runFor(cancelToken, 'saved_address_write', () async {
      cancelToken?.throwIfCancellationRequested();
      final device = status.connection;
      final recent = _unique([device, ...await recentDevices()]).take(10).toList();
      cancelToken?.throwIfCancellationRequested();
      await _cache.write(
        CacheSchemaMigrator.recentDevicesKey,
        recent.map((item) => item.toJson()).toList(),
      );
      cancelToken?.throwIfCancellationRequested();
      await _cache.write(
        CacheSchemaMigrator.activeDeviceKey,
        device.toJson(),
      );
      cancelToken?.throwIfCancellationRequested();
    }),
  );

  @override
  Future<DeviceStatus> reconnect({CancelToken? cancelToken}) async {
    final device = await savedDevice();
    cancelToken?.throwIfCancellationRequested();
    if (device == null) throw StateError('No saved device');
    Object? lastError;
    bool authenticationFailure(Object error) => error is EventSessionNotReadyException || error is PairingRequiredException || error is ApiException && {401, 403}.contains(error.statusCode);
    Future<DeviceStatus> verify(DeviceConnection candidate, Duration budget, String source) async {
      final result = await ConnectionAttempt.runFor(
        cancelToken,
        'endpoint_$source',
        () => _bounded(budget, cancelToken, (child) async {
          if (candidate.baseUri != device.baseUri) await beforeEndpointChange?.call(child);
          child.throwIfCancellationRequested();
          final status = await _api.handshake(candidate.baseUri, candidate.networkMode, expectedDeviceId: device.id, cancelToken: child);
          child.throwIfCancellationRequested();
          if (status.connection.id != device.id) throw const ProvisioningException(code: ProvisioningErrorCode.deviceIdMismatch, retryable: false);
          if (status.connection.networkMode != candidate.networkMode) throw const ProvisioningProtocolException('network_mode', 'Endpoint mode mismatch');
          return status;
        }),
      );
      cancelToken?.throwIfCancellationRequested();
      await _save(result, cancelToken);
      try {
        diagnostic?.call({'event': 'reconnect_endpoint_verified', 'device_id': device.id, 'endpoint_source': source, 'network_mode': result.connection.networkMode.wireValue});
      } catch (_) {
        /* Diagnostics must not affect the verified result. */
      }
      return result;
    }

    try {
      final probe = probeSavedEndpoint;
      if (probe != null) await _bounded(savedProbeBudget, cancelToken, (child) => probe(device, child));
      return await verify(device, probe == null ? savedProbeBudget : endpointBudget, 'saved');
    } catch (error) {
      if (authenticationFailure(error)) rethrow;
      lastError = error;
      cancelToken?.throwIfCancellationRequested();
    }
    final attempted = <String>{device.baseUri.toString()};
    List<DeviceConnection> discovered;
    try {
      discovered = await discoverCurrent(cancelToken: cancelToken);
    } catch (_) {
      cancelToken?.throwIfCancellationRequested();
      discovered = const [];
    }
    for (final candidate in discovered.where((item) => item.id == device.id && attempted.add(item.baseUri.toString())).take(2)) {
      try {
        return await verify(candidate, endpointBudget, 'discovery');
      } catch (error) {
        if (authenticationFailure(error)) rethrow;
        lastError = error;
        cancelToken?.throwIfCancellationRequested();
      }
    }
    final resolver = resolveAuthorizedStaEndpoint;
    if (resolver != null) {
      try {
        final endpoint = await _bounded(endpointBudget, cancelToken, (child) => resolver(device.id, child));
        cancelToken?.throwIfCancellationRequested();
        if (endpoint != null && attempted.add(endpoint.toString())) {
          return await verify(device.copyWith(baseUri: endpoint, networkMode: NetworkMode.infrastructureSta), endpointBudget, 'authorized_ble');
        }
      } catch (error) {
        if (authenticationFailure(error)) rethrow;
        lastError = error;
        cancelToken?.throwIfCancellationRequested();
      }
    }
    if (lastError != null) throw lastError;
    throw StateError('No verified endpoint for the saved device');
  }

  Future<void> rememberDynamicAddress({
    required String deviceId,
    required Uri baseUri,
    required NetworkMode networkMode,
    CancelToken? cancelToken,
  }) => _persist(() async {
    cancelToken?.throwIfCancellationRequested();
    final saved = await savedDevice();
    final recent = await recentDevices();
    cancelToken?.throwIfCancellationRequested();
    DeviceConnection? previous = saved?.id == deviceId ? saved : null;
    if (previous == null) {
      for (final device in recent) {
        if (device.id == deviceId) {
          previous = device;
          break;
        }
      }
    }
    final updated = DeviceConnection(
      id: deviceId,
      name: previous?.name ?? '拍鸟盒子',
      baseUri: baseUri,
      networkMode: networkMode,
      apiVersion: previous?.apiVersion,
      signalStrength: previous?.signalStrength,
      isPaired: previous?.isPaired ?? true,
    );
    final nextRecent = _unique([
      updated,
      ...recent,
    ]).take(10).toList();
    await _cache.write(
      CacheSchemaMigrator.recentDevicesKey,
      nextRecent.map((item) => item.toJson()).toList(),
    );
    cancelToken?.throwIfCancellationRequested();
    await _cache.write(
      CacheSchemaMigrator.activeDeviceKey,
      updated.toJson(),
    );
    cancelToken?.throwIfCancellationRequested();
  });

  @override
  Future<void> disconnect() => _api.disconnect();

  @override
  Future<void> forgetDevice() async {
    final device = await savedDevice();
    if (device == null) {
      await _api.disconnect();
    } else {
      await _api.forget(device.id);
    }
    await _cache.remove(CacheSchemaMigrator.activeDeviceKey);
    await _cache.remove(CacheSchemaMigrator.recentDevicesKey);
    await _cache.remove(CacheSchemaMigrator.legacyActiveDeviceKey);
    await _cache.remove(CacheSchemaMigrator.legacyRecentDevicesKey);
  }

  List<DeviceConnection> _unique(List<DeviceConnection> devices) {
    final ids = <String>{};
    return devices.where((device) => ids.add(device.id.isEmpty ? device.baseUri.toString() : device.id)).toList();
  }
}
