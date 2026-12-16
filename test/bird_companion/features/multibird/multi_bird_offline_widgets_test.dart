import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/app/theme/app_theme.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/device_models.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/session/device_session.dart';
import 'package:aves/bird_companion/core/session/device_session_cubit.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';
import 'package:aves/bird_companion/features/settings/data/settings_store.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/presentation/photo_detail_page.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_repository_impl.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_detail_section.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_pending_panel.dart';
import 'mb4_support.dart';
import 'support.dart';

const _photo = PhotoDetail(
  summary: PhotoSummary(id: 'test-file', filename: 'PHOTO.JPG', format: 'JPEG', preview: PreviewRef(), version: 12, analysisState: AnalysisState.completed),
);
void main() {
  late ActionApi api;
  late MemoryMultiBirdCache cache;
  late PendingOperationStore locks;
  late MultiBirdRepositoryImpl repo;
  late AppDataChangeBus bus;
  bool connected = true;
  setUp(() async {
    api = ActionApi();
    cache = MemoryMultiBirdCache();
    locks = PendingOperationStore.memory();
    bus = AppDataChangeBus();
    connected = true;
    repo = MultiBirdRepositoryImpl(api, cache, deviceId: () => 'test-box-a', isConnected: () => connected, projectWrites: locks, changeBus: bus, changes: bus.changes);
    await repo.read('test-project', 'test-file');
  });
  tearDown(() async {
    await repo.dispose();
    await bus.dispose();
    await locks.dispose();
  });
  Future<void> tap(WidgetTester tester, Finder target, {bool up = false}) async {
    final scroll = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last;
    if (target.evaluate().isEmpty) await tester.scrollUntilVisible(target, up ? -250 : 250, scrollable: scroll);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String text) async {
    final target = find.byType(TextField);
    if (target.evaluate().isEmpty) await tester.scrollUntilVisible(target, 220, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await tester.enterText(target, text);
  }

  Future<void> pumpPage(WidgetTester tester, _Dependencies deps) async {
    await tester.pumpWidget(
      BirdCompanionScope(
        dependencies: deps,
        child: const MaterialApp(
          home: PhotoDetailPage(
            fileId: 'test-file',
            reviewContext: ReviewContext(batchId: 'test-project', photoIds: ['test-file']),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> detail(WidgetTester tester, {double width = 390, double scale = 1}) async {
    await tester.binding.setSurfaceSize(Size(width, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              MultiBirdDetailSection(repository: repo, projectId: 'test-project', photo: _photo, photoVersion: 12, changes: bus.changes, legacyContent: const Text('旧详情'), photoActions: const Text('照片操作'), moreInformation: const SizedBox()),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('offline C1 persists local species while authoritative AI and primary remain unchanged', (tester) async {
    connected = false;
    await detail(tester);
    await tap(tester, find.byKey(ValueKey('multibird-selector-${testSnapshot().subjects[1].id}')));
    await tap(tester, find.byKey(const ValueKey('multibird-edit-current')));
    await enter(tester, '离线人工鸟名');
    await tap(tester, find.byKey(const ValueKey('multibird-save-decision')));
    expect(repo.pendingDecisions().single.delivery, MultiBirdDelivery.unsent);
    expect(repo.pendingDecisions().single.intent.species, '离线人工鸟名');
    expect(repo.pendingDecisions().single.intent.subjectId, testSnapshot().subjects[1].id);
    expect(api.submitted, isEmpty);
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '池鹭');
    expect(find.textContaining('仅保存在本机'), findsOneWidget);
    expect(find.textContaining('盒子结果尚未改变'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('queued editor exposes local cancel with confirmation and never submits N2', (tester) async {
    connected = false;
    await repo.queueDecision(intentFor());
    await detail(tester);
    await tap(tester, find.text('处理上次逐鸟修改'));
    await tap(tester, find.byKey(const ValueKey('multibird-cancel-queued')));
    expect(repo.pendingDecisions(), hasLength(1));
    await tester.tap(find.text('撤销修改'));
    await tester.pumpAndSettle();
    expect(repo.pendingDecisions(), isEmpty);
    expect(api.submitted, isEmpty);
  });
  testWidgets('pending panel distinguishes unknown result and offers no false local cancel', (tester) async {
    api.decideWith = (_) async => throw const ApiException(message: 'timeout', code: 'NETWORK_UNREACHABLE');
    await expectLater(repo.submitDecision(intentFor()), throwsA(isA<ApiException>()));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [MultiBirdPendingPanel(actions: repo, onOpen: (_) async {})],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('结果待确认'), findsOneWidget);
    expect(find.text('撤销待处理修改'), findsNothing);
  });
  testWidgets('pending panel cancel preserves photo and clears only proven unsent work', (tester) async {
    connected = false;
    await repo.queueDecision(intentFor());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [MultiBirdPendingPanel(actions: repo, onOpen: (_) async {})],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('撤销待处理修改'));
    await tester.tap(find.text('撤销修改'));
    await tester.pumpAndSettle();
    expect(repo.pendingDecisions(), isEmpty);
    expect(api.submitted, isEmpty);
    expect(find.text('逐鸟待同步修改 0 项'), findsOneWidget);
  });
  testWidgets('rerun conflict keeps original draft and cannot attach it to a new numbered bird', (tester) async {
    connected = false;
    await repo.queueDecision(intentFor(name: '旧目标草稿', id: null));
    connected = true;
    api.readSnapshot = (_) async => testSnapshot(photoVersion: 14, snapshotVersion: 3, projectVersion: 32, revision: 'new-run');
    await repo.synchronizeDecisions();
    connected = false;
    await detail(tester);
    await tap(tester, find.text('处理上次逐鸟修改'));
    connected = true;
    await tap(tester, find.byKey(const ValueKey('multibird-refresh-conflict')));
    expect(find.textContaining('不会按编号迁移'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '旧目标草稿');
    expect(api.submitted, isEmpty);
  });
  for (final width in [320.0, 390.0, 426.0]) {
    testWidgets('offline queue controls fit ${width}dp and 1.5x text', (tester) async {
      connected = false;
      await detail(tester, width: width, scale: 1.5);
      await tap(tester, find.byKey(const ValueKey('multibird-edit-current')));
      await enter(tester, '大字离线鸟名');
      await tap(tester, find.byKey(const ValueKey('multibird-save-decision')));
      expect(repo.pendingDecisions(), hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('actual photo actions remain blocked by a queued bird and recover after local cancel', (tester) async {
    connected = false;
    final request = intentFor();
    await repo.queueDecision(request);
    final deps = _Dependencies(repo, bus);
    addTearDown(deps.dispose);
    await pumpPage(tester, deps);
    final keep = find.byKey(const Key('photo-detail-action-keep'));
    await tester.scrollUntilVisible(keep, 250, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(keep).onPressed, isNull);
    await repo.cancelDecision(request);
    await tester.pumpAndSettle();
    await tap(tester, keep);
    expect(deps.reviewRepository.saved, hasLength(1));
    expect(api.submitted, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('background acknowledgement refreshes actual photo version before re-enabling photo actions', (tester) async {
    connected = false;
    await repo.queueDecision(intentFor());
    final deps = _Dependencies(repo, bus);
    addTearDown(deps.dispose);
    await pumpPage(tester, deps);
    var latest = testSnapshot();
    api.readSnapshot = (_) async => latest;
    api.decideWith = (intent) async {
      final receipt = receiptFor(intent);
      latest = receipt.snapshot;
      deps.reviewRepository.version = latest.photoVersion;
      return receipt;
    };
    connected = true;
    final result = await repo.synchronizeDecisions();
    expect(result.applied, 1);
    await tester.pumpAndSettle();
    final keep = find.byKey(const Key('photo-detail-action-keep'));
    await tap(tester, keep);
    expect(deps.reviewRepository.saved.single.version, 13);
    expect(deps.reviewRepository.loads, greaterThan(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final originalOwner in [true, false]) {
    testWidgets('only current-owner bird acknowledgement invalidates stale photo undo: $originalOwner', (tester) async {
      final deps = _Dependencies(repo, bus);
      addTearDown(deps.dispose);
      await pumpPage(tester, deps);
      await tap(tester, find.byKey(const Key('photo-detail-action-keep')));
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text('撤销最近修改'), findsOneWidget);
      Navigator.of(tester.element(find.text('撤销最近修改'))).pop();
      await tester.pumpAndSettle();
      deps.reviewRepository.version = 13;
      bus.publishChange(MultiBirdDecisionApplied(deviceId: originalOwner ? 'test-box-a' : 'other', projectId: 'test-project', fileId: 'test-file', photoVersion: 13, operationId: 'fixture-committed-bird'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text('撤销最近修改'), originalOwner ? findsNothing : findsOneWidget);
      expect(deps.reviewRepository.saved, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

class _Device extends Cubit<DeviceSessionState> implements DeviceSessionCubit {
  _Device()
    : super(
        DeviceSessionState(
          phase: DeviceSessionPhase.connected,
          device: DeviceConnection(id: 'test-box-a', name: 'test', baseUri: Uri.parse('http://fixture'), networkMode: NetworkMode.directAp),
        ),
      );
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
  int version = 12, loads = 0;
  final saved = <UserDecision>[];
  @override
  Future<ReviewDetail> detail(String fileId) async {
    loads++;
    return ReviewDetail(
      photo: PhotoDetail(
        summary: PhotoSummary(id: fileId, filename: 'PHOTO.JPG', format: 'JPEG', preview: const PreviewRef(), version: version, analysisState: AnalysisState.completed),
      ),
      decision: UserDecision(fileId: fileId, keepState: KeepState.pending, userSpecies: '原照片人工鸟种', version: version),
    );
  }

  @override
  Future<ReviewSaveResult> save(UserDecision value, {String? projectId}) async {
    saved.add(value);
    return const ReviewSaveResult();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Dependencies implements BirdCompanionDependencies {
  _Dependencies(this.multiBirdRepository, this.dataChangeBus);
  @override
  final MultiBirdRepositoryImpl multiBirdRepository;
  @override
  final AppDataChangeBus dataChangeBus;
  @override
  final _Review reviewRepository = _Review();
  @override
  final _Device deviceSessionCubit = _Device();
  @override
  final settingsStore = _Settings();
  @override
  final refreshCoordinator = SessionRefreshCoordinator();
  @override
  void dispose() {
    unawaited(deviceSessionCubit.close());
    unawaited(refreshCoordinator.dispose());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
