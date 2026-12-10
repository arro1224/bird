import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'dart:async';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_repository_impl.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_summaries.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';
import 'mb6_support.dart';

void main() {
  late SummaryApi api;
  late MemoryMultiBirdCache cache;
  late MultiBirdRepositoryImpl repo;
  var device = 'test-box-a';
  var connected = true;
  var now = DateTime.utc(2026, 12, 10);
  setUp(() {
    api = SummaryApi();
    cache = MemoryMultiBirdCache();
    device = 'test-box-a';
    connected = true;
    now = DateTime.utc(2026, 12, 10);
    repo = MultiBirdRepositoryImpl(api, cache, deviceId: () => device, isConnected: () => connected, now: () => now);
  });
  tearDown(() => repo.dispose());
  Future<MultiBirdSummaryResult> read({int version = 30, Map<String, int> photos = const {'test-file': 12}}) => repo.summaries('test-project', expectedProjectVersion: version, photoVersions: photos);
  test('N3 validates and caches a page without creating a write journal or fetching N1', () async {
    expect((await read()).items['test-file']!.candidateCount, 4);
    expect(api.snapshotCalls, 0);
    expect(cache.values.keys.any((k) => k.startsWith(MultiBirdRepositoryImpl.decisionPrefix)), false);
    expect(cache.values.containsKey(MultiBirdRepositoryImpl.summaryCacheKey(device, 'test-project', 'test-file')), true);
  });
  test('identical concurrent queries share one HTTP call regardless of map ordering', () async {
    final done = Completer<MultiBirdSummaryPage>();
    api.query = (_, _, _) => done.future;
    final a = read(photos: {'a': 12, 'b': 12});
    final b = read(photos: {'b': 12, 'a': 12});
    await pumpEventQueue();
    expect(api.requests, hasLength(1));
    done.complete(summaryPageFor({'a': 12, 'b': 12}));
    expect((await a).items.keys.toSet(), {'a', 'b'});
    await b;
  });
  test('input photo map is captured before awaiting capability or invalidation', () async {
    final photos = {'test-file': 12};
    final future = read(photos: photos);
    photos.clear();
    expect((await future).items, hasLength(1));
  });
  for (final photos in <Map<String, int>>[
    {},
    {for (var i = 0; i < 61; i++) '$i': 12},
    {'file': -1},
    {'file': 9007199254740992},
    {' file': 12},
  ]) {
    test('invalid summary input ${photos.length}/${photos.keys.firstOrNull} is rejected before HTTP', () async {
      await expectLater(read(photos: photos), throwsArgumentError);
      expect(api.requests, isEmpty);
    });
  }
  test('independent summaries flag gates N3 even with snapshot capability', () async {
    final json = testCapabilities().toApiData();
    (json['multibird'] as Map)['summaries'] = false;
    api.readCapabilities = () async => MultiBirdCapabilities.fromApiData(json);
    expect(await repo.summarySupport(), false);
    expect((await read()).source, MultiBirdReadSource.unsupported);
    expect(api.requests, isEmpty);
  });
  for (final mutation in ['device', 'project', 'projectVersion', 'photoVersion', 'missing', 'extra', 'limit']) {
    test('N3 rejects $mutation before caching a summary', () async {
      api.query = (project, version, ids) async {
        return summaryPageFor(
          mutation == 'missing'
              ? {}
              : mutation == 'extra'
              ? {'test-file': 12, 'extra': 12}
              : {'test-file': mutation == 'photoVersion' ? 13 : 12},
          device: mutation == 'device' ? 'other-box' : device,
          project: mutation == 'project' ? 'other-project' : project,
          projectVersion: mutation == 'projectVersion' ? 31 : version,
        );
      };
      if (mutation == 'limit') {
        api.query = (_, _, _) async => MultiBirdSummaryPage.fromJson({
          'device_id': device,
          'project_id': 'test-project',
          'project_version': 30,
          'items': [summaryFor('test-file', 12, count: 99).toJson()],
        });
      }
      await expectLater(read(), throwsA(anyOf(isA<ProtocolCompatibilityException>(), isA<MultiBirdSummarySnapshotChanged>())));
      expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.projectCachePrefix(device, 'test-project')), isEmpty);
    });
  }
  test('409 requires a list refresh and cannot fall back to an old cached badge', () async {
    await read();
    api.query = (_, _, _) async => throw const ApiException(message: 'changed', statusCode: 409, code: 'PROJECT_SNAPSHOT_CHANGED', details: {'current_project_version': 31});
    await expectLater(read(), throwsA(isA<MultiBirdSummarySnapshotChanged>().having((e) => e.projectVersion, 'version floor', 31)));
  });
  for (final code in [401, 403, 404]) {
    test('N3 $code does not downgrade into unsupported, cache, or no bird', () async {
      await read();
      api.query = (_, _, _) async => throw ApiException(message: 'fixture', statusCode: code);
      await expectLater(read(), throwsA(isA<ApiException>()));
    });
  }
  test('transport failure can use only the exact cached project/photo versions', () async {
    await read();
    api.query = (_, _, _) async => throw const ApiException(message: 'offline', code: 'NETWORK_UNREACHABLE');
    expect((await read()).source, MultiBirdReadSource.cache);
    await expectLater(read(version: 31), throwsA(isA<ApiException>()));
    await expectLater(read(photos: {'test-file': 13}), throwsA(isA<ApiException>()));
  });
  test('offline cache is device, project, photo, version and age scoped', () async {
    await read();
    connected = false;
    expect((await read(photos: {'test-file': 12, 'uncached': 12})).items.keys, ['test-file']);
    expect((await read(version: 31)).items, isEmpty);
    device = 'other-box';
    expect((await read()).items, isEmpty);
    device = 'test-box-a';
    now = now.add(const Duration(days: 8));
    expect((await read()).source, MultiBirdReadSource.offlineUnavailable);
  });
  test('not_found returns no identity metadata and is not retained as a versioned cache row', () async {
    api.query = (_, _, _) async => MultiBirdSummaryPage.fromJson({
      'device_id': device,
      'project_id': 'test-project',
      'project_version': 30,
      'items': [(fixtureValue('summary_page_mixed')['data'] as Map)['items'][1]],
    });
    expect((await read(photos: {'missing-file': 12})).items['missing-file']!.candidateCount, isNull);
    connected = false;
    expect((await read(photos: {'missing-file': 12})).items, isEmpty);
  });
  for (final mutation in ['generation', 'ABA', 'address', 'reset', 'project']) {
    test('late N3 response after $mutation is discarded', () async {
      final done = Completer<MultiBirdSummaryPage>();
      api.query = (_, _, _) => done.future;
      final pending = read();
      await pumpEventQueue();
      switch (mutation) {
        case 'generation':
          api.generation++;
        case 'ABA':
          device = 'b';
          repo.resetForSessionChange();
          device = 'test-box-a';
          repo.resetForSessionChange();
        case 'address':
          api.address = Uri.parse('http://other.local');
        case 'reset':
          repo.resetForSessionChange();
        case 'project':
          await repo.invalidateProject(device, 'test-project', minimumProjectVersion: 31);
      }
      final expectation = expectLater(pending, throwsA(isA<MultiBirdSessionChanged>()));
      done.complete(summaryPageFor({'test-file': 12}));
      await expectation;
      expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.projectCachePrefix('test-box-a', 'test-project')), isEmpty);
    });
  }
  test('invalidation during a disk write removes the late cache record', () async {
    final entered = Completer<void>(), release = Completer<void>();
    cache.beforeWrite = (key, value) async {
      if (key.contains(':summary:')) {
        entered.complete();
        await release.future;
      }
    };
    final pending = read();
    await entered.future;
    final invalidation = repo.invalidateProject(device, 'test-project');
    final expectation = expectLater(pending, throwsA(isA<MultiBirdSessionChanged>()));
    release.complete();
    await expectation;
    await invalidation;
    expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.projectCachePrefix(device, 'test-project')), isEmpty);
  });
  test('cache storage failure keeps verified live data usable', () async {
    cache.failWrites = true;
    expect((await read()).source, MultiBirdReadSource.remote);
  });
  test('older project/photo data cannot overwrite a newer cached summary', () async {
    api.query = (_, version, _) async => summaryPageFor({'test-file': version == 31 ? 13 : 12}, projectVersion: version);
    await read(version: 31, photos: {'test-file': 13});
    await expectLater(read(), throwsA(isA<MultiBirdSummarySnapshotChanged>()));
  });
  test('a late older page for different files cannot bypass the project version floor', () async {
    final late = Completer<MultiBirdSummaryPage>();
    api.query = (_, version, files) async => version == 30 ? late.future : summaryPageFor({for (final id in files) id: 12}, projectVersion: version);
    final pending = read(photos: {'old-page': 12});
    await pumpEventQueue();
    await read(version: 31, photos: {'new-page': 12});
    final expectation = expectLater(pending, throwsA(isA<MultiBirdSummarySnapshotChanged>()));
    late.complete(summaryPageFor({'old-page': 12}));
    await expectation;
  });
  test('same-version content cannot change silently when disk writes fail', () async {
    cache.failWrites = true;
    await read();
    api.query = (_, version, _) async => MultiBirdSummaryPage.fromJson({
      'device_id': device,
      'project_id': 'test-project',
      'project_version': version,
      'items': [summaryFor('test-file', 12, count: 1).toJson()],
    });
    await expectLater(read(), throwsA(isA<ProtocolCompatibilityException>()));
  });
  for (final code in [408, 429, 503]) {
    test('expired online R0 with transient $code can still use verified summary cache', () async {
      await read();
      now = now.add(const Duration(seconds: 31));
      api.readCapabilities = () async => throw ApiException(message: 'fixture transient', statusCode: code);
      expect(await repo.summarySupport(), true);
      expect((await read()).source, MultiBirdReadSource.cache);
      expect(api.requests, hasLength(1));
    });
  }
  for (final code in [401, 403]) {
    test('R0 $code never falls back to a previously authorized summary capability', () async {
      await read();
      now = now.add(const Duration(seconds: 31));
      api.readCapabilities = () async => throw ApiException(message: 'fixture auth', statusCode: code);
      await expectLater(repo.summarySupport(), throwsA(isA<ApiException>()));
      await expectLater(read(), throwsA(isA<ApiException>()));
    });
  }
}
