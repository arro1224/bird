import 'package:aves/bird_companion/app/theme/app_theme.dart';
import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/core/models/device_models.dart';
import 'package:aves/bird_companion/core/models/job_models.dart';
import 'package:aves/bird_companion/features/storage/domain/card_scan_result.dart';
import 'package:aves/bird_companion/features/tasks/demo/demo_task_experience_data_source.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_home_capability_resolver.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_home_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('B4-03 识别入口按真实任务状态分流', () {
    test('已完成的识别入口变成「看结果」，不再提示新建配置', () {
      final capabilities = _capabilities([
        _analysis('job-done', BirdJobState.completed),
      ]);
      final analysis = capabilities.firstWhere((item) => item.type == TaskType.aiAnalysis);
      expect(analysis.label, '看识别结果');
      expect(analysis.hint, '这一批已经识别过');
      expect(analysis.enabled, isTrue);
    });

    test('失败/取消的识别入口指向真实支持的操作', () {
      expect(
        _capabilities([_analysis('job-failed', BirdJobState.failed)])
            .firstWhere((item) => item.type == TaskType.aiAnalysis)
            .label,
        '看识别问题',
      );
      expect(
        _capabilities([_analysis('job-cancelled', BirdJobState.cancelled)])
            .firstWhere((item) => item.type == TaskType.aiAnalysis)
            .label,
        '看识别记录',
      );
    });

    test('没有识别任务时保持「分析照片」', () {
      final analysis = _capabilities(const []).firstWhere((item) => item.type == TaskType.aiAnalysis);
      expect(analysis.label, isNull);
      expect(analysis.hint, isNull);
    });
  });

  group('B4-05 失败任务纳入历史', () {
    testWidgets('历史与「只看有问题的」都能找到失败识别', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 2200);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final controller = TaskExperienceController(const _HistoryDataSource());
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: TaskHomePage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      final failedRow = find.byKey(const Key('task-record-failed-1'));
      await tester.scrollUntilVisible(failedRow, 240, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(failedRow);
      await tester.pumpAndSettle();
      expect(failedRow, findsOneWidget);
      expect(find.descendant(of: failedRow, matching: find.text('失败')), findsOneWidget);
      expect(find.descendant(of: failedRow, matching: find.text('有 0 张没成功')), findsNothing);

      final problems = find.byKey(const Key('task-history-problems'));
      await tester.scrollUntilVisible(problems, 240, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(problems);
      await tester.pumpAndSettle();
      await tester.tap(problems);
      await tester.pumpAndSettle();

      expect(failedRow, findsOneWidget);
      expect(find.byKey(const Key('task-record-done-1')), findsNothing);
    });
  });

  group('B4-04 读取失败保留上次确认状态', () {
    testWidgets('读取失败时提示这是上次确认的状态，并可重试', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 1600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final controller = TaskExperienceController(const _HistoryDataSource());
      addTearDown(controller.dispose);
      controller.lastConfirmedAt = DateTime(2026, 12, 3, 20, 45);
      controller.setBusyState(error: StateError('box unreachable'));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: TaskHomePage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-read-state-notice')), findsOneWidget);
      expect(find.textContaining('12月3日 20:45'), findsOneWidget);
      expect(find.byKey(const Key('task-read-state-retry')), findsOneWidget);
      // 已知任务不能被读取失败清空。
      expect(find.byKey(const Key('task-record-done-1')), findsOneWidget);
    });
  });
}

List<TaskHomeActionCapability> _capabilities(Iterable<BirdJobStatus> jobs) => TaskHomeCapabilityResolver.resolveCapabilities(
  connected: true,
  authorityReady: true,
  deviceStatus: _status,
  currentProject: _project,
  currentScan: const CardScanResult(state: CardScanState.detected, cardId: 'card-1', photoCount: 24),
  jobs: jobs,
  hasPendingOperations: false,
);

BirdJobStatus _analysis(String id, BirdJobState state) => BirdJobStatus(
  id: id,
  type: BirdJobType.analysis,
  state: state,
  sourceProjectId: _project.id,
  availableActions: const [],
);

final _status = DeviceStatus(
  connection: DeviceConnection(
    id: 'box-b4',
    name: 'B4 box',
    baseUri: Uri.parse('http://192.168.4.1:8080'),
    networkMode: NetworkMode.manual,
    apiVersion: 'v1',
    isPaired: true,
  ),
  card: const CardStatus(inserted: true, readable: true),
);

final _project = BatchSummary(
  id: 'project-b4',
  name: 'B4 project',
  createdAt: DateTime.utc(2026, 12, 3),
  totalFiles: 38,
  analyzedCount: 38,
  reviewCount: 0,
  keepCount: 38,
  discardCount: 0,
  pendingCopyCount: 0,
  copyState: 'pending',
);

class _HistoryDataSource implements TaskExperienceDataSource {
  const _HistoryDataSource();

  @override
  List<TaskSummary> initialTasks() => [
    const TaskSummary(
      id: 'failed-1',
      type: TaskType.aiAnalysis,
      title: 'AI分析',
      processed: 19,
      total: 110,
      progressPercent: 17,
      remainingMinutes: 0,
      state: TaskRunState.failed,
      sourceBatch: '东滩晨拍',
      sourceBatchId: 'batch-b4',
      failureReason: '盒子连接中断',
    ),
    TaskSummary(
      id: 'done-1',
      type: TaskType.copy,
      title: '复制照片',
      processed: 38,
      total: 38,
      progressPercent: 100,
      remainingMinutes: 0,
      state: TaskRunState.completed,
      sourceBatch: '东滩晨拍',
      sourceBatchId: 'batch-b4',
      finishedAt: DateTime(2026, 12, 3, 18, 30),
    ),
  ];

  @override
  List<TaskType> executableTaskTypes() => const [TaskType.aiAnalysis];

  @override
  SdCardSnapshot initialSdCard() => const DemoTaskExperienceDataSource().initialSdCard();

  @override
  CopyEstimate copyEstimate(CopyMode mode) => const DemoTaskExperienceDataSource().copyEstimate(mode);

  @override
  TaskCompletion completion() => const DemoTaskExperienceDataSource().completion();
}
