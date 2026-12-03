import 'package:aves/bird_companion/features/gallery/domain/photo_local_filter_engine.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/data/project_files_event_bridge.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/connectivity_monitor.dart';
import 'package:aves/bird_companion/core/network/event_client.dart';
import 'package:aves/bird_companion/core/storage/local_cache.dart';
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';
import 'package:aves/bird_companion/features/gallery/data/photo_api.dart';
import 'package:aves/bird_companion/features/gallery/data/photo_local_query_executor.dart';
import 'package:aves/bird_companion/features/gallery/data/photo_repository_impl.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

import 'b5_version_convergence_test.dart' show page, until;

void main() {
  for (final versions in <List<int?>>[
    [1, 2],
    [2, 1],
    [1, null],
    [null, 1],
  ]) {
    test('B5 local scan rejects mixed project snapshots $versions before caching a complete candidate set', () async {
      var writes = 0;
      final executor = PhotoLocalQueryExecutor((_, query) async => query.cursor == null ? page(versions[0], 'a', next: 'second') : page(versions[1], 'b'), (_) async => [], const PhotoLocalFilterEngine(), null, (_, _, _, _) async {
        writes++;
      });
      await expectLater(executor.page('trip', const PhotoQuery(keepState: 'keep')), throwsA(isA<PhotoSnapshotChanged>()));
      expect(writes, 0);
    });
  }

  test('B5 stable scan, cached candidates and local pagination retain the authoritative project version', () async {
    PhotoCandidateSnapshot? snapshot;
    final executor = PhotoLocalQueryExecutor((_, query) async => query.cursor == null ? page(5, 'a', next: 'second') : page(5, 'b'), (_) async => [], const PhotoLocalFilterEngine(), (_, _) => snapshot, (_, _, value, _) async {
      snapshot = value;
    });
    final first = await executor.page('trip', const PhotoQuery(keepState: 'keep', pageSize: 1));
    expect(first.projectVersion, 5);
    final more = await executor.page('trip', const PhotoQuery(keepState: 'keep', pageSize: 1).next(first.nextCursor));
    expect(more.projectVersion, 5);
    expect(more.items.single.id, 'b');
    final cached = await executor.page('trip', const PhotoQuery(keepState: 'keep'));
    expect(cached.projectVersion, 5);
    expect(cached.fromCache, true);
  });

  test('B5 legacy all-unversioned scan remains usable without inventing a version', () async {
    final executor = PhotoLocalQueryExecutor((_, query) async => page(null, 'legacy'), (_) async => []);
    final result = await executor.page('trip', const PhotoQuery(keepState: 'keep'));
    expect(result.projectVersion, isNull);
    expect(result.resultComplete, true);
  });

  test('B5 explicit fresh repository read bypasses a completed local candidate cache', () async {
    final api = _Pages();
    final cache = _Cache();
    final repository = _repository(api, cache);
    final first = await repository.page('trip', const PhotoQuery(keepState: 'keep'));
    expect(first.projectVersion, 1);
    api.version = 2;
    final cached = await repository.page('trip', const PhotoQuery(keepState: 'keep'));
    expect(cached.fromCache, true);
    expect(cached.projectVersion, 1);
    expect(api.reads, 1);
    final fresh = await repository.freshPage('trip', const PhotoQuery(keepState: 'keep'));
    expect(fresh.projectVersion, 2);
    expect(fresh.fromCache, false);
    expect(api.reads, 2);
  });

  test('B5 invalidation waits for an old candidate disk write before the fresh snapshot is stored', () async {
    final api = _Pages();
    final cache = _DelayedCache();
    final repository = _repository(api, cache);
    final old = repository.page('trip', const PhotoQuery(keepState: 'keep'));
    final cancelled = expectLater(old, throwsA(isA<PhotoQueryCancelled>()));
    await cache.started.future;
    final invalidation = repository.invalidateLocalQueries('trip');
    api.version = 2;
    final fresh = repository.freshPage('trip', const PhotoQuery(keepState: 'keep'));
    await Future<void>.delayed(Duration.zero);
    expect(api.reads, 1, reason: 'Fresh readers wait for invalidation and the previous write.');
    cache.release.complete();
    await invalidation;
    await cancelled;
    expect((await fresh).projectVersion, 2);
    final cached = await repository.page('trip', const PhotoQuery(keepState: 'keep'));
    expect(cached.projectVersion, 2);
    expect(cached.items.single.id, 'v2');
  });

  test('B5 PhotoApi rejects a previous session response before repository cache writes', () async {
    final client = _DelayedClient()..configure(Uri.parse('http://192.0.2.1:8080'));
    addTearDown(client.dispose);
    final work = PhotoApi(client).page('trip', const PhotoQuery());
    final rejected = expectLater(work, throwsA(isA<PhotoQueryCancelled>()));
    client.configure(Uri.parse('http://192.0.2.2:8080'));
    client.done.complete({'items': [], 'has_more': false, 'version': 1});
    await rejected;
  });

  test('B5 bridge rejects disconnected, stale-connection and malformed notifications', () async {
    final events = _Events(), bus = AppDataChangeBus();
    String? device = 'box-a';
    final seen = <AppDataChange>[];
    final subscription = bus.changes.listen(seen.add);
    final traces = <Map<String, dynamic>>[];
    // Diagnostics must not be able to break the bridge, but dropped events still
    // need a reason for the desktop/backend side to correlate F15.
    final bridge = ProjectFilesEventBridge(
      events: events,
      changes: bus,
      connectedDeviceId: () => device,
      diagnostic: (event) {
        traces.add(event);
        throw StateError('journal unavailable');
      },
    );
    addTearDown(() async {
      await bridge.cancel();
      await subscription.cancel();
      await events.dispose();
      await bus.dispose();
    });
    void emit(Map<String, dynamic> value, {int generation = 2}) => events.controller.add(DeviceEvent(type: 'project_updated', payload: value, timestamp: DateTime.utc(2026, 12, 3), connectionGeneration: generation));
    const valid = {'project_id': 'trip', 'version': 2, 'resource': 'files'};
    // 逐条 await，保证监听方看到的是当时的设备状态；否则后续把 device 置空
    // 会让前面的事件也按 no_device 落日志。
    emit(valid, generation: 1);
    await Future<void>.delayed(Duration.zero);
    emit({...valid, 'version': '2'});
    await Future<void>.delayed(Duration.zero);
    emit({...valid, 'resource': 'jobs'});
    await Future<void>.delayed(Duration.zero);
    emit({...valid, 'version': -1});
    await Future<void>.delayed(Duration.zero);
    device = null;
    emit(valid);
    await Future<void>.delayed(Duration.zero);
    expect(seen, isEmpty);
    device = 'box-b';
    emit(valid);
    await until(() => seen.length == 1);
    expect((seen.single as ProjectFilesChanged).deviceId, 'box-b');
    final ignored = traces.where((event) => event['event'] == 'gallery_project_event_ignored').toList();
    expect(ignored.map((event) => event['release_reason']), containsAll(['stale_connection', 'missing_version', 'other_resource', 'no_device']));
    expect(traces.any((event) => event['event'] == 'gallery_project_event_received'), isTrue);
  });

  test('B5 real HTTP and two WebSocket subscriptions update both first filtered galleries', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var version = 1;
    final sockets = <WebSocket>[];
    final clients = <ApiClient>[], events = <EventClient>[], bridges = <ProjectFilesEventBridge>[], buses = <AppDataChangeBus>[], galleries = <GalleryCubit>[];
    final subscription = server.listen((request) async {
      if (request.uri.path == '/ws') {
        final socket = await WebSocketTransformer.upgrade(request);
        sockets.add(socket);
        socket.listen((_) {});
        return;
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'data': {'version': version, 'items': page(version, 'photo-v$version').items.map((p) => p.toJson()).toList(), 'has_more': false},
        }),
      );
      await request.response.close();
    });
    addTearDown(() async {
      for (final gallery in galleries) {
        await gallery.close();
      }
      for (final bridge in bridges) {
        await bridge.cancel();
      }
      for (final event in events) {
        await event.dispose();
      }
      for (final client in clients) {
        await client.dispose();
      }
      for (final bus in buses) {
        await bus.dispose();
      }
      for (final socket in sockets) {
        await socket.close();
      }
      await subscription.cancel();
      await server.close(force: true);
    });
    final base = Uri.parse('http://127.0.0.1:${server.port}');
    for (var phone = 0; phone < 2; phone++) {
      final client = ApiClient()
        ..configure(base)
        ..setSession(accessToken: 'test-authorized-phone-$phone', apiVersion: 'v1');
      clients.add(client);
      final event = EventClient();
      events.add(event);
      final bus = AppDataChangeBus();
      buses.add(bus);
      bridges.add(ProjectFilesEventBridge(events: event, changes: bus, connectedDeviceId: () => 'box-a'));
      final gallery = GalleryCubit(_repository(PhotoApi(client), _Cache()), 'trip', null, bus, null, null, () => 'box-a');
      galleries.add(gallery);
      await event.connect(
        base.replace(scheme: 'ws', path: '/ws'),
        accessToken: 'test-authorized-phone-$phone',
      );
      await gallery.refresh(query: const PhotoQuery(keepState: 'keep'));
      expect(gallery.state.items.single.id, 'photo-v1');
    }
    await until(() => sockets.length == 2);
    version = 2;
    for (final socket in sockets) {
      socket.add(
        jsonEncode({
          'event_type': 'project_updated',
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'payload': {'project_id': 'trip', 'resource': 'files', 'version': 2},
        }),
      );
    }
    await until(() => galleries.every((g) => g.state.resultComplete && g.state.items.firstOrNull?.id == 'photo-v2'));
  });
}

