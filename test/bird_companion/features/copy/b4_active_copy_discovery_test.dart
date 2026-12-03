import 'package:aves/bird_companion/features/copy/data/active_copy_job_store.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_repository.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_job_recovery.dart';
import 'package:aves/bird_companion/features/copy/presentation/widgets/active_copy_jobs_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('旧版盒子没有活动筛选时，恢复过程明确标记自动发现不完整', () async {
    final store = ActiveCopyJobStore.memory();
    addTearDown(store.dispose);
    final repository = _LegacyActiveRepository();
    final traces = <Map<String, Object?>>[];
    final recovery = CopyJobRecovery(
      repository: repository,
      store: store,
      currentDeviceId: () => 'box-a',
      isConnected: () => true,
      sessionChanges: const Stream<void>.empty(),
      refreshes: const Stream<void>.empty(),
      trace: traces.add,
    );
    addTearDown(recovery.dispose);

    expect(recovery.activeFilterUnsupported, isFalse);
    await recovery.recover();
    expect(recovery.activeFilterUnsupported, isTrue);
    final scan = traces.singleWhere((event) => event['event'] == 'copy_active_scan');
    expect(scan['active_job_supported'], isFalse);
    expect(scan['scanned_pages'], 1);
    expect(scan['active_job_count'], 0);
    expect(scan['device_id'], 'box-a');
  });

  testWidgets('旧版盒子提示更早的任务要去复制记录里翻', (tester) async {
    final store = ActiveCopyJobStore.memory();
    addTearDown(store.dispose);
    await store.remember('box-a', 'job-old', CopyJobState.completed);
    final recovery = CopyJobRecovery(
      repository: _LegacyActiveRepository(),
      store: store,
      currentDeviceId: () => 'box-a',
      isConnected: () => true,
      sessionChanges: const Stream<void>.empty(),
      refreshes: const Stream<void>.empty(),
    );
    addTearDown(recovery.dispose);
    await recovery.recover();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ActiveCopyJobsBanner(recovery: recovery)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('active-copy-jobs-banner')), findsOneWidget);
    expect(find.byKey(const Key('active-copy-jobs-legacy-hint')), findsOneWidget);
    expect(find.textContaining('更早的请到「复制任务记录」里翻'), findsOneWidget);
  });
}

class _LegacyActiveRepository implements CopyJobRepository, ActiveCopyJobQuery {
  @override
  Future<CopyJobPage> listActiveJobs({String? cursor}) async => const CopyJobPage(items: [], hasMore: false, activeFilterSupported: false);

  @override
  Future<CopyJobPage> listJobs({String? cursor}) async => const CopyJobPage(items: [], hasMore: false);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
