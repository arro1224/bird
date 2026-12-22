import 'dart:convert';
import 'dart:io';

import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_repository.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/pages/copy_job_detail_page.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/copy_v4b_api_helpers.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/production_task_experience_data_source.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_home_v4b_stage.dart';
import 'package:aves/bird_companion/simulation/mock_box_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('V4B B1–B3 helpers', () {
    test('describeV4bSafeRemoveError handles 409 partial failure and 503 safely', () {
      const partialConflict = ApiException(
        statusCode: 409,
        code: 'COPY_SAFE_REMOVE_BUSY',
        message: 'busy',
        details: {
          'blocked_role': 'target',
          'devices': {
            'source': {'state': 'unmounted'},
            'target': {'state': 'busy'},
          },
        },
      );
      expect(describeV4bSafeRemoveError(partialConflict), contains('相机卡已安全断开'));
      expect(describeV4bSafeRemoveError(partialConflict), contains('外置硬盘正被占用'));

      const unavailable = ApiException(statusCode: 503, code: 'STORAGE_UNAVAILABLE', message: 'down');
      expect(describeV4bSafeRemoveError(unavailable), contains('先别拔卡'));
    });

    test('describeV4bHideHistoryError distinguishes 409 running from 404 gone', () {
      final running = describeV4bHideHistoryError(const ApiException(statusCode: 409, code: 'BUSY', message: 'running'));
      expect(running.alreadyGone, isFalse);
      expect(running.message, contains('运行中'));

      final gone = describeV4bHideHistoryError(const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'missing'));
      expect(gone.alreadyGone, isTrue);
    });
  });

  group('V4B TaskHomeV4bStage B1 & B2 wiring', () {
    testWidgets('B2 renders default target storage label and available bytes without fabricating unknown capacity', (tester) async {
      final controller = TaskExperienceController(const ProductionTaskExperienceDataSource())
        ..setConnectionState(TaskConnectionState.connected)
        ..replaceRepositoryTasks(const []);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TaskHomeV4bStage(
                controller: controller,
                defaultTargetStorage: const DefaultTargetStorage(
                  mediaId: 'media-1',
                  label: '三星 T7',
                  online: true,
                  availableBytes: 1280 * 1024 * 1024 * 1024,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('task-v4b-idle-storage-note')), findsOneWidget);
      expect(find.textContaining('三星 T7'), findsWidgets);
      expect(find.textContaining('TB'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TaskHomeV4bStage(
                controller: controller,
                defaultTargetStorage: const DefaultTargetStorage(
                  mediaId: 'media-1',
                  label: '三星 T7',
                  online: true,
                  availableBytes: null,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('三星 T7'), findsWidgets);
      expect(find.textContaining('0 MB'), findsNothing);
    });

    testWidgets('B1 safe remove stays on allSaved on 409 and transitions to safeEjected on confirmed 200', (tester) async {
      const completedCopy = TaskSummary(
        id: 'copy-job-88',
        type: TaskType.copy,
        title: '存盘',
        processed: 42,
        total: 42,
        progressPercent: 100,
        remainingMinutes: null,
        state: TaskRunState.completed,
        sourceBatch: '翠鸟批次',
      );
      final controller = TaskExperienceController(const ProductionTaskExperienceDataSource())
        ..setConnectionState(TaskConnectionState.connected)
        ..replaceRepositoryTasks([completedCopy]);
      addTearDown(controller.dispose);

      var shouldFail = true;
      Future<CopySafeRemoval> safeRemove(String id) async {
        expect(id, 'copy-job-88');
        if (shouldFail) {
          throw const ApiException(
            statusCode: 409,
            code: 'BUSY',
            message: 'target busy',
            details: {'blocked_role': 'target'},
          );
        }
        return _confirmedSafeRemoval(id);
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TaskHomeV4bStage(
                controller: controller,
                onSafeRemoveCompletedJob: safeRemove,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('task-v4b-safe-eject')));
      await tester.pumpAndSettle();
      // 409 失败时绝不能切入「已安全断开」。
      expect(find.textContaining('可以拔出'), findsNothing);
      expect(find.textContaining('外置硬盘'), findsWidgets);

      shouldFail = false;
      await tester.tap(find.byKey(const Key('task-v4b-safe-eject')));
      await tester.pumpAndSettle();
      expect(find.textContaining('可以拔出'), findsOneWidget);
    });
  });

  group('V4B CopyJobDetailPage B1 & B3 wiring', () {
    testWidgets('B3 displays terminal ledger fields, B1 handles 409 then 200, and delete history confirms before calling DELETE', (tester) async {
      final repo = _FakeV4bCopyRepo(
        detail: const CopyJobDetail(
          copyJobId: 'copy-b3-1',
          state: CopyJobState.completed,
          stateVersion: 3,
          eventSeq: 2,
          scopeWire: 'recognized_assets',
          allowedActions: [],
          skippedDuplicateCount: 4,
          targetDeviceLabel: '三星 T7',
          targetFolderPath: 'BirdPhotos/2026-12-11',
          estimatedCopyBytes: 2 * 1024 * 1024 * 1024,
          stats: CopyJobStats(
            totalFiles: 20,
            copiedFiles: 16,
            skippedFiles: 4,
            failedFiles: 0,
            notApplicableFiles: 0,
            totalBytes: 2 * 1024 * 1024 * 1024,
            copiedBytes: 2 * 1024 * 1024 * 1024,
          ),
        ),
      );
      var poppedWithRefresh = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                final result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => CopyJobDetailPage(
                      copyJobId: 'copy-b3-1',
                      repository: repo,
                      canRead: () => true,
                    ),
                  ),
                );
                poppedWithRefresh = result == true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // B3 主区账本与首屏三栏结果直接可见，不需要展开「查看详细记录」。
      expect(find.byKey(const Key('copy-job-v5-result-summary')), findsOneWidget);
      expect(find.byKey(const Key('copy-job-v4b-ledger-target')), findsOneWidget);
      expect(find.text('三星 T7'), findsOneWidget);
      expect(find.text('BirdPhotos/2026-12-11'), findsOneWidget);
      expect(find.text('4 个文件'), findsOneWidget);
      expect(find.text('2.0 GB'), findsOneWidget);

      // B1 409 不切到已安全断开；随后 200 才切并提示可拔出具体盘名。
      repo.failSafeRemove = true;
      await tester.tap(find.byKey(const Key('copy-job-v4b-safe-eject')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('copy-job-v4b-safe-ejected')), findsNothing);
      expect(find.byKey(const Key('copy-job-v4b-safe-eject-error')), findsOneWidget);

      repo.failSafeRemove = false;
      await tester.tap(find.byKey(const Key('copy-job-v4b-safe-eject')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('copy-job-v4b-safe-ejected')), findsOneWidget);
      expect(find.text('可以拔出 三星 T7'), findsWidgets);

      // B3 终态删除记录已收进右上角「更多操作」：先开菜单、二次确认后调用 hideCopyHistory 并 pop(true)。
      await tester.tap(find.byKey(const Key('copy-job-v4b-more-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('copy-job-v4b-delete-history')));
      await tester.pumpAndSettle();
      expect(find.text('删掉这条记录？'), findsOneWidget);
      expect(repo.hiddenIds, isEmpty);

      await tester.tap(find.byKey(const Key('copy-job-v4b-delete-history-confirm')));
      await tester.pumpAndSettle();
      expect(repo.hiddenIds, ['copy-b3-1']);
      expect(poppedWithRefresh, isTrue);
    });

    testWidgets('partial failure surfaces 18/3/1 outcome summary and failing filename on first screen', (tester) async {
      final repo = _FakeV4bCopyRepo(
        detail: const CopyJobDetail(
          copyJobId: 'copy-partial-1',
          state: CopyJobState.completedWithErrors,
          stateVersion: 4,
          eventSeq: 6,
          scopeWire: 'recognized_assets',
          allowedActions: [CopyAllowedAction.retryFailed],
          skippedDuplicateCount: 3,
          targetDeviceLabel: 'U 盘 Ee',
          estimatedCopyBytes: 456 * 1024 * 1024,
          stats: CopyJobStats(
            totalFiles: 22,
            copiedFiles: 18,
            skippedFiles: 3,
            failedFiles: 1,
            notApplicableFiles: 0,
            totalBytes: 456 * 1024 * 1024,
            copiedBytes: 432 * 1024 * 1024,
          ),
        ),
        failedItems: const [
          CopyJobItem(
            copyItemId: 'item-fail-1',
            sourceRelativePath: 'DCIM/DSC05021.ARW',
            targetFilename: 'DSC05021.ARW',
            state: CopyItemState.failed,
            errorCode: 'COPY_HASH_MISMATCH',
            errorMessage: '校验失败',
          ),
        ],
        reportOverride: const CopyReport(
          copyJobId: 'copy-partial-1',
          actualFileCount: 22,
          copiedFiles: 18,
          skippedFiles: 3,
          failedFiles: 1,
          skippedDuplicateCount: 3,
          targetDeviceLabel: 'U 盘 Ee',
          estimatedCopyBytes: 456 * 1024 * 1024,
        ),
      );
      await tester.binding.setSurfaceSize(const Size(393, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: CopyJobDetailPage(
            copyJobId: 'copy-partial-1',
            repository: repo,
            canRead: () => true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('copy-job-v5-result-summary')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('copy-summary-copied'))).data, '18');
      expect(tester.widget<Text>(find.byKey(const Key('copy-summary-skipped'))).data, '3');
      expect(tester.widget<Text>(find.byKey(const Key('copy-summary-third'))).data, '1');
      expect(find.text('校验失败'), findsOneWidget);
      expect(find.text('DSC05021.ARW 未通过校验'), findsOneWidget);
      expect(find.text('只重试这 1 个文件'), findsOneWidget);
      expect(find.text('稍后处理，返回任务页'), findsOneWidget);
      expect(find.textContaining('盒子没说明具体原因'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('MockBoxServer B1–B3 HTTP routes', () {
    test('default-target, safe-remove, detail/report B3 fields, and DELETE hide work end to end', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);
      var clock = DateTime.now().toUtc();
      final server = MockBoxServer(logRequests: false, clock: () => clock);
      final baseUri = await server.start();
      addTearDown(server.close);
      final http = HttpClient();
      addTearDown(http.close);
      var reqSeq = 0;

      Future<(int, String)> req(String method, String path, {Map<String, dynamic>? body}) async {
        final request = await http.openUrl(method, baseUri.resolve(path));
        if (method == 'POST') {
          request.headers.set('X-Idempotency-Key', 'test-idem-${++reqSeq}');
        }
        if (body != null) {
          request.headers.contentType = ContentType.json;
          request.write(jsonEncode(body));
        }
        final response = await request.close();
        final text = await utf8.decodeStream(response);
        return (response.statusCode, text);
      }

      // B2 GET /api/v1/storage/default-target
      final (statusB2, bodyB2) = await req('GET', '/api/v1/storage/default-target');
      expect(statusB2, 200);
      final jsonB2 = (jsonDecode(bodyB2) as Map<String, dynamic>)['data'] as Map<String, dynamic>;
      final target = DefaultTargetStorage.fromJson(jsonB2['default_target_storage'] as Map<String, dynamic>);
      expect(target.online, isTrue);
      expect(target.availableBytes, greaterThan(0));

      // 创建 copy job
      final (previewStatus, previewBody) = await req('POST', '/api/v1/copy-jobs/preview', body: {
        'scope': 'batch_all_assets',
        'batch_id': 'batch-mock-001',
        'source_media_id': 'media_2d6dee77bb5ecc73e3d34787',
        'target_media_id': 'media_7f9a76e6c97690b61aedf6fd',
        'pair_policy': 'raw_only',
        'conflict_strategy': 'skip',
      });
      expect(previewStatus, 200);
      final previewToken = ((jsonDecode(previewBody) as Map<String, dynamic>)['data'] as Map<String, dynamic>)['preview_token'] as String;

      final (createStatus, createBody) = await req('POST', '/api/v1/copy-jobs', body: {
        'scope': 'batch_all_assets',
        'batch_id': 'batch-mock-001',
        'source_media_id': 'media_2d6dee77bb5ecc73e3d34787',
        'target_media_id': 'media_7f9a76e6c97690b61aedf6fd',
        'pair_policy': 'raw_only',
        'conflict_strategy': 'skip',
        'preview_token': previewToken,
      });
      expect(createStatus, anyOf(200, 201, 202));
      final jobId = ((jsonDecode(createBody) as Map<String, dynamic>)['data'] as Map<String, dynamic>)['copy_job_id'] as String;

      // 运行/排队中 DELETE 返回 409，safe-remove 返回 409
      final (delRunningStatus, _) = await req('DELETE', '/api/v1/copy-jobs/$jobId');
      expect(delRunningStatus, 409);
      final (safeRunningStatus, _) = await req('POST', '/api/v1/copy-jobs/$jobId/safe-remove');
      expect(safeRunningStatus, 409);

      // 详情包含 B3 新字段
      final (detailStatus, detailBody) = await req('GET', '/api/v1/copy-jobs/$jobId');
      expect(detailStatus, 200);
      final detailData = (jsonDecode(detailBody) as Map<String, dynamic>)['data'] as Map<String, dynamic>;
      final detail = CopyJobDetail.fromJson(detailData);
      expect(detail.targetDeviceLabel, isNotNull);
      expect(detail.targetFolderPath, isNotNull);
      expect(detail.skippedDuplicateCount, isNotNull);
      expect(detail.estimatedCopyBytes, isNotNull);

      // 推进时间至终态：safe-remove 返回 200 且通过 CopySafeRemoval 严格校验；DELETE 返回 204 并从列表隐藏
      clock = clock.add(const Duration(minutes: 10));
      final (safeDoneStatus, safeDoneBody) = await req('POST', '/api/v1/copy-jobs/$jobId/safe-remove');
      expect(safeDoneStatus, 200);
      final safeData = (jsonDecode(safeDoneBody) as Map<String, dynamic>)['data'] as Map<String, dynamic>;
      final removal = CopySafeRemoval.fromJson(safeData, expectedCopyJobId: jobId);
      expect(removal.safeToRemove, isTrue);

      final (delDoneStatus, _) = await req('DELETE', '/api/v1/copy-jobs/$jobId');
      expect(delDoneStatus, 204);
      final (listStatus, listBody) = await req('GET', '/api/v1/copy-jobs');
      expect(listStatus, 200);
      final items = ((jsonDecode(listBody) as Map<String, dynamic>)['data'] as Map<String, dynamic>)['items'] as List;
      expect(items.where((e) => (e as Map)['copy_job_id'] == jobId), isEmpty);
    });
  });
}

CopySafeRemoval _confirmedSafeRemoval(String copyJobId) {
  final keepUntil = DateTime.now().toUtc().add(const Duration(seconds: 60)).toIso8601String();
  return CopySafeRemoval.fromJson({
    'copy_job_id': copyJobId,
    'safe_to_remove': true,
    'devices': {
      'source': {'media_id': 'src-1', 'state': 'unmounted', 'safe_to_remove': true, 'keep_until': keepUntil},
      'target': {'media_id': 'dst-1', 'state': 'unmounted', 'safe_to_remove': true, 'keep_until': keepUntil},
    },
  }, expectedCopyJobId: copyJobId);
}

class _FakeV4bCopyRepo implements CopyJobRepository, CopyV4bExtensionRepository {
  _FakeV4bCopyRepo({
    required this.detail,
    this.failedItems = const [],
    this.reportOverride,
  });

  final CopyJobDetail detail;
  final List<CopyJobItem> failedItems;
  final CopyReport? reportOverride;
  bool failSafeRemove = false;
  final List<String> hiddenIds = [];

  @override
  Future<CopyCapabilities> capabilities() async => const CopyCapabilities(
    revision: '1.0-rc3',
    copyReady: true,
    supportedScopes: [CopyScope.recognizedAssets],
    recognitionPolicyVersion: 'v1',
  );

  @override
  Future<CopyJobPage> listJobs({String? cursor}) async => const CopyJobPage(items: [], hasMore: false);

  @override
  Future<CopyJobDetail> getJob(String copyJobId) async => detail;

  @override
  Future<CopyJobItemPage> jobItems(String copyJobId, {String? state, String? cursor}) async => CopyJobItemPage(
    items: state == 'failed' ? failedItems : failedItems,
    hasMore: false,
  );

  @override
  Future<CopyJobEventPage> jobEvents(String copyJobId, {int? afterSeq}) async => const CopyJobEventPage(events: [], hasMore: false);

  @override
  Future<CopyReport> jobReport(String copyJobId) async =>
      reportOverride ??
      CopyReport(
        copyJobId: copyJobId,
        actualFileCount: 20,
        copiedFiles: 16,
        skippedFiles: 4,
        failedFiles: 0,
        skippedDuplicateCount: 4,
        targetDeviceLabel: '三星 T7',
        targetFolderPath: 'BirdPhotos/2026-12-11',
        estimatedCopyBytes: 2 * 1024 * 1024 * 1024,
      );

  @override
  Future<CopyJobDetail?> jobAction(String copyJobId, String actionWire, {required int expectedStateVersion}) async => detail;

  @override
  Future<CopyJobItemPage> previewItems(String previewId, {String? cursor}) async => const CopyJobItemPage(items: [], hasMore: false);

  @override
  Future<SafeRemoveResult> safeRemoveDevice(String mediaId, {required String role, String? expectedCopyJobId}) async =>
      const SafeRemoveResult(safeToRemove: true);

  @override
  Future<DefaultTargetStorage?> defaultTargetStorage() async => const DefaultTargetStorage(
    mediaId: 'dst-1',
    label: '三星 T7',
    online: true,
    availableBytes: 500 * 1024 * 1024 * 1024,
  );

  @override
  Future<CopySafeRemoval> safeRemoveCompletedJob(String copyJobId) async {
    if (failSafeRemove) {
      throw const ApiException(
        statusCode: 409,
        code: 'COPY_SAFE_REMOVE_BUSY',
        message: 'busy',
        details: {'blocked_role': 'target'},
      );
    }
    return _confirmedSafeRemoval(copyJobId);
  }

  @override
  Future<void> hideCopyHistory(String copyJobId) async {
    hiddenIds.add(copyJobId);
  }
}
