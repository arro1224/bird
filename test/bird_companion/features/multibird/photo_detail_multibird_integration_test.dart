import 'dart:async';
import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/device_models.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/session/device_session.dart';
import 'package:aves/bird_companion/core/session/device_session_cubit.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/presentation/photo_detail_page.dart';
import 'package:aves/bird_companion/features/settings/data/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'multi_bird_detail_cubit_test.dart' show DetailReadRepository;
import 'support.dart';
import 'mb4_support.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';

void main() {
  testWidgets('subject save blocks stale photo actions until matching photo detail arrives', (tester) async {
    final actions = ActionRepository();
    final dependencies = _Dependencies(multiBird: actions);
    addTearDown(dependencies.dispose);
    await tester.pumpWidget(
      BirdCompanionScope(
        dependencies: dependencies,
        child: const MaterialApp(
          home: PhotoDetailPage(
            fileId: 'test-file',
            reviewContext: ReviewContext(batchId: 'test-project', photoIds: ['test-file']),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      if (finder.evaluate().isEmpty) await tester.scrollUntilVisible(finder, 250, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const ValueKey('multibird-edit-current')));
    if (find.byType(TextField).evaluate().isEmpty) await tester.scrollUntilVisible(find.byType(TextField), 200, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await tester.enterText(find.byType(TextField), '人工新鸟种');
    await tap(find.byKey(const ValueKey('multibird-save-decision')));
    expect(actions.submitted.single.subjectId, testSnapshot().primarySubjectId);
    tester.state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.textContaining('照片信息尚未更新'), findsOneWidget);
    final keep = find.byKey(const Key('photo-detail-action-keep'));
    await tester.ensureVisible(keep);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(keep).onPressed, isNull);
    expect(dependencies.reviewRepository.saved, isEmpty);
    dependencies.reviewRepository.version = 13;
    tester.state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tap(find.text('刷新照片信息'));
    expect(find.textContaining('照片信息尚未更新'), findsNothing);
    await tap(keep);
    expect(dependencies.reviewRepository.saved.single.keepState, KeepState.keep);
    expect(dependencies.reviewRepository.saved.single.version, 13);
    expect(tester.takeException(), isNull);
  });
  testWidgets('production detail uses the multibird repository but photo keep preserves original photo fields', (tester) async {
    final dependencies = _Dependencies();
    addTearDown(dependencies.dispose);
    await tester.pumpWidget(
      BirdCompanionScope(
        dependencies: dependencies,
        child: const MaterialApp(
          home: PhotoDetailPage(
            fileId: 'test-file',
            reviewContext: ReviewContext(batchId: 'test-project', photoIds: ['test-file']),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final selected = find.byKey(ValueKey('multibird-selector-${testSnapshot().subjects[1].id}'));
    await tester.ensureVisible(selected);
    await tester.pumpAndSettle();
    await tester.tap(selected);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '池鹭');
    final keep = find.byKey(const Key('photo-detail-action-keep'));
    await tester.ensureVisible(keep);
    await tester.pumpAndSettle();
    await tester.tap(keep);
    await tester.pumpAndSettle();
    expect(dependencies.reviewRepository.saved.single.fileId, 'test-file');
    expect(dependencies.reviewRepository.saved.single.userSpecies, '原照片人工鸟种');
    expect(dependencies.reviewRepository.saved.single.keepState, KeepState.keep);
    expect(tester.takeException(), isNull);
  });
  testWidgets('a box switch blocks photo actions and old popup mutations', (tester) async {
    final dependencies = _Dependencies();
    addTearDown(dependencies.dispose);
    await tester.pumpWidget(
      BirdCompanionScope(
        dependencies: dependencies,
        child: const MaterialApp(
          home: PhotoDetailPage(
            fileId: 'test-file',
            reviewContext: ReviewContext(batchId: 'test-project', photoIds: ['test-file']),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    dependencies.deviceSessionCubit.switchTo('other-device');
    await tester.pumpAndSettle();
    expect(find.text('连接已变化'), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设为精选'));
    await tester.pumpAndSettle();
    expect(dependencies.reviewRepository.saved, isEmpty);
  });
  testWidgets('production photo actions fit a narrow screen with large text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dependencies = _Dependencies();
    addTearDown(dependencies.dispose);
    await tester.pumpWidget(
      BirdCompanionScope(
        dependencies: dependencies,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: const PhotoDetailPage(
            fileId: 'test-file',
            reviewContext: ReviewContext(batchId: 'test-project', photoIds: ['test-file']),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final keep = find.byKey(const Key('photo-detail-action-keep'));
    await tester.ensureVisible(keep);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(keep);
    await tester.pumpAndSettle();
    expect(dependencies.reviewRepository.saved.single.keepState, KeepState.keep);
    expect(tester.takeException(), isNull);
  });

  testWidgets('darkroom multibird pins photo stage above scrollable info area at 393x844', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dependencies = _Dependencies();
    addTearDown(dependencies.dispose);
    await tester.pumpWidget(
      BirdCompanionScope(
        dependencies: dependencies,
        child: const MaterialApp(
          home: PhotoDetailPage(
            fileId: 'test-file',
            reviewContext: ReviewContext(batchId: 'test-project', photoIds: ['test-file']),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stageFinder = find.byKey(const Key('photo-detail-pinned-stage'));
    final infoScrollFinder = find.byKey(const Key('photo-detail-info-scroll'));
    expect(stageFinder, findsOneWidget);
    expect(infoScrollFinder, findsOneWidget);
    final stageRectBefore = tester.getRect(stageFinder);
    final infoRectBefore = tester.getRect(infoScrollFinder);
    expect(infoRectBefore.top, greaterThanOrEqualTo(stageRectBefore.bottom));

    // 展开「详细指标」并向下滚动查看下方信息，验证图片始终固定在上方
    final detailsToggle = find.byKey(const ValueKey('multibird-details-toggle'));
    await tester.ensureVisible(detailsToggle);
    await tester.tap(detailsToggle);
    await tester.pumpAndSettle();

    final moreInfo = find.text('更多信息');
    await tester.ensureVisible(moreInfo);
    await tester.tap(moreInfo);
    await tester.pumpAndSettle();

    await tester.drag(infoScrollFinder, const Offset(0, -400));
    await tester.pumpAndSettle();

    final scrollState = tester.state<ScrollableState>(
      find.descendant(of: infoScrollFinder, matching: find.byType(Scrollable)),
    );
    expect(scrollState.position.pixels, greaterThan(120));
    expect(tester.getRect(stageFinder), stageRectBefore);
    expect(find.text('查看照片修改记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Device extends Cubit<DeviceSessionState> implements DeviceSessionCubit {
  _Device()
    : super(
        DeviceSessionState(
          phase: DeviceSessionPhase.connected,
          device: DeviceConnection(id: 'test-box-a', name: 'test', baseUri: Uri.parse('http://fixture-box'), networkMode: NetworkMode.directAp),
        ),
      );
  void switchTo(String id) => emit(
    DeviceSessionState(
      phase: DeviceSessionPhase.connected,
      device: DeviceConnection(id: id, name: 'test', baseUri: Uri.parse('http://fixture-box'), networkMode: NetworkMode.directAp),
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Dependencies implements BirdCompanionDependencies {
  _Dependencies({MultiBirdRepository? multiBird}) : multiBirdRepository = multiBird ?? DetailReadRepository();
  @override
  final _Review reviewRepository = _Review();
  @override
  final MultiBirdRepository multiBirdRepository;
  @override
  final _Device deviceSessionCubit = _Device();
  @override
  final settingsStore = _Settings();
  @override
  final dataChangeBus = AppDataChangeBus();
  @override
  final refreshCoordinator = SessionRefreshCoordinator();
  @override
  void dispose() {
    unawaited(deviceSessionCubit.close());
    unawaited(dataChangeBus.dispose());
    unawaited(refreshCoordinator.dispose());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings implements SettingsStore {
  @override
  BirdSettingsSnapshot read() => const BirdSettingsSnapshot();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Review implements ReviewRepository {
  final saved = <UserDecision>[];
  int version = 12;
  @override
  Future<ReviewDetail> detail(String id) async => ReviewDetail(
    photo: PhotoDetail(
      summary: PhotoSummary(id: id, filename: '$id.JPG', format: 'JPEG', preview: const PreviewRef(), analysisState: AnalysisState.completed, version: version),
    ),
    decision: UserDecision(fileId: id, keepState: saved.lastOrNull?.keepState ?? KeepState.pending, userSpecies: '原照片人工鸟种', version: version),
  );
  @override
  Future<ReviewSaveResult> save(UserDecision value, {String? projectId}) async {
    saved.add(value);
    return const ReviewSaveResult();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
