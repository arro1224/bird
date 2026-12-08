import 'dart:async';

import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/domain/review_save_receipt.dart';
import 'package:aves/bird_companion/features/review/presentation/comparison_review_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('只有照片摘要时保留版本和已有人工字段', () async {
    final repository = _VersionedRepository();
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);
    await cubit.load(['left', 'right']);
    await cubit.mark('left', KeepState.keep);
    expect(repository.saved.single.version, 7);
    expect(repository.saved.single.userSpeciesId, 'egret');
    expect(repository.saved.single.userSpecies, '白鹭');
    expect(repository.saved.single.userTags, ['湿地']);
  });

  test('连续修改使用上一次保存返回的权威版本', () async {
    final repository = _VersionedRepository();
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);
    await cubit.load(['left', 'right']);
    await cubit.mark('left', KeepState.keep);
    await cubit.mark('left', KeepState.discard);
    expect(repository.saved.map((decision) => decision.version), [7, 8]);
    expect(cubit.state.items.first.photo.summary.version, 9);
    expect(cubit.state.items.first.decision?.version, 9);
  });

  test('保留全部时冲突不抹掉另一张成功保存的结果', () async {
    final repository = _VersionedRepository()..conflictId = 'right';
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);
    await cubit.load(['left', 'right']);
    await cubit.keepBoth();
    expect(_states(cubit), [KeepState.keep, KeepState.pending]);
    expect(cubit.state.messageIsError, isTrue);
  });

  test('取消旧精选失败时不能继续设置另一张精选', () async {
    final repository = _VersionedRepository()
      ..featuredId = 'left'
      ..conflictId = 'left';
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);
    await cubit.load(['left', 'right']);
    await cubit.mark('right', KeepState.featured);
    expect(repository.saved.map((decision) => decision.fileId), ['left']);
    expect(_states(cubit), [KeepState.featured, KeepState.pending]);
  });

  test('保存部分失败仍展示已成功的照片', () async {
    final repository = _VersionedRepository()..failureId = 'right';
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);
    await cubit.load(['left', 'right']);
    await cubit.keepBoth();
    expect(_states(cubit), [KeepState.keep, KeepState.pending]);
    expect(cubit.state.error, isA<StateError>());
    expect(cubit.state.saving, isFalse);
  });

  test('离开对比页面后保存响应不会抛出异常', () async {
    final repository = _VersionedRepository()..saveGate = Completer<void>();
    final cubit = ComparisonReviewCubit(repository);
    await cubit.load(['left', 'right']);
    final saving = cubit.keepBoth();
    await cubit.close();
    repository.saveGate!.complete();
    await expectLater(saving, completes);
  });

  test('重复调整单张状态不会改写另一张照片', () async {
    final repository = _ComparisonRepository({
      'left': _detail('left'),
      'right': _detail('right'),
    });
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);

    await cubit.load(const ['left', 'right']);
    await cubit.mark('left', KeepState.keep);
    expect(_states(cubit), [KeepState.keep, KeepState.pending]);

    await cubit.mark('left', KeepState.discard);
    expect(_states(cubit), [KeepState.discard, KeepState.pending]);

    await cubit.mark('right', KeepState.keep);
    expect(_states(cubit), [KeepState.discard, KeepState.keep]);
    expect(cubit.state.message, '照片状态已更新');
    expect(cubit.state.messageIsError, isFalse);
  });

  test('将保留照片设为精选后仍只有该照片处于保留状态', () async {
    final repository = _ComparisonRepository({
      'left': _detail('left'),
      'right': _detail('right'),
    });
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);

    await cubit.load(const ['left', 'right']);
    await cubit.mark('right', KeepState.keep);
    await cubit.mark('right', KeepState.featured);

    expect(_states(cubit), [KeepState.pending, KeepState.featured]);
    expect(_states(cubit).where((state) => state.isRetained), hasLength(1));
  });

  test('可以同时保留两张照片', () async {
    final repository = _ComparisonRepository({
      'left': _detail('left'),
      'right': _detail('right'),
    });
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);

    await cubit.load(const ['left', 'right']);
    await cubit.keepBoth();

    expect(_states(cubit), [KeepState.keep, KeepState.keep]);
    expect(cubit.state.message, '已保留两张照片');
  });

  test('保留两张时不会取消已有的精选状态', () async {
    final repository = _ComparisonRepository({
      'left': _detail('left'),
      'right': _detail('right'),
    });
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);

    await cubit.load(const ['left', 'right']);
    await cubit.mark('left', KeepState.featured);
    await cubit.keepBoth();

    expect(_states(cubit), [KeepState.featured, KeepState.keep]);
  });

  test('保留两张后设置精选仍然保留两张', () async {
    final repository = _ComparisonRepository({
      'left': _detail('left'),
      'right': _detail('right'),
    });
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);

    await cubit.load(const ['left', 'right']);
    await cubit.keepBoth();
    await cubit.mark('left', KeepState.featured);

    expect(_states(cubit), [KeepState.featured, KeepState.keep]);
    expect(_states(cubit).where((state) => state.isRetained), hasLength(2));
  });

  test('保留两张时切换精选不会产生两张精选照片', () async {
    final repository = _ComparisonRepository({
      'left': _detail('left'),
      'right': _detail('right'),
    });
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);

    await cubit.load(const ['left', 'right']);
    await cubit.keepBoth();
    await cubit.mark('left', KeepState.featured);
    await cubit.mark('right', KeepState.featured);

    expect(_states(cubit), [KeepState.keep, KeepState.featured]);
    expect(_states(cubit).where((state) => state.isRetained), hasLength(2));
  });

  test('comparison limits a larger candidate list to the top two photos', () async {
    final repository = _ComparisonRepository({
      'first': _detail('first'),
      'second': _detail('second'),
      'third': _detail('third'),
      'fourth': _detail('fourth'),
    });
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);

    await cubit.load(const ['first', 'second', 'third', 'fourth']);

    expect(
      cubit.state.items.map((item) => item.photo.summary.id),
      ['first', 'second'],
    );

    await cubit.keepAll();

    expect(
      _states(cubit),
      [KeepState.keep, KeepState.keep],
    );
    expect(cubit.state.message, '已保留全部对比照片');
  });

  test('keeping one comparison photo only affects the two loaded candidates', () async {
    final repository = _ComparisonRepository({
      'first': _detail('first'),
      'second': _detail('second'),
      'third': _detail('third'),
    });
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);

    await cubit.load(const ['first', 'second', 'third']);
    await cubit.mark('second', KeepState.keep);

    expect(
      _states(cubit),
      [KeepState.pending, KeepState.keep],
    );
  });

  test('version conflict keeps the current comparison and emits a Chinese error message', () async {
    final repository = _ComparisonRepository(
      {
        'left': _detail('left'),
        'right': _detail('right'),
      },
      saveResult: const ReviewSaveResult(
        conflict: true,
        message: 'The photo decision changed on the box. Reload before saving.',
      ),
    );
    final cubit = ComparisonReviewCubit(repository);
    addTearDown(cubit.close);

    await cubit.load(const ['left', 'right']);
    await cubit.mark('left', KeepState.keep);

    expect(_states(cubit), [KeepState.pending, KeepState.pending]);
    expect(cubit.state.message, '照片状态已在盒子端更新，请重新加载后再试。');
    expect(cubit.state.messageIsError, isTrue);
  });
}

