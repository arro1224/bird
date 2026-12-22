import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/features/review/data/review_checkpoint_store.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/presentation/group_review_page.dart';
import 'package:aves/bird_companion/features/review/presentation/photo_detail_page.dart';
import 'package:aves/bird_companion/features/settings/data/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('屏 3 连拍分组页：3 Tab 筛选、配额弹层、一键留首推与底栏同步', (tester) async {
    final repo = _V5ReviewRepository();
    await tester.pumpWidget(
      _wrap(
        repo,
        const GroupReviewPage(
          batchId: 'batch-1',
          sceneName: '白鹭湿地',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('group-review-tab-uncertain')), findsOneWidget);
    expect(find.byKey(const Key('group-review-tab-recommended')), findsOneWidget);
    expect(find.byKey(const Key('group-review-tab-all')), findsOneWidget);
    expect(find.text('留多少'), findsOneWidget);
    expect(find.text('先挑照片再存盘'), findsOneWidget);
    // 拿不准 Tab 不应直接显示正向推荐理由「鸟眼清晰」
    expect(find.text('鸟眼清晰'), findsNothing);

    // 切到「全部」应看到 2 组
    await tester.tap(find.byKey(const Key('group-review-tab-all')));
    await tester.pumpAndSettle();
    expect(find.textContaining('白鹭'), findsWidgets);
    expect(find.textContaining('翠鸟'), findsWidgets);

    // 点配额规则条打开配额底部抽屉
    await tester.tap(find.byKey(const Key('group-review-v5-quota-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('group-review-v5-quota-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('group-review-quota-2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 张'), findsWidgets);

    // 点击「每组保留首选照片」先预览影响范围（涉及 2 组、新增 4 张、保留手选），确认后新增并支持一键撤销
    expect(find.text('每组保留首选照片'), findsOneWidget);
    await tester.tap(find.byKey(const Key('group-review-v5-keep-recommended')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('group-review-batch-preview-sheet')), findsOneWidget);
    expect(find.textContaining('将新增保留：4 张'), findsOneWidget);
    await tester.tap(find.byKey(const Key('group-review-batch-preview-confirm')));
    await tester.pumpAndSettle();
    expect(find.textContaining('已确认 4 张'), findsOneWidget);
    expect(find.byKey(const Key('group-review-batch-undo-bar')), findsOneWidget);
    await tester.tap(find.byKey(const Key('group-review-batch-undo-btn')));
    await tester.pumpAndSettle();
    expect(find.text('先挑照片再存盘'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('屏 4 暗室挑片：胶片条、眼部放大、滑动 2 次收敛与 1.35x 无溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _V5ReviewRepository();
    final members = repo.groupsData.first.members;
    await tester.pumpWidget(
      _wrap(
        repo,
        PhotoDetailPage(
          fileId: 'p1',
          displayIndex: 1,
          totalCount: 3,
          sequence: const ['p1', 'p2', 'p3'],
          groupMembers: members,
        ),
        textScale: 1.35,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('不选'), findsOneWidget);
    expect(find.text('稍后再看'), findsOneWidget);
    expect(find.text('留这张'), findsOneWidget);
    expect(find.byKey(const Key('photo-detail-dock-scope-note')), findsOneWidget);
    expect(find.text('同组 3 张 · 左右滑切换'), findsOneWidget);

    // 眼部放大与恢复全图切换
    await tester.tap(find.byKey(const Key('photo-detail-eye-zoom')));
    await tester.pumpAndSettle();
    expect(find.text('恢复全图'), findsOneWidget);
    await tester.tap(find.byKey(const Key('photo-detail-eye-zoom')));
    await tester.pumpAndSettle();
    expect(find.text('眼部放大'), findsOneWidget);

    // 滑动 2 次后自动收敛隐藏「左右滑切换」
    final stage = find.byKey(const Key('photo-detail-eye-zoom'));
    final stageCenter = Offset(195, tester.getTopLeft(stage).dy - 80);
    await tester.flingFrom(stageCenter, const Offset(-260, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('第 2 张 · 共 3 张'), findsOneWidget);
    expect(find.text('同组 3 张 · 左右滑切换'), findsOneWidget);

    await tester.flingFrom(stageCenter, const Offset(-260, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('第 3 张 · 共 3 张'), findsOneWidget);
    expect(find.text('同组 3 张'), findsOneWidget);
    expect(find.text('同组 3 张 · 左右滑切换'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('屏 4 暗室挑片：图片固定上方、下方信息独立滑动且切图时滚动复位', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _V5ReviewRepository();
    final members = repo.groupsData.first.members;
    await tester.pumpWidget(
      _wrap(
        repo,
        PhotoDetailPage(
          fileId: 'p1',
          displayIndex: 1,
          totalCount: 3,
          sequence: const ['p1', 'p2', 'p3'],
          groupMembers: members,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stageFinder = find.byKey(const Key('photo-detail-pinned-stage'));
    final infoScrollFinder = find.byKey(const Key('photo-detail-info-scroll'));
    expect(stageFinder, findsOneWidget);
    expect(infoScrollFinder, findsOneWidget);

    final stageRectBefore = tester.getRect(stageFinder);

    // 展开下方「照片详细信息与标签」并大幅上滑下方信息区
    final detailToggle = find.text('照片详细信息与标签');
    await tester.ensureVisible(detailToggle);
    await tester.tap(detailToggle);
    await tester.pumpAndSettle();

    await tester.drag(infoScrollFinder, const Offset(0, -360));
    await tester.pumpAndSettle();

    final scrollState = tester.state<ScrollableState>(
      find.descendant(of: infoScrollFinder, matching: find.byType(Scrollable)),
    );
    expect(scrollState.position.pixels, greaterThan(100));
    // 上方图片区域坐标必须纹丝不动
    expect(tester.getRect(stageFinder), stageRectBefore);
    // 展开的底部信息成功进入可视区
    await tester.ensureVisible(find.text('查看修改记录'));
    await tester.pumpAndSettle();
    expect(tester.getRect(stageFinder), stageRectBefore);

    // 在上方图片区左滑切到下一张，下方信息区自动回到顶部，底部判定台始终固定在底部
    final dockRectBefore = tester.getRect(find.byKey(const Key('photo-detail-pinned-dock')));
    await tester.flingFrom(stageRectBefore.center, const Offset(-260, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('第 2 张 · 共 3 张'), findsOneWidget);
    expect(scrollState.position.pixels, 0);
    expect(tester.getRect(stageFinder), stageRectBefore);
    expect(tester.getRect(find.byKey(const Key('photo-detail-pinned-dock'))), dockRectBefore);
    expect(tester.takeException(), isNull);
  });
}

Widget _wrap(
  _V5ReviewRepository repo,
  Widget home, {
  double textScale = 1,
}) => BirdCompanionScope(
  dependencies: _Deps(repo),
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: home,
  ),
);

class _Deps implements BirdCompanionDependencies {
  _Deps(this.reviewRepository);

  @override
  final ReviewRepository reviewRepository;

  @override
  final SettingsStore settingsStore = const _Store();

  @override
  final SessionRefreshCoordinator refreshCoordinator = SessionRefreshCoordinator();

  @override
  final AppDataChangeBus dataChangeBus = AppDataChangeBus();

  @override
  final ReviewCheckpointStore reviewCheckpointStore = ReviewCheckpointStore.memory();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Store implements SettingsStore {
  const _Store();
  @override
  BirdSettingsSnapshot read() => const BirdSettingsSnapshot();
  @override
  Future<void> write(BirdSettingsSnapshot snapshot) async {}
}

class _V5ReviewRepository implements ReviewRepository {
  final Map<String, UserDecision> decisions = {};

  final List<BirdGroup> groupsData = const [
    BirdGroup(
      id: 'g1',
      type: 'burst',
      representativeFileId: 'p1',
      memberFileIds: ['p1', 'p2', 'p3'],
      members: [
        PhotoSummary(
          id: 'p1',
          filename: 'IMG_0001.ARW',
          format: 'RAW',
          preview: PreviewRef(),
          analysisState: AnalysisState.completed,
          clarityState: ClarityState.clear,
          recognition: RecognitionResult(
            candidates: [
              SpeciesCandidate(name: '白鹭', confidence: 0.45),
              SpeciesCandidate(name: '中白鹭', confidence: 0.38),
            ],
            isLowConfidence: true,
          ),
          rating: RatingResult(totalScore: 4.5, reasonTags: ['眼部清晰']),
        ),
        PhotoSummary(
          id: 'p2',
          filename: 'IMG_0002.ARW',
          format: 'RAW',
          preview: PreviewRef(),
          analysisState: AnalysisState.completed,
          clarityState: ClarityState.clear,
          recognition: RecognitionResult(
            candidates: [SpeciesCandidate(name: '白鹭', confidence: 0.88)],
          ),
          rating: RatingResult(totalScore: 4.1),
        ),
        PhotoSummary(
          id: 'p3',
          filename: 'IMG_0003.ARW',
          format: 'RAW',
          preview: PreviewRef(),
          analysisState: AnalysisState.completed,
          clarityState: ClarityState.average,
          recognition: RecognitionResult(
            candidates: [SpeciesCandidate(name: '白鹭', confidence: 0.82)],
          ),
          rating: RatingResult(totalScore: 3.4),
        ),
      ],
    ),
    BirdGroup(
      id: 'g2',
      type: 'burst',
      representativeFileId: 'p4',
      memberFileIds: ['p4', 'p5'],
      members: [
        PhotoSummary(
          id: 'p4',
          filename: 'IMG_0004.ARW',
          format: 'RAW',
          preview: PreviewRef(),
          analysisState: AnalysisState.completed,
          clarityState: ClarityState.clear,
          recognition: RecognitionResult(
            candidates: [SpeciesCandidate(name: '普通翠鸟', confidence: 0.94)],
          ),
          rating: RatingResult(totalScore: 4.7),
        ),
        PhotoSummary(
          id: 'p5',
          filename: 'IMG_0005.ARW',
          format: 'RAW',
          preview: PreviewRef(),
          analysisState: AnalysisState.completed,
          clarityState: ClarityState.clear,
          recognition: RecognitionResult(
            candidates: [SpeciesCandidate(name: '普通翠鸟', confidence: 0.91)],
          ),
          rating: RatingResult(totalScore: 4.0),
        ),
      ],
    ),
  ];

  @override
  Future<List<BirdGroup>> groups(String batchId, {String? sceneId}) async => groupsData;

  @override
  Future<ReviewDetail> detail(String fileId) async {
    final photo = groupsData
        .expand((g) => g.members)
        .firstWhere((m) => m.id == fileId, orElse: () => groupsData.first.members.first);
    return ReviewDetail(
      photo: PhotoDetail(
        summary: photo,
        subjects: const [SubjectBox(x: .32, y: .22, width: .34, height: .48)],
      ),
      decision: decisions[fileId],
    );
  }

  @override
  Future<ReviewSaveResult> save(UserDecision value, {String? projectId}) async {
    decisions[value.fileId] = value;
    return const ReviewSaveResult();
  }
}
