import 'dart:async';

import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/presentation/group_review_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('首选保留只更新成功项，冲突项保持原样', () async {
    final repository = _Repository()..conflicts.add('second');
    final cubit = GroupReviewCubit(repository);
    addTearDown(cubit.close);
    await cubit.load('project');
    await cubit.keepTopRecommendations();
    expect(_states(cubit), ['keep', 'pending']);
    expect(cubit.state.message, contains('冲突'));
  });

  test('首选保留部分失败仍保留已成功项', () async {
    final repository = _Repository()..failures.add('second');
    final cubit = GroupReviewCubit(repository);
    addTearDown(cubit.close);
    await cubit.load('project');
    await cubit.keepTopRecommendations();
    expect(_states(cubit), ['keep', 'pending']);
    expect(cubit.state.message, contains('1/2'));
    expect(cubit.state.actingGroupId, isNull);
  });

  for (final action in ['group', 'file', 'top']) {
    test('$action 改变保留状态时保留评分、鸟种和标签', () async {
      final repository = _Repository();
      final cubit = GroupReviewCubit(repository);
      addTearDown(cubit.close);
      await cubit.load('project');
      final group = cubit.state.groups.first;
      switch (action) {
        case 'group':
          await cubit.markGroup(group, KeepState.keep);
        case 'file':
          await cubit.markFile(group, 'first', KeepState.keep);
        case 'top':
          await cubit.keepTopRecommendations();
      }
      final saved = repository.saved.first;
      expect(saved.userScore, 4.5);
      expect(saved.userSpeciesId, 'egret');
      expect(saved.userSpecies, '白鹭');
      expect(saved.userTags, ['湿地']);
      expect(saved.version, 7);
    });
  }

  test('切换分组范围时较早响应不能覆盖新范围', () async {
    final repository = _Repository();
    final oldResponse = Completer<List<BirdGroup>>();
    repository.readGroups = (_, scene) => scene == 'old' ? oldResponse.future : Future.value([_group('new')]);
    final cubit = GroupReviewCubit(repository);
    addTearDown(cubit.close);
    final oldLoad = cubit.load('project', sceneId: 'old');
    await cubit.load('project', sceneId: 'new');
    oldResponse.complete([_group('old')]);
    await oldLoad;
    expect(cubit.state.groups.single.id, 'new');
  });

  test('离开分组页面后返回的请求不会抛出异常', () async {
    final repository = _Repository();
    final response = Completer<List<BirdGroup>>();
    repository.readGroups = (_, _) => response.future;
    final cubit = GroupReviewCubit(repository);
    final loading = cubit.load('project');
    await cubit.close();
    response.complete([_group('first')]);
    await expectLater(loading, completes);
  });
}

List<String?> _states(GroupReviewCubit cubit) => cubit.state.groups.map((group) => group.members.single.keepState).toList();

BirdGroup _group(String id) => BirdGroup(id: id, type: 'burst', representativeFileId: id, memberFileIds: [id], members: [_photo(id)]);

PhotoSummary _photo(String id) => PhotoSummary(id: id, filename: '$id.jpg', format: 'JPEG', preview: const PreviewRef(), analysisState: AnalysisState.completed, keepState: 'pending', version: 7);

class _Repository implements ReviewRepository {
  final conflicts = <String>{};
  final failures = <String>{};
  final saved = <UserDecision>[];
  Future<List<BirdGroup>> Function(String, String?)? readGroups;

  @override
  Future<List<BirdGroup>> groups(String batchId, {String? sceneId}) => readGroups?.call(batchId, sceneId) ?? Future.value([_group('first'), _group('second')]);

  @override
  Future<ReviewDetail> detail(String fileId) async => ReviewDetail(
    photo: PhotoDetail(summary: _photo(fileId)),
    decision: UserDecision(fileId: fileId, keepState: KeepState.pending, version: 7, userScore: 4.5, userSpeciesId: 'egret', userSpecies: '白鹭', userTags: const ['湿地']),
  );

  @override
  Future<ReviewSaveResult> save(UserDecision value, {String? projectId}) async {
    saved.add(value);
    if (failures.contains(value.fileId)) throw StateError('save failed');
    return ReviewSaveResult(conflict: conflicts.contains(value.fileId));
  }
}
