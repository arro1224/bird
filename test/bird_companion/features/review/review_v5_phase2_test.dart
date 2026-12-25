import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/features/review/data/review_checkpoint_store.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/presentation/group_review_page.dart';
import 'package:aves/bird_companion/features/review/presentation/photo_detail_page.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/photo_filmstrip.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/review_v5_darkroom_widgets.dart';
import 'package:aves/bird_companion/features/settings/data/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('屏 3 连拍分组页：3 Tab 筛选、配额弹层、快选模式与底栏同步', (tester) async {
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

    // 切快选模式并点快捷保留，底栏数量即时更新
    await tester.tap(find.byKey(const Key('group-review-v5-toggle-quick')));
    await tester.pumpAndSettle();
    expect(find.text('回组看'), findsOneWidget);
    await tester.tap(find.byKey(const Key('group-review-quick-keep-g1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 张'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final size in {'small': 40.0, 'medium': 48.0, 'large': 66.0}.entries) {
    testWidgets('viewer applies stored ${size.key} strip size and keeps each thumbnail tappable', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _V5ReviewRepository();
      await tester.pumpWidget(
        _wrap(
          repo,
          PhotoDetailPage(
            fileId: 'p1',
            displayIndex: 1,
            totalCount: 3,
            sequence: const ['p1', 'p2', 'p3'],
            groupMembers: repo.groupsData.first.members,
          ),
          thumbnailSize: size.key,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(PhotoFilmstripFrame).first).height, size.value);
      final second = find.byKey(const Key('photo-detail-strip-p2'));
      expect(tester.getSize(second).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(second).width, greaterThanOrEqualTo(48));
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(find.text('第 2 / 3 张'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('paging keeps the next thumbnail available and the selected frame in view', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 730));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _V5ReviewRepository();
    final photos = repo.groupsData.expand((group) => group.members).toList();
    await tester.pumpWidget(
      _wrap(
        repo,
        PhotoDetailPage(
          fileId: 'p1',
          totalCount: 5,
          sequence: const ['p1'],
          hasMoreSequence: true,
          loadMoreSequence: () async => PhotoSequencePage(ids: photos.map((photo) => photo.id).toList(), hasMore: false, photos: photos),
        ),
        thumbnailSize: 'large',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-next-button')));
    await tester.pumpAndSettle();
    final viewer = tester.widget<PhotoDetailV5Filmstrip>(find.byType(PhotoDetailV5Filmstrip));
    expect(viewer.memberLookup['p3'], photos[2]);
    for (final index in [3, 4, 5, 4, 3, 2, 1]) {
      final cell = find.byKey(Key('photo-detail-strip-p$index'));
      expect(cell.hitTestable(), findsOneWidget);
      await tester.tap(cell);
      await tester.pumpAndSettle();
      expect(find.text('第 $index / 5 张'), findsOneWidget);
      expect(cell.hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('单张挑片使用方案 C 配色，并支持胶片条、眼部放大与 1.35x 字号', (tester) async {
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

    expect(tester.widget<AppBar>(find.byType(AppBar)).backgroundColor, AppColors.paper);
    final decisionCard = find.descendant(of: find.byType(PhotoDetailDecisionBar), matching: find.byType(Card));
    expect(tester.widget<Card>(decisionCard).color, AppColors.paperStrong);
    expect(find.text('不选'), findsOneWidget);
    expect(find.text('待定'), findsOneWidget);
    expect(find.text('保留'), findsOneWidget);
    expect(find.text('当前列表 3 张 · 左右滑切换'), findsOneWidget);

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
    expect(find.text('第 2 / 3 张'), findsOneWidget);
    expect(find.text('当前列表 3 张 · 左右滑切换'), findsOneWidget);

    await tester.flingFrom(stageCenter, const Offset(-260, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 张'), findsOneWidget);
    expect(find.text('当前列表 3 张'), findsOneWidget);
    expect(find.text('当前列表 3 张 · 左右滑切换'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Widget _wrap(
  _V5ReviewRepository repo,
  Widget home, {
  double textScale = 1,
  String thumbnailSize = 'medium',
}) => BirdCompanionScope(
  dependencies: _Deps(repo, thumbnailSize),
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: home,
  ),
);

class _Deps implements BirdCompanionDependencies {
  _Deps(this.reviewRepository, String thumbnailSize) : settingsStore = _Store(thumbnailSize);

  @override
  final ReviewRepository reviewRepository;

  @override
  final SettingsStore settingsStore;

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
  const _Store(this.size);
  final String size;
  @override
  BirdSettingsSnapshot read() => BirdSettingsSnapshot(thumbnailSize: size);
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
    final photo = groupsData.expand((g) => g.members).firstWhere((m) => m.id == fileId, orElse: () => groupsData.first.members.first);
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
