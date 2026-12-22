import 'dart:io';

import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/app/theme/app_theme.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_config_cubit.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_confirmation_page.dart';
import 'package:aves/bird_companion/features/tasks/demo/demo_task_experience_data_source.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_home_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_help_sheet.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_home_sections.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_live_slot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('app_shell removes duplicate DisconnectedBanner on task tab', () {
    final source = File('lib/bird_companion/app/app_shell.dart').readAsStringSync();
    expect(source, isNot(contains('DisconnectedBanner(')));
  });

  testWidgets('屏 1 未连接 K7 展台展示手机识鸟入口、最近 2 条历史并触发当页三层帮助抽屉', (tester) async {
    await _setViewport(tester, const Size(393, 844));
    final controller = TaskExperienceController(const DemoTaskExperienceDataSource())
      ..setConnectionState(TaskConnectionState.disconnected);
    addTearDown(controller.dispose);
    var openedHelpCenter = 0;

    await tester.pumpWidget(
      _scaledApp(
        scale: 1.35,
        home: TaskHomePage(
          controller: controller,
          onReconnect: () {},
          onOpenHelpCenter: () => openedHelpCenter++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('task-v5-offline-showcase')), findsOneWidget);
    expect(find.byKey(const Key('task-v5-phone-bird-id')), findsOneWidget);
    expect(find.byKey(const Key('task-v5-recent-history')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 打开未连接专属三层帮助抽屉，验证全屏切换与跳转 /settings/help。
    await tester.tap(find.byKey(const Key('task-help-button')));
    await tester.pumpAndSettle();
    expect(find.text('使用帮助 · 连接设备'), findsOneWidget);
    expect(find.byKey(const Key('task-v5-help-toggle-full')), findsOneWidget);
    expect(find.text('展开全屏'), findsOneWidget);

    await tester.tap(find.byKey(const Key('task-v5-help-toggle-full')));
    await tester.pumpAndSettle();
    expect(find.text('收起半屏'), findsOneWidget);

    final helpList = find.descendant(
      of: find.byKey(const Key('task-v5-help-sheet')),
      matching: find.byType(Scrollable),
    );
    final helpCenterRow = find.byKey(const Key('task-v5-help-open-center'));
    await tester.scrollUntilVisible(helpCenterRow, 200, scrollable: helpList);
    await tester.tap(helpCenterRow);
    await tester.pumpAndSettle();
    expect(openedHelpCenter, 1);
  });

  testWidgets('屏 2 待挑片展示清晰单张主图、原片不变说明与明确双入口，点击挑片优先路由至 /group-review', (tester) async {
    await _setViewport(tester, const Size(393, 844));
    final controller = TaskExperienceController(const DemoTaskExperienceDataSource())
      ..setConnectionState(TaskConnectionState.connected)
      ..replaceRepositoryTasks([
        const TaskSummary(
          id: 'ai-batch-9',
          type: TaskType.aiAnalysis,
          title: '分析照片',
          processed: 120,
          total: 120,
          progressPercent: 100,
          remainingMinutes: null,
          state: TaskRunState.completed,
          sourceBatch: '东滩晨拍',
          sourceBatchId: 'batch-dongtan',
          reviewedCount: 102,
          pendingReviewCount: 18,
        ),
      ]);
    addTearDown(controller.dispose);
    GroupReviewArgs? routedGroupReview;
    PhotoSummary? tappedPreviewPhoto;

    final photos = [
      for (var i = 1; i <= 4; i++)
        PhotoSummary(
          id: 'p-$i',
          filename: 'IMG_000$i.JPG',
          format: 'jpeg',
          preview: PreviewRef(thumbnailUri: Uri.parse('http://127.0.0.1/thumb/$i.jpg')),
          analysisState: AnalysisState.completed,
          userSpecies: i == 1 ? '白鹭' : '普通翠鸟',
          speciesSource: 'human',
        ),
    ];

    await tester.pumpWidget(
      _scaledApp(
        scale: 1.35,
        home: TaskHomePage(
          controller: controller,
          defaultTargetStorage: const DefaultTargetStorage(
            mediaId: 'dst-t7',
            label: '三星 T7',
            online: true,
            availableBytes: 1280 * 1024 * 1024 * 1024,
          ),
          previewPhotos: photos,
          onOpenGroupReview: (args) => routedGroupReview = args,
          onOpenPreviewPhoto: (photo) => tappedPreviewPhoto = photo,
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('task-v5-telemetry-strip')), findsOneWidget);
    expect(find.textContaining('三星 T7'), findsWidgets);
    expect(find.byKey(const Key('task-v5-photo-mosaic')), findsOneWidget);
    expect(find.text('东滩晨拍'), findsOneWidget);
    expect(find.text('共 120 张照片'), findsOneWidget);
    expect(find.byKey(const Key('task-v5-review-safety-note')), findsOneWidget);
    expect(find.text('分组挑选 18 张待定照片'), findsOneWidget);
    expect(find.text('点图预览'), findsOneWidget);
    expect(find.text('拿不准'), findsNothing);
    expect(find.text('查看记录'), findsOneWidget);
    expect(find.text('有待重试任务'), findsNothing);
    expect(tester.takeException(), isNull);

    // 点清晰单张主图直达暗室预览；左右滑动叠层卡片可切换下一张。
    expect(find.byKey(const Key('task-v5-deck-indicator')), findsOneWidget);
    expect(find.text('白鹭 · 1/4'), findsOneWidget);
    await tester.tap(find.byKey(const Key('task-v5-mosaic-tile-p-1')));
    await tester.pump();
    expect(tappedPreviewPhoto?.id, 'p-1');

    await tester.fling(find.byKey(const Key('task-v5-mosaic-tile-p-1')), const Offset(-260, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('普通翠鸟 · 2/4'), findsOneWidget);
    await tester.tap(find.byKey(const Key('task-v5-mosaic-tile-p-2')));
    await tester.pump();
    expect(tappedPreviewPhoto?.id, 'p-2');

    final reviewBtn = find.byKey(const Key('task-need-ai-batch-9'));
    await tester.ensureVisible(reviewBtn);
    await tester.tap(reviewBtn);
    await tester.pump();
    expect(routedGroupReview?.batchId, 'batch-dongtan');
  });

  testWidgets('屏 2 存在部分失败的复制任务时，任务首页收敛至「以前的任务 -> 有待重试任务」并在记录页按状态区分', (tester) async {
    await _setViewport(tester, const Size(393, 844));
    final controller = TaskExperienceController(const DemoTaskExperienceDataSource())
      ..setConnectionState(TaskConnectionState.connected)
      ..replaceRepositoryTasks([
        const TaskSummary(
          id: 'ai-batch-9',
          type: TaskType.aiAnalysis,
          title: '分析照片',
          processed: 60,
          total: 60,
          progressPercent: 100,
          remainingMinutes: null,
          state: TaskRunState.completed,
          sourceBatch: '崇明东滩',
          sourceBatchId: 'batch-dongtan',
          reviewedCount: 27,
          pendingReviewCount: 33,
        ),
        const TaskSummary(
          id: 'copy-partial-1',
          type: TaskType.copy,
          title: '复制照片',
          processed: 19,
          total: 22,
          progressPercent: 100,
          remainingMinutes: null,
          state: TaskRunState.completed,
          failedCount: 1,
          failureReason: 'DSC05021.ARW 未通过校验',
        ),
      ]);
    addTearDown(controller.dispose);
    String? openedTaskId;

    await tester.pumpWidget(
      _scaledApp(
        scale: 1.35,
        home: TaskHomePage(
          controller: controller,
          onOpenTask: (id) => openedTaskId = id,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 首页保持整洁：不平铺冗余「待重试任务」区块，在「以前的任务」行以红色感叹号提示。
    expect(find.byKey(const Key('task-home-pending-retry-section')), findsNothing);
    final historyLink = find.byKey(const Key('task-history-entry-link'));
    await tester.ensureVisible(historyLink);
    expect(find.text('有待重试任务'), findsOneWidget);
    expect(find.text('查看记录'), findsNothing);
    expect(find.byIcon(Icons.error_rounded), findsOneWidget);

    // 进入「以前的任务」后顶部按全部/待重试/已完成区分状态，待重试置顶可直达。
    await tester.tap(historyLink);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('task-history-v4b-page')), findsOneWidget);
    expect(find.byKey(const Key('task-history-all')), findsOneWidget);
    expect(find.byKey(const Key('task-history-problems')), findsOneWidget);
    expect(find.byKey(const Key('task-history-completed')), findsOneWidget);
    expect(find.text('1 个待重试'), findsOneWidget);

    await tester.tap(find.byKey(const Key('task-history-problems')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('task-record-copy-partial-1')));
    await tester.pump();
    expect(openedTaskId, 'copy-partial-1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('屏 2 后台复制进行中时原照片槽位替换为实时进度简卡且下方仍可继续挑片', (tester) async {
    await _setViewport(tester, const Size(393, 844));
    final controller = TaskExperienceController(const DemoTaskExperienceDataSource())
      ..setConnectionState(TaskConnectionState.connected)
      ..replaceRepositoryTasks([
        const TaskSummary(
          id: 'ai-batch-9',
          type: TaskType.aiAnalysis,
          title: '分析照片',
          processed: 120,
          total: 120,
          progressPercent: 100,
          remainingMinutes: null,
          state: TaskRunState.completed,
          sourceBatch: '东滩晨拍',
          sourceBatchId: 'batch-dongtan',
          reviewedCount: 102,
          pendingReviewCount: 18,
        ),
      ]);
    addTearDown(controller.dispose);
    var tappedLiveCard = 0;
    GroupReviewArgs? routedGroupReview;

    await tester.pumpWidget(
      _scaledApp(
        scale: 1.0,
        home: TaskHomePage(
          controller: controller,
          onOpenGroupReview: (args) => routedGroupReview = args,
          liveSlotBuilder: (_, _) => TaskV5LiveTaskCard(
            title: '正在存进 U 盘 Ee',
            statusLabel: '复制中',
            progressText: '12 / 21 个文件',
            percentLabel: '57%',
            ratio: 12 / 21,
            subtitle: '预计还剩 8 秒 · 存完前先别拔卡，下方可继续挑片',
            onTap: () => tappedLiveCard++,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('task-v5-live-task-slot')), findsOneWidget);
    expect(find.byKey(const Key('task-v5-photo-mosaic')), findsNothing);
    expect(find.text('12 / 21 个文件'), findsOneWidget);
    expect(find.text('57%'), findsOneWidget);

    await tester.tap(find.byKey(const Key('task-v5-live-task-slot')));
    await tester.pump();
    expect(tappedLiveCard, 1);

    // 后台在复制时，下方挑片入口仍然正常可用。
    await tester.tap(find.byKey(const Key('task-need-ai-batch-9')));
    await tester.pump();
    expect(routedGroupReview?.batchId, 'batch-dongtan');
    expect(tester.takeException(), isNull);
  });

  test('computeBirdFocusAlignment 按检测框聚焦鸟头与上半躯干', () {
    const portraitPhoto = PhotoSummary(
      id: 'p-sandpiper',
      filename: 'sandpiper.png',
      format: 'png',
      preview: PreviewRef(width: 1024, height: 1792),
      analysisState: AnalysisState.completed,
    );
    final align = computeBirdFocusAlignment(
      photo: portraitPhoto,
      cardAspectRatio: 1.78,
      focusBox: const SubjectBox(x: 0.31, y: 0.18, width: 0.42, height: 0.58),
    );
    // 检测框上半区 y=0.383 应明显偏向图片上方（ay < -0.25），避免居中裁掉鸟头。
    expect(align.x, 0);
    expect(align.y, lessThan(-0.25));
    expect(align.y, greaterThan(-0.6));
  });

  test('CopyJobStats 归一化比例（0.0-1.0）换算百分比应为 95% 而非 1%', () {
    final stats = CopyJobStats.fromJson(const {
      'total_files': 19,
      'copied_files': 18,
      'progress_percent': 18 / 19,
    });
    final ratio = stats.effectiveProgressPercent!;
    expect(ratio, closeTo(0.947, 0.002));
    expect('${(ratio * 100).round().clamp(0, 100)}%', '95%');
  });

  testWidgets('存盘最终确认页展示三账分离，首行切换复制策略触发实时重算回调', (tester) async {
    await _setViewport(tester, const Size(393, 844));
    PairPolicy? switchedPolicy;

    const target = StorageDeviceSummary(
      mediaId: 'dst-t7',
      displayName: '三星 T7',
      kind: 'external_ssd',
      kindConfidence: 'high',
      detail: '2 TB · EXFAT',
      capacityBytes: 2000 * 1024 * 1024 * 1024,
      freeBytes: 1200 * 1024 * 1024 * 1024,
      filesystem: 'exfat',
      label: '三星 T7',
      roleState: 'available',
      canBeSource: false,
      canBeTarget: true,
      targetBlockReasons: [],
      identityConfidence: 'stable_uuid',
    );
    const source = StorageDeviceSummary(
      mediaId: 'src-sd',
      displayName: '相机卡',
      kind: 'memory_card',
      kindConfidence: 'high',
      detail: '128 GB · EXFAT',
      capacityBytes: 128 * 1024 * 1024 * 1024,
      freeBytes: 64 * 1024 * 1024 * 1024,
      filesystem: 'exfat',
      label: 'SD',
      roleState: 'available',
      canBeSource: true,
      canBeTarget: false,
      targetBlockReasons: ['当前任务源设备'],
      identityConfidence: 'stable_uuid',
    );
    final preview = CopyPreview(
      previewToken: 'tok-v5-1',
      expiresAt: DateTime.now().add(const Duration(minutes: 2)),
      source: source,
      target: target,
      logicalPhotoCount: 156,
      actualFileCount: 306,
      skippedFileCount: 6,
      totalBytes: 15 * 1024 * 1024 * 1024,
      rawCount: 153,
      jpegCount: 153,
      videoCount: 0,
      companionCount: 0,
      estimatedDateDirectories: 1,
      conflictCount: 6,
      targetFreeBytes: 1200 * 1024 * 1024 * 1024,
      safetyReserveBytes: 64 * 1024 * 1024,
    );

    final state = CopyConfigState(
      scope: CopyScope.recognizedAssets,
      batchId: 'batch-dongtan',
      sourceMediaId: source.mediaId,
      targetMediaId: target.mediaId,
      pairPolicy: PairPolicy.both,
      conflictStrategy: ConflictStrategy.skip,
      loadingDevices: false,
      devices: const [source, target],
      preview: preview,
    );

    await tester.pumpWidget(
      _scaledApp(
        scale: 1.35,
        home: CopyFinalConfirmationStep(
          state: state,
          onBack: () {},
          onRefreshPreview: () {},
          onSubmit: () {},
          onPairPolicyChanged: (policy) => switchedPolicy = policy,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('copy-confirm-pair-policy-row')), findsOneWidget);
    expect(find.byKey(const Key('copy-confirm-ledger-photos')), findsOneWidget);
    expect(find.text('156 张'), findsOneWidget);
    expect(find.text('312 个文件'), findsOneWidget);
    expect(find.textContaining('306 个文件'), findsWidgets);
    expect(find.textContaining('跳过 6 个重名文件'), findsWidgets);
    expect(tester.takeException(), isNull);

    // 点首行「更改」切到仅 JPEG。
    await tester.tap(find.text('更改'));
    await tester.pumpAndSettle();
    expect(find.text('会记住你的选择；相机卡里的原片和成片都不会被删除'), findsOneWidget);
    await tester.tap(find.byKey(const Key('copy-v4b-pair-option-jpegOnly')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('copy-v4b-pair-confirm')));
    await tester.pumpAndSettle();
    expect(switchedPolicy, PairPolicy.jpegOnly);
  });

  testWidgets('三层帮助抽屉按 connected 上下文展示对应说明并可展开第三层', (tester) async {
    await _setViewport(tester, const Size(393, 844));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTaskV5HelpSheet(context, helpContext: TaskV5HelpContext.connected),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('使用帮助 · 挑片与备份'), findsOneWidget);
    await tester.tap(find.byKey(const Key('task-v5-help-toggle-full')));
    await tester.pumpAndSettle();
    final tier3 = find.byKey(const Key('task-v5-help-tier3'));
    expect(tier3, findsOneWidget);
    await tester.tap(tier3);
    await tester.pumpAndSettle();
    expect(find.textContaining('跳过不覆盖'), findsWidgets);
  });
}

Widget _scaledApp({required Widget home, double scale = 1.0}) => MaterialApp(
  theme: AppTheme.light(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

Future<void> _setViewport(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}
