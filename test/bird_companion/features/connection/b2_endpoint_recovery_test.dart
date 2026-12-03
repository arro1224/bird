import 'dart:async';

import 'package:aves/bird_companion/core/models/device_models.dart';
import 'package:aves/bird_companion/core/storage/cache_schema_migrator.dart';
import 'package:aves/bird_companion/features/connection/data/connection_api.dart';
import 'package:aves/bird_companion/features/connection/data/connection_repository_impl.dart';
import 'package:aves/bird_companion/features/connection/data/device_discovery_source.dart';
import 'package:aves/bird_companion/features/connection/domain/connection_cancellation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'direct_ap_handoff_test.dart' show MemoryHandoffStorage, until;

final _old = DeviceConnection(id: 'bbx-82f41c9e7a3d4b68a1501e21e536c649', name: 'box', baseUri: Uri.parse('http://192.0.2.10:8080'), networkMode: NetworkMode.infrastructureSta);
final _fresh = _old.copyWith(baseUri: Uri.parse('http://192.0.2.20:8080'));
DeviceStatus _status(DeviceConnection device) => DeviceStatus(connection: device, card: const CardStatus(inserted: true, readable: true));

void main() {
  Future<MemoryHandoffStorage> saved() async {
    final storage = MemoryHandoffStorage();
    await storage.write(CacheSchemaMigrator.activeDeviceKey, _old.toJson());
    return storage;
  }

  test('B2 stuck old IP is bounded; live discovery verifies the same device and resets clients first', () async {
    final storage = await saved();
    final lateOld = Completer<DeviceStatus>();
    final order = <String>[];
    CancelToken? oldToken;
    final repository = ConnectionRepositoryImpl(
      _Api((uri, expected, token) async {
        expect(expected, _old.id);
        if (uri == _old.baseUri) {
          oldToken = token;
          return lateOld.future;
        }
        order.add('health-auth-ws');
        return _status(_fresh);
      }),
      storage,
      KnownDeviceDiscoverySource(() async {
        expect(oldToken!.isCancelled, true);
        return [DeviceConnection(id: 'another-box', name: 'other', baseUri: _fresh.baseUri, networkMode: NetworkMode.infrastructureSta), _fresh];
      }),
      savedProbeBudget: const Duration(milliseconds: 20),
    );
    repository.beforeEndpointChange = (_) async {
      order.add('reset');
    };
    repository.diagnostic = (_) => throw StateError('journal full');
    expect((await repository.reconnect()).connection.baseUri, _fresh.baseUri);
    expect(order, ['reset', 'health-auth-ws']);
    lateOld.complete(_status(_old));
    await Future<void>.delayed(Duration.zero);
    expect((await repository.savedDevice())!.baseUri, _fresh.baseUri);
  });

  test('B2 healthy identity probe does not give slow auth and WS the short old-IP budget', () async {
    final storage = await saved();
    final repository = ConnectionRepositoryImpl(
      _Api((uri, expected, token) async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(token!.isCancelled, false);
        return _status(_old);
      }),
      storage,
      KnownDeviceDiscoverySource(() async => throw StateError('healthy saved endpoint needs no discovery')),
      savedProbeBudget: const Duration(milliseconds: 10),
      endpointBudget: const Duration(milliseconds: 200),
    );
    var probes = 0;
    repository.probeSavedEndpoint = (device, token) async {
      probes++;
      expect(device.id, _old.id);
    };
    expect((await repository.reconnect()).connection.baseUri, _old.baseUri);
    expect(probes, 1);
  });

  test('B2 stuck public old-IP probe times out before any credential handshake', () async {
    final storage = await saved();
    final gate = Completer<void>();
    final calls = <Uri>[];
    final repository = ConnectionRepositoryImpl(
      _Api((uri, expected, token) async {
        calls.add(uri);
        return _status(_fresh);
      }),
      storage,
      KnownDeviceDiscoverySource(() async => [_fresh]),
      savedProbeBudget: const Duration(milliseconds: 10),
    );
    repository.probeSavedEndpoint = (device, token) => gate.future;
    expect((await repository.reconnect()).connection.baseUri, _fresh.baseUri);
    expect(calls, [_fresh.baseUri]);
    gate.complete();
  });
  test('B2 no mDNS result uses only the authorized same-device BLE STA candidate', () async {
    final storage = await saved();
    final calls = <Uri>[];
    final repository = ConnectionRepositoryImpl(
      _Api((uri, expected, token) async {
        calls.add(uri);
        expect(expected, _old.id);
        if (uri == _old.baseUri) throw TimeoutException('old');
        return _status(_fresh);
      }),
      storage,
      KnownDeviceDiscoverySource(() async => []),
    );
    var resolutions = 0;
    repository.resolveAuthorizedStaEndpoint = (device, token) async {
      resolutions++;
      expect(device, _old.id);
      token.throwIfCancellationRequested();
      return _fresh.baseUri;
    };
    expect((await repository.reconnect()).connection.baseUri, _fresh.baseUri);
    expect(calls, [_old.baseUri, _fresh.baseUri]);
    expect(resolutions, 1);
  });

  test('B2 a discovered endpoint returning another identity cannot become the saved address', () async {
    final storage = await saved();
    final repository = ConnectionRepositoryImpl(
      _Api((uri, expected, token) async {
        if (uri == _old.baseUri) throw TimeoutException('old');
        return _status(DeviceConnection(id: 'wrong-device', name: 'other', baseUri: _fresh.baseUri, networkMode: NetworkMode.infrastructureSta));
      }),
      storage,
      KnownDeviceDiscoverySource(() async => [_fresh]),
    );
    await expectLater(repository.reconnect(), throwsA(isA<Exception>()));
    expect((await repository.savedDevice())!.baseUri, _old.baseUri);
  });

  test('B2 timed-out BLE resolution cannot later probe or persist its candidate', () async {
    final storage = await saved();
    final late = Completer<Uri?>();
    final calls = <Uri>[];
    CancelToken? resolverToken;
    final repository = ConnectionRepositoryImpl(
      _Api((uri, expected, token) async {
        calls.add(uri);
        throw TimeoutException('old');
      }),
      storage,
      KnownDeviceDiscoverySource(() async => []),
      endpointBudget: const Duration(milliseconds: 20),
    );
    repository.resolveAuthorizedStaEndpoint = (_, token) {
      resolverToken = token;
      return late.future;
    };
    await expectLater(repository.reconnect(), throwsA(isA<TimeoutException>()));
    expect(resolverToken!.isCancelled, true);
    late.complete(_fresh.baseUri);
    await Future<void>.delayed(Duration.zero);
    expect(calls, [_old.baseUri]);
    expect((await repository.savedDevice())!.baseUri, _old.baseUri);
  });

  test('B2 cancellation during discovery prevents a late handshake', () async {
    final storage = await saved();
    final discovery = Completer<List<DeviceConnection>>();
    var discoveries = 0, handshakes = 0;
    final repository = ConnectionRepositoryImpl(
      _Api((uri, expected, token) async {
        handshakes++;
        throw TimeoutException('old');
      }),
      storage,
      KnownDeviceDiscoverySource(() {
        discoveries++;
        return discovery.future;
      }),
    );
    final token = CancelToken();
    final work = repository.reconnect(cancelToken: token);
    final rejected = expectLater(work, throwsA(isA<DioException>()));
    await until(() => discoveries == 1);
    token.cancel('new intent');
    await rejected;
    discovery.complete([_fresh]);
    await Future<void>.delayed(Duration.zero);
    expect(handshakes, 1);
    expect((await repository.savedDevice())!.baseUri, _old.baseUri);
  });

  test('B2 current discovery never adds stale cached devices', () async {
    final storage = await saved();
    final repository = ConnectionRepositoryImpl(_Api((_, _, _) async => _status(_old)), storage, KnownDeviceDiscoverySource(() async => []));
    expect(await repository.discoverCurrent(), isEmpty);
    expect(await repository.savedDevice(), isNotNull);
  });
}

class _Api implements ConnectionApi {
  _Api(this.read);
  final Future<DeviceStatus> Function(Uri, String?, CancelToken?) read;
  @override
  Future<DeviceStatus> handshake(Uri uri, NetworkMode mode, {String? expectedDeviceId, CancelToken? cancelToken}) => read(uri, expectedDeviceId, cancelToken);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
