import 'dart:async';
import 'dart:convert';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_repository_impl.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_read_budget.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_decode_budget.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';
import 'mb7_support.dart';

void main() {
  late FakeMultiBirdApi api;
  late MemoryMultiBirdCache cache;
  late MultiBirdRepositoryImpl repository;
  setUp(() {
    api = FakeMultiBirdApi()..readCapabilities = (() async => manyBirdCapabilities());
    cache = MemoryMultiBirdCache();
    repository = MultiBirdRepositoryImpl(api, cache, deviceId: () => 'test-box-a', isConnected: () => true, readBudget: const MultiBirdReadBudget(snapshotEntries: 2, summaryEntries: 3, cacheEntries: 3, cacheBytes: 200000));
  });
  tearDown(() => repository.dispose());
  for (final count in [1, 4, 20, 256]) {
    test('$count negotiated targets parse without N1 expansion into multiple reads', () async {
      api.readSnapshot = (file) async => manyBirds(count, file: file);
      final result = await repository.read('test-project', 'test-file');
      expect(result.snapshot!.subjects, hasLength(count));
      expect(api.snapshotCalls, 1);
      expect(result.snapshot!.candidateCount, count);
    });
  }
  test('distinct N1 requests respect the shared read concurrency budget', () async {
    final calls = <String, Completer<MultiBirdSnapshot>>{};
    api.readSnapshot = (file) => (calls[file] = Completer<MultiBirdSnapshot>()).future;
    final work = [for (var i = 0; i < 9; i++) repository.read('test-project', 'file-$i')];
    await pumpEventQueue();
    expect(calls, hasLength(4));
    expect(repository.readDiagnostics['queued'], 5);
    for (final e in calls.entries.toList()) {
      e.value.complete(manyBirds(4, file: e.key));
    }
    await pumpEventQueue();
    expect(calls, hasLength(8));
    for (final e in calls.entries.where((e) => !e.value.isCompleted).toList()) {
      e.value.complete(manyBirds(4, file: e.key));
    }
    await pumpEventQueue();
    calls.entries.where((e) => !e.value.isCompleted).forEach((e) => e.value.complete(manyBirds(4, file: e.key)));
    await Future.wait(work);
    expect(repository.readDiagnostics['peak'], 4);
    expect(repository.readDiagnostics['snapshots'], lessThanOrEqualTo(2));
  });
  test('session reset rejects queued reads before they reach HTTP', () async {
    final gates = <String, Completer<MultiBirdSnapshot>>{};
    api.readSnapshot = (file) => (gates[file] = Completer<MultiBirdSnapshot>()).future;
    final work = [for (var i = 0; i < 8; i++) repository.read('test-project', 'file-$i').then<Object>((v) => v, onError: (Object e) => e)];
    await pumpEventQueue();
    repository.resetForSessionChange();
    for (final e in gates.entries) {
      e.value.complete(manyBirds(4, file: e.key));
    }
    final results = await Future.wait(work);
    expect(results.every((v) => v is MultiBirdSessionChanged), true);
    expect(api.snapshotCalls, 4);
  });
  test('read cache eviction never touches pending journals or other App data', () async {
    cache.values['multibird:online-decision:v1:retain'] = {'draft': 'must survive'};
    cache.values['other-feature'] = {'retain': true};
    api.readSnapshot = (file) async => manyBirds(20, file: file);
    for (var i = 0; i < 12; i++) {
      await repository.read('test-project', 'file-$i');
    }
    await repository.trimReadCache();
    expect(cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix).length, lessThanOrEqualTo(3));
    expect(cache.values['multibird:online-decision:v1:retain'], {'draft': 'must survive'});
    expect(cache.values['other-feature'], {'retain': true});
    expect(repository.readDiagnostics['snapshots'], lessThanOrEqualTo(2));
  });
  test('encoded cache byte budget also applies to a single large snapshot', () async {
    await repository.dispose();
    repository = MultiBirdRepositoryImpl(api, cache, deviceId: () => 'test-box-a', isConnected: () => true, readBudget: const MultiBirdReadBudget(cacheBytes: 1000));
    api.readSnapshot = (file) async => manyBirds(256, file: file);
    expect((await repository.read('test-project', 'test-file')).snapshot!.subjects, hasLength(256));
    await repository.trimReadCache();
    final bytes = cache.keysWithPrefix(MultiBirdRepositoryImpl.cachePrefix).fold<int>(0, (n, k) => n + utf8.encode(jsonEncode(cache.values[k])).length);
    expect(bytes, lessThanOrEqualTo(1000));
  });
  test('project version fence survives snapshot and disk-cache eviction', () async {
    api.readSnapshot = (file) async => manyBirds(4, file: file, projectVersion: file == 'new' ? 40 : 30);
    await repository.read('test-project', 'new');
    cache.values.removeWhere((k, _) => k.startsWith(MultiBirdRepositoryImpl.cachePrefix));
    await expectLater(repository.read('test-project', 'old'), throwsA(isA<MultiBirdStaleSnapshot>()));
  });
  for (final source in [const Size(8000, 6000), const Size(100000, 1000), const Size(1000, 100000), const Size(640, 480)]) {
    test('decode budget bounds ${source.width}x${source.height} without upscaling', () {
      final size = multiBirdDecodeSize(source, 24000);
      expect(size.longestSide, lessThanOrEqualTo(2048));
      expect(size.width * size.height, lessThanOrEqualTo(4 * 1024 * 1024));
      expect(size.width, lessThanOrEqualTo(source.width));
      expect(size.height, lessThanOrEqualTo(source.height));
    });
  }
}
