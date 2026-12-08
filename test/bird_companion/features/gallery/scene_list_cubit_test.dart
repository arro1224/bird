import 'dart:async';

import 'package:aves/bird_companion/core/models/scene_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/presentation/scene_list_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final fail in [false, true]) {
    test('页面关闭后场景请求${fail ? '失败' : '成功'}不会继续发出状态', () async {
      final response = Completer<List<SceneSummary>>();
      final repository = _Repository(() => response.future);
      final cubit = SceneListCubit(repository, 'project');
      final loading = cubit.load();
      await cubit.close();
      if (fail) {
        response.completeError(StateError('network failed'));
      } else {
        response.complete(const []);
      }
      await expectLater(loading, completes);
    });
  }

  test('旧场景请求的失败不能覆盖最新请求的成功', () async {
    final first = Completer<List<SceneSummary>>();
    var calls = 0;
    final cubit = SceneListCubit(_Repository(() => ++calls == 1 ? first.future : Future.value(const [])), 'project');
    addTearDown(cubit.close);
    final oldLoad = cubit.load();
    await cubit.load();
    first.completeError(StateError('old failure'));
    await oldLoad;
    expect(cubit.state.error, isNull);
    expect(cubit.state.loading, isFalse);
  });
}

class _Repository implements PhotoRepository {
  _Repository(this.read);
  final Future<List<SceneSummary>> Function() read;

  @override
  Future<List<SceneSummary>> scenes(String batchId) => read();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
