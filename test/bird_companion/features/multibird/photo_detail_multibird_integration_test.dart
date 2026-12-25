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
import 'package:aves/bird_companion/features/review/presentation/version_history_page.dart';
import 'package:aves/bird_companion/features/settings/data/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'multi_bird_detail_cubit_test.dart' show DetailReadRepository;
import 'support.dart';
import 'mb4_support.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';

void main() {
  testWidgets('photo menu and more information open the same unified modification history', (tester) async {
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

    void verifyHistory() {
      expect(find.byType(VersionHistoryPage), findsOneWidget);
      expect(find.text('设为精选'), findsOneWidget);
      expect(find.text('改了鸟名'), findsOneWidget);
      expect(tester.getTopLeft(find.text('设为精选')).dy, lessThan(tester.getTopLeft(find.text('改了鸟名')).dy));
    }

    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本张修改记录'));
    await tester.pumpAndSettle();
    verifyHistory();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    final information = find.text('更多信息');
    await tester.scrollUntilVisible(information, 250, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(information).dx, closeTo(tester.getTopLeft(find.text('详细指标')).dx, 0.5));
    await tester.tap(information);
    await tester.pumpAndSettle();
    final history = find.widgetWithText(OutlinedButton, '修改记录');
    await tester.ensureVisible(history);
    await tester.pumpAndSettle();
    await tester.tap(history);
    await tester.pumpAndSettle();
    verifyHistory();
    expect(actions.queries, [(after: 0, through: null), (after: 0, through: null)]);

    dependencies.deviceSessionCubit.switchTo('test-box-b');
    dependencies.deviceSessionCubit.switchTo('test-box-a');
    await tester.pumpAndSettle();
    expect(find.text('连接已变化，请返回照片重新打开修改记录。'), findsOneWidget);
    expect(find.text('设为精选'), findsNothing);
    expect(find.text('改了鸟名'), findsNothing);
  });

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

    await tap(find.byKey(const ValueKey('multibird-metrics-link')));
    final edit = find.widgetWithIcon(OutlinedButton, Icons.edit_outlined);
    await tap(edit);
    if (find.byType(TextField).evaluate().isEmpty) await tester.scrollUntilVisible(find.byType(TextField), 200, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await tester.enterText(find.byType(TextField), '人工新鸟种');
    await tap(find.byKey(const ValueKey('multibird-save-decision')));
    expect(actions.submitted.single.subjectId, testSnapshot().primarySubjectId);
    await tap(find.text('收起'));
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
  testWidgets('the three photo decisions stay on one row with large text', (tester) async {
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
    final pending = tester.widget<FilledButton>(find.byKey(const Key('photo-detail-action-pending'))).style!;
    for (final action in ['keep', 'pending', 'discard']) {
      final style = tester.widget<FilledButton>(find.byKey(Key('photo-detail-action-$action'))).style!;
      expect(style.foregroundColor!.resolve({}), Colors.black);
      expect(style.backgroundColor!.resolve({}), pending.backgroundColor!.resolve({}));
      expect(style.side!.resolve({})!.color, pending.side!.resolve({})!.color);
    }
    final discardPosition = tester.getTopLeft(find.text('不选'));
    final pendingPosition = tester.getTopLeft(find.text('待定'));
    final keepPosition = tester.getTopLeft(find.text('保留'));
    expect(discardPosition.dy, pendingPosition.dy);
    expect(pendingPosition.dy, keepPosition.dy);
    expect(discardPosition.dx, lessThan(pendingPosition.dx));
    expect(pendingPosition.dx, lessThan(keepPosition.dx));
    expect(tester.takeException(), isNull);
    await tester.tap(keep);
    await tester.pumpAndSettle();
    expect(dependencies.reviewRepository.saved.single.keepState, KeepState.keep);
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

class _Review implements ReviewRepository, PhotoHistoryReader {
  final saved = <UserDecision>[];
  int version = 12;
  @override
  Future<List<VersionHistory>> photoHistory(String fileId) async => [
    VersionHistory(version: 13, source: 'app', updatedAt: DateTime.utc(2026, 12, 16), summary: '设为精选'),
  ];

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