PhotoRepositoryImpl _repository(PhotoApi api, _Cache cache) => PhotoRepositoryImpl(api, _Online(), PendingOperationStore.memory(), cache, () => 'box-a', () => 'box-a');

class _Pages implements PhotoApi {
  int version = 1, reads = 0;
  @override
  Future<PhotoPage> page(String batchId, PhotoQuery query) async {
    reads++;
    return pageValue();
  }

  PhotoPage pageValue() => _single(version, 'v$version');
  @override
  Future<List<SpeciesCandidate>> searchSpecies(String query) async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Cache implements LocalCache {
  final values = <String, Object?>{};
  @override
  T? read<T>(String key) => values[key] as T?;
  @override
  List<String> keysWithPrefix(String prefix) => values.keys.where((key) => key.startsWith(prefix)).toList();
  @override
  Future<void> write(String key, Object? value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Online implements ConnectivityMonitor {
  @override
  Future<bool> get hasNetwork async => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _DelayedCache extends _Cache {
  final started = Completer<void>(), release = Completer<void>();
  var blocked = false;
  @override
  Future<void> write(String key, Object? value) async {
    if (!blocked && key.startsWith('album:query-candidates:')) {
      blocked = true;
      started.complete();
      await release.future;
    }
    await super.write(key, value);
  }
}

class _DelayedClient extends ApiClient {
  final done = Completer<Map<String, dynamic>>();
  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? queryParameters, Map<String, String>? headers}) => done.future;
}

class _Events extends EventClient {
  final controller = StreamController<DeviceEvent>.broadcast();
  @override
  Stream<DeviceEvent> get events => controller.stream;
  @override
  bool isFromCurrentConnection(DeviceEvent event) => event.connectionGeneration == 2;
  @override
  Future<void> dispose() async {
    await controller.close();
    await super.dispose();
  }
}

PhotoPage _single(int version, String id) => page(version, id);
