import 'dart:async';

import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/scene_models.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/network/connectivity_monitor.dart';
import 'package:aves/bird_companion/core/storage/local_cache.dart';
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';
import 'package:aves/bird_companion/features/gallery/data/photo_api.dart';
import 'package:aves/bird_companion/features/gallery/data/photo_repository_impl.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final species in [false, true]) {
    for (final failed in [false, true]) {
      for (final roundTrip in [false, true]) {
        test('${species ? '鸟种' : '场景'}请求${failed ? '失败' : '成功'}后拒绝${roundTrip ? '已更换的会话' : '其他盒子'}的数据', () async {
          final api = _Api();
          final cache = _Cache();
          final pending = PendingOperationStore.memory();
          addTearDown(pending.dispose);
          var namespace = 'box-a';
          final repository = PhotoRepositoryImpl(api, ConnectivityMonitor(), pending, cache, () => namespace, () => namespace);
          if (failed) cache.values[species ? 'album:species:box-a:egret' : 'album:scenes:box-a:project'] = {'items': []};
          final Future<Object> read = species ? repository.searchSpecies('egret') : repository.scenes('project');
          final expectation = expectLater(read, throwsA(isA<PhotoQueryCancelled>()));
          if (roundTrip) {
            api.generation += 2;
          } else {
            namespace = 'box-b';
          }
          if (failed) {
            (species ? api.species : api.scenesResponse).completeError(const ApiException(message: 'offline'));
          } else if (species) {
            api.species.complete([]);
          } else {
            api.scenesResponse.complete([]);
          }
          await expectation;
          if (!failed) expect(cache.values, isEmpty);
        });
      }
    }
  }
}

class _Api implements PhotoApi {
  int generation = 0;
  final species = Completer<List<SpeciesCandidate>>();
  final scenesResponse = Completer<List<SceneSummary>>();
  @override
  int get sessionGeneration => generation;
  @override
  Future<List<SpeciesCandidate>> searchSpecies(String query) => species.future;
  @override
  Future<List<SceneSummary>> scenes(String batchId) => scenesResponse.future;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Cache implements LocalCache {
  final values = <String, Object?>{};
  @override
  T? read<T>(String key) => values[key] as T?;
  @override
  Future<void> write(String key, Object? value) async => values[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
