import 'dart:async';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_repository_impl.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  // MB5 persists device capability metadata separately. These assertions still
  // prohibit caching any unauthorized, invalid or superseded photo snapshot.
  late FakeMultiBirdApi api;
  late MemoryMultiBirdCache cache;
  late MultiBirdRepositoryImpl repository;
  late String? device;
  late bool online;
  late DateTime now;
  late StreamController<AppDataChange> events;
  const project = 'test-project', file = 'test-file';
  String key() => MultiBirdRepositoryImpl.snapshotCacheKey('test-box-a', project, file);
  Future<MultiBirdReadResult> read({bool force = false, int? version}) => repository.read(project, file, forceRefresh: force, expectedPhotoVersion: version);

  setUp(() {
    api = FakeMultiBirdApi();
    cache = MemoryMultiBirdCache();
    device = 'test-box-a';
    online = true;
    now = DateTime.utc(2026, 12, 9, 12);
    events = StreamController<AppDataChange>.broadcast(sync: true);
    repository = MultiBirdRepositoryImpl(api, cache, deviceId: () => device, isConnected: () => online, now: () => now, changes: events.stream);
  });
  tearDown(() async {
    await repository.dispose();
    await events.close();
  });

  test('R0 gates N1 and a completed zero snapshot is a real remote empty result', () async {
    api.readSnapshot = (_) async => testSnapshot(count: 0);
    final result = await read(version: 12);
    expect(result.source, MultiBirdReadSource.remote);
    expect(result.isConfirmedNoBird, isTrue);
    expect(result.cachePersisted, isTrue);
    expect(api.capabilityCalls, 1);
    expect(api.snapshotCalls, 1);
    await read();
    expect(api.capabilityCalls, 1);
    expect(api.snapshotCalls, 2);
  });

  test('unsupported boxes make no N1 request and do not pretend no-bird', () async {
    api.readCapabilities = () async => const MultiBirdCapabilities.unsupported(MultiBirdUnsupportedReason.absent);
    final result = await read();
    expect(result.source, MultiBirdReadSource.unsupported);
    expect(result.snapshot, isNull);
    expect(result.isConfirmedNoBird, isFalse);
    expect(api.snapshotCalls, 0);
    expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix), isEmpty);
  });

  test('force refresh and capability expiry discover an upgraded box', () async {
    api.readCapabilities = () async => const MultiBirdCapabilities.unsupported(MultiBirdUnsupportedReason.absent);
    await read();
    api.readCapabilities = () async => testCapabilities();
    expect((await read()).source, MultiBirdReadSource.unsupported);
    now = now.add(const Duration(seconds: 31));
    expect((await read()).source, MultiBirdReadSource.remote);
    await read(force: true);
    expect(api.capabilityCalls, 3);
  });

  test('offline data is explicitly stale, even when the old result had zero birds', () async {
    api.readSnapshot = (_) async => testSnapshot(count: 0);
    await read();
    online = false;
    final result = await read(version: 12);
    expect(result.source, MultiBirdReadSource.cache);
    expect(result.isStale, isTrue);
    expect(result.snapshot!.isNoBird, isTrue);
    expect(result.isConfirmedNoBird, isFalse);
    expect(api.snapshotCalls, 1);
  });

  test('offline missing, expired, wrong-version and corrupt data are not empty detections', () async {
    online = false;
    expect((await read()).source, MultiBirdReadSource.offlineUnavailable);
    online = true;
    await read();
    online = false;
    expect((await read(version: 99)).source, MultiBirdReadSource.offlineUnavailable);
    now = now.add(const Duration(days: 8));
    expect((await read()).source, MultiBirdReadSource.offlineUnavailable);
    cache.values[key()] = {'cache_version': 1, 'snapshot': 'broken'};
    expect((await read()).source, MultiBirdReadSource.offlineUnavailable);
  });

  for (final status in [401, 403, 404, 409, 422]) {
    test('HTTP $status cannot be hidden by an old cache', () async {
      await read();
      api.readSnapshot = (_) async => throw ApiException(message: 'fixture error', statusCode: status);
      await expectLater(read(), throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', status)));
    });
  }
  for (final status in [null, 503, 429]) {
    test('temporary failure $status may use a labelled cache and preserve the error', () async {
      await read();
      api.readSnapshot = (_) async => throw ApiException(message: 'fixture unavailable', statusCode: status, code: status == null ? 'NETWORK_UNREACHABLE' : 'DEVICE_BUSY');
      final result = await read();
      expect(result.source, MultiBirdReadSource.cache);
      expect(result.refreshError, isNotNull);
      expect(result.isConfirmedNoBird, isFalse);
    });
  }

  test('malformed data cannot fall back to an old valid response', () async {
    await read();
    api.readSnapshot = (_) async => throw const ProtocolCompatibilityException('snapshot', 'bad data');
    await expectLater(read(), throwsA(isA<ProtocolCompatibilityException>()));
  });

  for (final field in ['device_id', 'project_id', 'file_id']) {
    test('wrong $field is rejected and never cached', () async {
      final json = fixtureValue('snapshot_four_targets')..[field] = 'other';
      api.readSnapshot = (_) async => MultiBirdSnapshot.fromJson(json);
      await expectLater(read(), throwsA(isA<ProtocolCompatibilityException>()));
      expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix), isEmpty);
    });
  }

  test('snapshot policy and advertised target limit must match R0', () async {
    final data = Map<String, dynamic>.from(fixtureValue('capabilities_supported')['data'] as Map);
    (data['multibird'] as Map)['maximum_subjects_per_photo'] = 3;
    api.readCapabilities = () async => MultiBirdCapabilities.fromApiData(data);
    await expectLater(read(), throwsA(isA<ProtocolCompatibilityException>()));
    (data['multibird'] as Map)['maximum_subjects_per_photo'] = 16;
    (data['multibird'] as Map)['classification_policy_version'] = 'new-policy';
    await expectLater(read(force: true), throwsA(isA<ProtocolCompatibilityException>()));
    expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix), isEmpty);
  });

  test('a photo version mismatch asks the caller to reload rather than mix two versions', () async {
    await expectLater(read(version: 13), throwsA(isA<MultiBirdPhotoVersionChanged>()));
    expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix), isEmpty);
  });

  for (final fail in [false, true]) {
    for (final aba in [false, true]) {
      test('late ${fail ? 'failure' : 'success'} after ${aba ? 'A-B-A session' : 'device switch'} is discarded', () async {
        final response = Completer<MultiBirdSnapshot>();
        final requested = Completer<void>();
        api.readSnapshot = (_) {
          requested.complete();
          return response.future;
        };
        final operation = read();
        final expectation = expectLater(operation, throwsA(isA<MultiBirdSessionChanged>()));
        await requested.future;
        if (aba) {
          api.generation += 2;
        } else {
          device = 'test-box-b';
        }
        if (fail) {
          response.completeError(const ApiException(message: 'fixture network failure', code: 'NETWORK_UNREACHABLE'));
        } else {
          response.complete(testSnapshot());
        }
        await expectation;
        expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix), isEmpty);
      });
    }
  }

  test('same-session project invalidation discards an already running response', () async {
    final response = Completer<MultiBirdSnapshot>(), requested = Completer<void>();
    api.readSnapshot = (_) {
      requested.complete();
      return response.future;
    };
    final expectation = expectLater(read(), throwsA(isA<MultiBirdSessionChanged>()));
    await requested.future;
    await repository.invalidateProject('test-box-a', project);
    response.complete(testSnapshot());
    await expectation;
    expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix), isEmpty);
  });

  test('two subscribers share R0/N1 without changing the snapshot identity', () async {
    final response = Completer<MultiBirdSnapshot>(), requested = Completer<void>();
    api.readSnapshot = (_) {
      if (!requested.isCompleted) requested.complete();
      return response.future;
    };
    final one = read(), two = read();
    await requested.future;
    response.complete(testSnapshot());
    final results = await Future.wait([one, two]);
    expect(api.capabilityCalls, 1);
    expect(api.snapshotCalls, 1);
    expect(results.first.snapshot!.revision, results.last.snapshot!.revision);
  });

  test('out-of-order reads cannot overwrite a newer persisted snapshot', () async {
    final old = Completer<MultiBirdSnapshot>(), newer = Completer<MultiBirdSnapshot>();
    final first = Completer<void>(), second = Completer<void>();
    api.readSnapshot = (_) {
      if (!first.isCompleted) {
        first.complete();
        return old.future;
      }
      second.complete();
      return newer.future;
    };
    final earlier = read();
    final expectation = expectLater(earlier, throwsA(isA<MultiBirdStaleSnapshot>()));
    await first.future;
    final later = read(force: true);
    await second.future;
    newer.complete(testSnapshot(photoVersion: 14, snapshotVersion: 3, projectVersion: 32));
    await later;
    old.complete(testSnapshot());
    await expectation;
    online = false;
    expect((await read()).snapshot!.photoVersion, 14);
  });

  test('same version with changed AI is not accepted as a newer result', () async {
    await read();
    final json = fixtureValue('snapshot_four_targets');
    ((json['subjects'] as List).first['classification']['species_topn'] as List).first['confidence'] = .99;
    api.readSnapshot = (_) async => MultiBirdSnapshot.fromJson(json);
    await expectLater(read(), throwsA(isA<ProtocolCompatibilityException>()));
  });

  test('a new recognition revision can reset snapshot version only after photo version advances', () async {
    api.readSnapshot = (_) async => testSnapshot(photoVersion: 14, snapshotVersion: 5, projectVersion: 32);
    await read();
    api.readSnapshot = (_) async => testSnapshot(photoVersion: 15, snapshotVersion: 1, projectVersion: 33, revision: 'fixture-new-revision');
    expect((await read()).snapshot!.revision, 'fixture-new-revision');
  });

  test('a changed session during a blocked cache write removes only its stale write', () async {
    final started = Completer<void>(), release = Completer<void>();
    cache.beforeWrite = (_, _) {
      started.complete();
      return release.future;
    };
    final expectation = expectLater(read(), throwsA(isA<MultiBirdSessionChanged>()));
    await started.future;
    api.generation += 2;
    release.complete();
    await expectation;
    expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix), isEmpty);
  });

  test('cache failure does not turn a valid remote read into a fabricated offline result', () async {
    cache.failWrites = true;
    final result = await read();
    expect(result.source, MultiBirdReadSource.remote);
    expect(result.cachePersisted, isFalse);
    expect(result.snapshot!.subjects, hasLength(4));
  });

  test('typed project events invalidate cache and reject server snapshots older than the event', () async {
    await read();
    events.add(const ProjectFilesChanged(deviceId: 'test-box-a', projectId: project, version: 31));
    await expectLater(read(), throwsA(isA<MultiBirdStaleSnapshot>()));
    api.readSnapshot = (_) async => testSnapshot(projectVersion: 31);
    expect((await read()).source, MultiBirdReadSource.remote);
  });

  test('a different project event does not erase this photo cache', () async {
    await read();
    events.add(const RecognitionFactsChanged(deviceId: 'test-box-a', projectId: 'another-project', fileIds: {}));
    online = false;
    expect((await read()).source, MultiBirdReadSource.cache);
  });

  test('disposal cancels a late response before it can reach storage', () async {
    final response = Completer<MultiBirdSnapshot>(), requested = Completer<void>();
    api.readSnapshot = (_) {
      requested.complete();
      return response.future;
    };
    final expectation = expectLater(read(), throwsA(isA<MultiBirdSessionChanged>()));
    await requested.future;
    await repository.dispose();
    response.complete(testSnapshot());
    await expectation;
    expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix), isEmpty);
  });

  test('IDs that contain separators cannot collide in persistent cache keys', () {
    expect(MultiBirdRepositoryImpl.snapshotCacheKey('a:b', 'c', 'd'), isNot(MultiBirdRepositoryImpl.snapshotCacheKey('a', 'b:c', 'd')));
    expect(MultiBirdRepositoryImpl.snapshotCacheKey('a', 'b', 'c:d'), isNot(MultiBirdRepositoryImpl.snapshotCacheKey('a', 'b:c', 'd')));
  });

  for (final failed in [false, true]) {
    test('late capability ${failed ? 'failure' : 'success'} cannot enable N1 in another session', () async {
      final started = Completer<void>(), response = Completer<MultiBirdCapabilities>();
      api.readCapabilities = () {
        started.complete();
        return response.future;
      };
      final expectation = expectLater(read(), throwsA(isA<MultiBirdSessionChanged>()));
      await started.future;
      api.generation += 2;
      if (failed) {
        response.completeError(const ApiException(message: 'fixture timeout', code: 'NETWORK_UNREACHABLE'));
      } else {
        response.complete(testCapabilities());
      }
      await expectation;
      expect(api.snapshotCalls, 0);
    });
  }

  test('cached snapshots survive repository recreation as labelled offline data', () async {
    await read();
    await repository.dispose();
    online = false;
    repository = MultiBirdRepositoryImpl(api, cache, deviceId: () => device, isConnected: () => online, now: () => now);
    expect((await read()).source, MultiBirdReadSource.cache);
    await repository.invalidateProject('test-box-a', project);
    expect((await read()).source, MultiBirdReadSource.offlineUnavailable);
  });

  test('unpaired state does not expose another box cache', () async {
    await read();
    device = null;
    await expectLater(read(), throwsA(isA<MultiBirdSessionUnavailable>()));
  });
}