List<KeepState> _states(ComparisonReviewCubit cubit) => cubit.state.items
    .map(
      (item) => item.decision?.keepState ?? KeepStateWireValue.fromWire(item.photo.summary.keepState),
    )
    .toList();

ReviewDetail _detail(String id) => ReviewDetail(
  photo: PhotoDetail(
    summary: PhotoSummary(
      id: id,
      filename: '$id.jpg',
      format: 'JPEG',
      preview: const PreviewRef(),
      analysisState: AnalysisState.completed,
      keepState: 'pending',
    ),
  ),
);

class _ComparisonRepository implements ReviewRepository {
  _ComparisonRepository(this.details, {this.saveResult = const ReviewSaveResult()});

  final Map<String, ReviewDetail> details;
  final ReviewSaveResult saveResult;

  @override
  Future<ReviewDetail> detail(String fileId) async => details[fileId]!;

  @override
  Future<List<BirdGroup>> groups(String batchId, {String? sceneId}) async => const [];

  @override
  Future<ReviewSaveResult> save(
    UserDecision value, {
    String? projectId,
  }) async => saveResult;
}

class _VersionedRepository implements ReviewRepository, AuthoritativeReviewWriter {
  final saved = <UserDecision>[];
  String? conflictId;
  String? failureId;
  String? featuredId;
  Completer<void>? saveGate;

  @override
  Future<ReviewDetail> detail(String fileId) async => ReviewDetail(
    photo: PhotoDetail(
      summary: PhotoSummary.fromJson({
        ..._detail(fileId).photo.summary.toJson(),
        'version': 7,
        'keep_state': fileId == featuredId ? 'featured' : 'pending',
        'user_species_id': 'egret',
        'user_species': '白鹭',
        'user_tags': const ['湿地'],
      }),
    ),
  );

  @override
  Future<List<BirdGroup>> groups(String batchId, {String? sceneId}) async => [];

  @override
  Future<ReviewSaveResult> save(UserDecision value, {String? projectId}) async => (await saveAuthoritative(value, projectId: projectId)).result;

  @override
  Future<ReviewSaveReceipt> saveAuthoritative(UserDecision value, {String? projectId}) async {
    saved.add(value);
    await saveGate?.future;
    if (value.fileId == failureId) throw StateError('save failed');
    if (value.fileId == conflictId) return const ReviewSaveReceipt(result: ReviewSaveResult(conflict: true));
    final decision = UserDecision.fromJson({...value.toJson(), 'version': (value.version ?? 0) + 1});
    return ReviewSaveReceipt(
      authoritativeDecision: decision,
      authoritativePhoto: PhotoSummary.fromJson({..._detail(value.fileId).photo.summary.toJson(), ...decision.toJson()}),
    );
  }
}
