import 'package:aves/bird_companion/app/theme/app_theme.dart';
import 'package:aves/bird_companion/features/tasks/demo/demo_task_experience_data_source.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_detail_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_home_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_home_sections.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_stage_bodies.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('任务首页按 V5 去卡片化结构组织：三方状态带 / 主焦点区 / 细线工具与历史', (tester) async {
    final controller = TaskExperienceController(
      const DemoTaskExperienceDataSource(),
    );
    addTearDown(controller.dispose);
    await tester.binding.setSurfaceSize(const Size(426, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: TaskHomePage(controller: controller, onReconnect: () {}),
      ),
    );

    expect(find.byType(TaskV5TopBar), findsOneWidget);
    expect(find.byType(TaskV5TelemetryStrip), findsOneWidget);
    expect(find.text('任务'), findsOneWidget);
    expect(find.byKey(const Key('task-help-button')), findsOneWidget);
    expect(find.text('以前的任务'), findsOneWidget);

    // V5 首页细线平铺工具行，不再出现技术词。
    expect(find.text('导入新照片'), findsWidgets);
    expect(find.text('导入/索引'), findsNothing);
    expect(find.text('AI分析'), findsNothing);

    // 不再使用主视觉百分比，改成「已完成 / 还剩」。
    expect(find.text('65%'), findsNothing);
    expect(find.textContaining('还剩'), findsWidgets);

    for (final forbidden in ['NAS 访问', 'SD 卡照片分拣', '其他任务', '开始新任务', '下一步']) {
      expect(find.text(forbidden), findsNothing);
    }
  });

  testWidgets('筛选按钮与操作入口保持大触控尺寸', (tester) async {
    final controller = TaskExperienceController(
      const DemoTaskExperienceDataSource(),
    );
    addTearDown(controller.dispose);
    await tester.binding.setSurfaceSize(const Size(426, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: TaskHomePage(controller: controller, onReconnect: () {}),
      ),
    );

    // V5 首页细线平铺行保持 ≥ 56 触控高度。
    final importTile = find.byKey(const Key('task-action-importIndex'));
    expect(importTile, findsOneWidget);
    expect(tester.getSize(importTile).height, greaterThanOrEqualTo(56));

    // 首页底部一行进入「以前的任务」页，进去后筛选按钮保持 ≥ 48 触控高度。
    final historyLink = find.byKey(const Key('task-history-entry-link'));
    expect(historyLink, findsOneWidget);
    await tester.tap(historyLink);
    await tester.pumpAndSettle();

    for (final key in ['task-history-all', 'task-history-problems']) {
      final control = find.byKey(Key(key));
      expect(control, findsOneWidget);
      expect(tester.getSize(control).height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('未连接时展示 V5 K7 展台、状态提示、连接按钮与手机识鸟入口', (tester) async {
    final controller = TaskExperienceController(
      const DemoTaskExperienceDataSource(),
    )..setConnectionState(TaskConnectionState.disconnected);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: TaskHomePage(controller: controller, onReconnect: () {}),
      ),
    );

    expect(find.byType(TaskV5OfflineShowcase), findsOneWidget);
    expect(find.byKey(const Key('task-connection-chip')), findsOneWidget);
    expect(find.text('拍鸟盒子 K7 未连接'), findsOneWidget);
    expect(find.text('打开盒子后连接'), findsOneWidget);
    expect(find.byKey(const Key('task-reconnect-button')), findsOneWidget);
    expect(find.byKey(const Key('task-v5-phone-bird-id')), findsOneWidget);
  });

  testWidgets('任务级失败且没有失败项时不显示“失败 0 项”', (tester) async {
    final controller = TaskExperienceController(
      const DemoTaskExperienceDataSource(),
    );
    addTearDown(controller.dispose);
    controller.replaceRepositoryTasks([
      const TaskSummary(
        id: 'job-failed-without-items',
        type: TaskType.copy,
        title: '复制照片',
        processed: 0,
        total: 10,
        progressPercent: 0,
        remainingMinutes: 0,
        state: TaskRunState.failed,
        failedCount: 0,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: TaskDetailPage(controller: controller, taskId: 'job-failed-without-items'),
      ),
    );

    expect(find.text('失败 0 项'), findsNothing);
    expect(find.text('失败'), findsWidgets);
  });

  testWidgets('已不存在的任务显示占位而不是抛 firstWhere 异常', (tester) async {
    final controller = TaskExperienceController(
      const DemoTaskExperienceDataSource(),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: TaskDetailPage(controller: controller, taskId: 'job-missing'),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.textContaining('已不在当前任务列表'), findsOneWidget);
  });
}
