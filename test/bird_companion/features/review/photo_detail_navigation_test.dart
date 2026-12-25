import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/domain/review_save_receipt.dart';
import 'package:aves/bird_companion/features/review/domain/review_undo_entry.dart';
import 'package:aves/bird_companion/features/review/presentation/photo_detail_page.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/subject_overlay_view.dart';
import 'package:aves/bird_companion/features/settings/data/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('照片固定，原位展开指标展示清晰度并隐藏来源未确认的旧总分', (tester) async {
    final repository = _ReviewRepository()
      ..clarity = ClarityState.blurred
      ..rating = const RatingResult(totalScore: 2.68);
    await tester.pumpWidget(_app(repository, const PhotoDetailPage(fileId: 'p1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('画面略虚'), findsOneWidget);
    expect(find.text('清晰度'), findsNothing);
    expect(find.text('综合评级'), findsNothing);
    final preview = tester.getRect(find.byType(SubjectOverlayView));
    await tester.scrollUntilVisible(find.text('详细指标'), 250);
    await tester.tap(find.text('详细指标'));
    await tester.pumpAndSettle();
    expect(find.text('整张照片'), findsOneWidget);
    expect(tester.getRect(find.byType(SubjectOverlayView)), preview);
    expect(Navigator.of(tester.element(find.text('详细指标'))).canPop(), isFalse);
    expect(tester.widget<Text>(find.byKey(const ValueKey('photo-detail-clarity'))).data, '模糊');
    expect(find.text('识别参考分'), findsNothing);
    expect(find.text('看这只'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('photo-enlarge')));
    await tester.pumpAndSettle();
    expect(find.text('查看大图'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('看这只'), findsNothing);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(SubjectOverlayView)), preview);
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.text('清晰度'), findsNothing);
  });
  testWidgets('真实详情页恢复 AI 鸟种入口限制重入并保留其他人工字段', (tester) async {
    final repository = _ManualSpeciesRepository();
    await tester.pumpWidget(_app(repository, const PhotoDetailPage(fileId: 'p1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('拍摄信息与标签'), 250);
    await tester.tap(find.text('拍摄信息与标签'));
    await tester.pumpAndSettle();
    final restore = find.byKey(const ValueKey('restore-ai-species'));
    await tester.ensureVisible(restore);
    await tester.pumpAndSettle();
    expect(restore.hitTestable(), findsOneWidget);
    await tester.tap(restore);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(repository.restoreCalls, 1);
    expect(repository.current.userSpecies, null);
    expect(repository.current.userTags, ['湿地']);
    expect(repository.current.userScore, 4);
    expect(repository.current.keepState, KeepState.keep);
    expect(find.byKey(const ValueKey('restore-ai-species')), findsNothing);
    expect(tester.takeException(), null);
  });
  testWidgets('详情只追加手输标签，取消不写入，撤销保留旧标签', (tester) async {
    final repository = _UndoReviewRepository()..userTags = ['湿地'];
    await tester.pumpWidget(_app(repository, const PhotoDetailPage(fileId: 'p1')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('拍摄信息与标签'), 250);
    await tester.tap(find.text('拍摄信息与标签'));
    await tester.pumpAndSettle();

    final action = find.widgetWithText(OutlinedButton, '添加或管理标签');
    final input = find.byType(TextField);
    final save = find.widgetWithText(FilledButton, '保存标签');
    await tester.scrollUntilVisible(action, 300);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('已有标签'), findsOneWidget);
    expect(find.widgetWithText(Chip, '湿地'), findsOneWidget);
    expect(find.widgetWithText(Chip, '系统湿地'), findsNothing);
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, isEmpty);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.enterText(input, '湿地， 湿地, ');
    await tester.pump();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(input, '不会保存');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(repository.savedDecisions, isEmpty);

    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, isEmpty);
    await tester.enterText(input, ' 水鸟，湿地, 水鸟， 晨拍 ');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.savedDecisions.single.userTags, ['湿地', '水鸟', '晨拍']);

    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Chip, '湿地'), findsOneWidget);
    expect(find.widgetWithText(Chip, '水鸟'), findsOneWidget);
    expect(find.widgetWithText(Chip, '晨拍'), findsOneWidget);
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤销本张最近修改'));
    await tester.pumpAndSettle();
    expect(find.textContaining('整张照片\n标签将恢复为湿地'), findsOneWidget);
    expect(repository.savedDecisions, hasLength(1));
    await tester.tap(find.text('撤销这项'));
    await tester.pumpAndSettle();
    expect(repository.savedDecisions, hasLength(2));
    expect(repository.savedDecisions.last.userTags, ['湿地']);
  });

  testWidgets('照片人工标签传入识别编辑页，清空后不回填系统标签', (tester) async {
    final repository = _ReviewRepository()..userTags = ['湿地', '水鸟'];
    await tester.pumpWidget(_app(repository, const PhotoDetailPage(fileId: 'p1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byIcon(Icons.edit_outlined));
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('review-v4b-open-full-editor')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, '水鸟'), findsOneWidget);
    expect(find.widgetWithText(InputChip, '湿地'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());

    repository.userTags = [];
    await tester.pumpWidget(_app(repository, const PhotoDetailPage(fileId: 'p1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('详细指标'), 250);
    await tester.pumpAndSettle();
    await tester.tap(find.text('详细指标'));
    await tester.pumpAndSettle();
    final editFromMetrics = find.byKey(const ValueKey('photo-metrics-edit'));
    await tester.ensureVisible(editFromMetrics);
    await tester.pumpAndSettle();
    await tester.tap(editFromMetrics);
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
  });

  testWidgets('详情箭头复用原地翻页逻辑并遵守首尾边界', (tester) async {
    final repository = _ReviewRepository();
    await tester.pumpWidget(
      _app(
        repository,
        const PhotoDetailPage(
          fileId: 'p1',
          displayIndex: 1,
          totalCount: 3,
          sequence: ['p1', 'p2', 'p3'],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.loadedIds, ['p1']);
    expect(find.byKey(const ValueKey('photo-previous-button')), findsNothing);
    expect(find.byKey(const ValueKey('photo-next-button')), findsOneWidget);

    await tester.ensureVisible(find.text('详细指标'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('详细指标'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('photo-metrics-conclusion')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('photo-next-button')));
    await tester.pumpAndSettle();
    expect(repository.loadedIds, ['p1', 'p2']);
    expect(find.byKey(const ValueKey('photo-metrics-conclusion')), findsNothing);
    expect(tester.widget<SingleChildScrollView>(find.byKey(const ValueKey('photo-detail-info-scroll'))).controller!.offset, 0);
    expect(find.text('第 2 / 3 张'), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-previous-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-next-button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('photo-next-button')));
    await tester.pumpAndSettle();
    expect(repository.loadedIds, ['p1', 'p2', 'p3']);
    expect(find.text('第 3 / 3 张'), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-previous-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-next-button')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('photo-previous-button')));
    await tester.pumpAndSettle();
    expect(repository.loadedIds, ['p1', 'p2', 'p3', 'p2']);
    expect(find.text('第 2 / 3 张'), findsOneWidget);
  });

  testWidgets('已加载末尾的下一张箭头调用现有分页加载器', (tester) async {
    final repository = _ReviewRepository();
    var loadMoreCount = 0;
    await tester.pumpWidget(
      _app(
        repository,
        PhotoDetailPage(
          fileId: 'p1',
          displayIndex: 1,
          totalCount: 2,
          sequence: const ['p1'],
          hasMoreSequence: true,
          loadMoreSequence: () async {
            loadMoreCount++;
            return const PhotoSequencePage(ids: ['p1', 'p2'], hasMore: false);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('photo-next-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('photo-next-button')));
    await tester.pumpAndSettle();

    expect(loadMoreCount, 1);
    expect(repository.loadedIds, ['p1', 'p2']);
    expect(find.text('第 2 / 2 张'), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-previous-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-next-button')), findsNothing);
  });

  testWidgets('右上角菜单保留翻页和修改记录入口', (tester) async {
    final repository = _ReviewRepository();
    await tester.pumpWidget(
      _app(
        repository,
        const PhotoDetailPage(
          fileId: 'p2',
          displayIndex: 2,
          totalCount: 3,
          sequence: ['p1', 'p2', 'p3'],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('photo-previous-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-next-button')), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();

    expect(find.text('上一张'), findsOneWidget);
    expect(find.text('下一张'), findsOneWidget);
    expect(find.text('本张修改记录'), findsOneWidget);

    await tester.tap(find.text('上一张'));
    await tester.pumpAndSettle();
    expect(repository.loadedIds.last, 'p1');
  });

  testWidgets('自动下一张设置继续复用详情翻页逻辑', (tester) async {
    final repository = _ReviewRepository();
    await tester.pumpWidget(
      _app(
        repository,
        const PhotoDetailPage(
          fileId: 'p1',
          displayIndex: 1,
          totalCount: 2,
          sequence: ['p1', 'p2'],
        ),
        autoAdvance: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('保留'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('保留'));
    await tester.pumpAndSettle();

    expect(repository.savedDecisions, hasLength(1));
    expect(repository.savedDecisions.single.fileId, 'p1');
    expect(repository.savedDecisions.single.keepState, KeepState.keep);
    expect(repository.loadedIds.last, 'p2');
    expect(find.byKey(const ValueKey('photo-previous-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-next-button')), findsNothing);
  });

  for (final enabled in [true, false]) {
    testWidgets('待定遵循自动翻页设置 $enabled，撤销入口在两秒后消失', (tester) async {
      final repository = _ReviewRepository();
      await tester.pumpWidget(_app(
        repository,
        const PhotoDetailPage(fileId: 'p1', sequence: ['p1', 'p2', 'p3']),
        autoAdvance: enabled,
      ));
      await tester.pumpAndSettle();
      final undo = find.byKey(const Key('photo-detail-quick-undo'));
      expect(undo, findsNothing);
      await tester.tap(find.byKey(const Key('photo-detail-action-pending')));
      await tester.pump();
      await tester.pump();
      expect(repository.savedDecisions.single.keepState, KeepState.pending);
      expect(repository.loadedIds.last, enabled ? 'p2' : 'p1');
      expect(find.text('整张标记，原片不变'), findsNothing);
      await tester.pump(const Duration(milliseconds: 1999));
      expect(undo, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(undo, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('连续挑片会从最后一次成功标记重新计时', (tester) async {
    final repository = _ReviewRepository();
    await tester.pumpWidget(_app(repository, const PhotoDetailPage(fileId: 'p1')));
    await tester.pumpAndSettle();
    final undo = find.byKey(const Key('photo-detail-quick-undo'));
    await tester.tap(find.byKey(const Key('photo-detail-action-keep')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('photo-detail-action-discard')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    expect(repository.savedDecisions, hasLength(2));
    expect(undo, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 800));
    expect(undo, findsNothing);
  });

  testWidgets('保存失败时自动下一张不能跳过当前照片', (tester) async {
    final repository = _ReviewRepository()..failSave = true;
    await tester.pumpWidget(
      _app(
        repository,
        const PhotoDetailPage(fileId: 'p1', sequence: ['p1', 'p2']),
        autoAdvance: true,
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('保留'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保留'));
    await tester.pumpAndSettle();
    expect(repository.loadedIds, everyElement('p1'));
    expect(find.text('保存失败，请稍后重试'), findsOneWidget);
    expect(find.text('整张照片 · 已选保留'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final width in const [360.0, 390.0, 426.0]) {
    for (final textScale in const [1.0, 1.3, 1.5]) {
      testWidgets('${width.toInt()}dp 与 ${textScale}x 字体下箭头保持边缘布局且不遮挡中央识别框', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repository = _ReviewRepository();
        await tester.pumpWidget(
          _app(
            repository,
            const PhotoDetailPage(
              fileId: 'p2',
              displayIndex: 2,
              totalCount: 3,
              sequence: ['p1', 'p2', 'p3'],
            ),
            textScale: textScale,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final preview = tester.getRect(find.byType(SubjectOverlayView));
        final previous = tester.getRect(find.byKey(const ValueKey('photo-previous-button')));
        final next = tester.getRect(find.byKey(const ValueKey('photo-next-button')));
        final subject = tester.getRect(find.byKey(const ValueKey('subject-box-0')));
        expect(previous.size, const Size(52, 52));
        expect(next.size, const Size(52, 52));
        expect(preview.contains(previous.center), isTrue);
        expect(preview.contains(next.center), isTrue);
        expect(previous.center.dx, lessThan(preview.left + 40));
        expect(next.center.dx, greaterThan(preview.right - 40));
        expect(previous.overlaps(subject), isFalse);
        expect(next.overlaps(subject), isFalse);
      });
    }
  }
}

Widget _app(
  _ReviewRepository repository,
  Widget home, {
  bool autoAdvance = false,
  double textScale = 1,
}) => BirdCompanionScope(
  dependencies: _TestDependencies(repository, autoAdvance: autoAdvance),
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: home,
  ),
);

class _TestDependencies implements BirdCompanionDependencies {
  _TestDependencies(this.reviewRepository, {required bool autoAdvance}) : settingsStore = _MemorySettingsStore(autoAdvance);

  @override
  final ReviewRepository reviewRepository;

  @override
  final SettingsStore settingsStore;

  @override
  final SessionRefreshCoordinator refreshCoordinator = SessionRefreshCoordinator();

  @override
  final AppDataChangeBus dataChangeBus = AppDataChangeBus();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemorySettingsStore implements SettingsStore {
  const _MemorySettingsStore(this.autoAdvance);

  final bool autoAdvance;

  @override
  BirdSettingsSnapshot read() => BirdSettingsSnapshot(autoAdvance: autoAdvance);

  @override
  Future<void> write(BirdSettingsSnapshot snapshot) async {}
}

class _ReviewRepository implements ReviewRepository {
  final List<String> loadedIds = [];
  final List<UserDecision> savedDecisions = [];
  List<String> userTags = [];
  ClarityState clarity = ClarityState.unknown;
  RatingResult? rating;
  bool failSave = false;

  @override
  Future<ReviewDetail> detail(String fileId) async {
    loadedIds.add(fileId);
    return ReviewDetail(
      photo: PhotoDetail(
        summary: PhotoSummary(
          id: fileId,
          filename: '$fileId.jpg',
          format: 'JPEG',
          preview: const PreviewRef(),
          analysisState: AnalysisState.completed,
          clarityState: clarity,
          rating: rating,
          userTags: userTags,
        ),
        tags: const [BirdTag(id: 'system-wetland', name: '系统湿地', source: 'system', editable: false)],
        subjects: const [
          SubjectBox(x: .35, y: .25, width: .30, height: .50),
        ],
      ),
    );
  }

  @override
  Future<List<BirdGroup>> groups(String batchId, {String? sceneId}) async => const [];

  @override
  Future<ReviewSaveResult> save(UserDecision value, {String? projectId}) async {
    if (failSave) throw StateError('fixture save failure');
    savedDecisions.add(value);
    return const ReviewSaveResult();
  }
}

class _UndoReviewRepository extends _ReviewRepository implements AuthoritativeReviewWriter, PhotoHistoryReader, PhotoUndoWriter {
  var version = 1;
  final records = <VersionHistory>[];

  @override
  Future<ReviewDetail> detail(String fileId) async {
    final detail = await super.detail(fileId);
    return ReviewDetail(
      photo: PhotoDetail(summary: PhotoSummary.fromJson({...detail.photo.summary.toJson(), 'version': version}), tags: detail.photo.tags, subjects: detail.photo.subjects),
      decision: UserDecision(fileId: fileId, keepState: KeepState.pending, userTags: userTags, version: version),
      history: List.of(records),
    );
  }

  @override
  Future<ReviewSaveReceipt> saveAuthoritative(UserDecision value, {String? projectId}) async {
    final result = await save(value, projectId: projectId);
    userTags = value.userTags;
    final accepted = UserDecision.fromJson({...value.toJson(), 'version': ++version});
    records.add(VersionHistory(version: version, source: 'app', updatedAt: DateTime.now(), summary: '修改了标签'));
    return ReviewSaveReceipt(result: result, authoritativeDecision: accepted, authoritativePhoto: (await detail(value.fileId)).photo.summary);
  }

  @override
  Future<List<VersionHistory>> photoHistory(String fileId) async => List.of(records);

  @override
  Future<int?> currentPhotoVersion(String fileId) async => version;

  @override
  bool hasPendingPhotoWrites(String fileId, {String? projectId}) => false;

  @override
  ReviewUndoEntry? recentPhotoUndo(String fileId, {String? projectId}) => null;

  @override
  Future<ReviewSaveReceipt> undoConfirmedReview(ReviewUndoEntry entry, {String? projectId}) => saveAuthoritative(entry.before, projectId: projectId);
}

class _ManualSpeciesRepository extends _ReviewRepository implements AiSpeciesRestorer {
  int restoreCalls = 0;
  UserDecision current = const UserDecision(fileId: 'p1', keepState: KeepState.keep, userSpeciesId: 'little-egret', userSpecies: '白鹭', userScore: 4, userTags: ['湿地'], version: 1);
  @override
  Future<ReviewDetail> detail(String fileId) async => ReviewDetail(
    photo: PhotoDetail(
      summary: PhotoSummary(
        id: fileId,
        filename: '$fileId.ARW',
        format: 'RAW',
        preview: const PreviewRef(),
        analysisState: AnalysisState.completed,
        recognition: const RecognitionResult(
          candidates: [
            SpeciesCandidate(name: '普通翠鸟', confidence: .42),
            SpeciesCandidate(name: '白鹭', confidence: .37),
          ],
          isLowConfidence: true,
        ),
      ),
    ),
    decision: current,
  );
  @override
  Future<ReviewSaveReceipt> restoreAiSpecies(UserDecision value, {String? projectId}) async {
    restoreCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    current = UserDecision(fileId: value.fileId, keepState: value.keepState, userScore: value.userScore, userTags: value.userTags, version: 2);
    return ReviewSaveReceipt(authoritativeDecision: current, authoritativePhoto: (await detail(value.fileId)).photo.summary);
  }
}
