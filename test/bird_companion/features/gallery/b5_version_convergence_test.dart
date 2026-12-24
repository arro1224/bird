import 'dart:async';
import 'dart:convert';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDataChangeBus bus;
  late SessionRefreshCoordinator reconnect;
  late _Repo repo;
  late GalleryCubit cubit;
  var device = 'box-a';
  setUp(() {
    device = 'box-a';
    bus = AppDataChangeBus();
    reconnect = SessionRefreshCoordinator();
    repo = _Repo();
    cubit = GalleryCubit(repo, 'trip', reconnect, bus, null, null, () => device);
  });
  tearDown(() async {
    await cubit.close();
    repo.release();
    await bus.dispose();
    await reconnect.dispose();
  });
  void changed(int version, {String project = 'trip', String owner = 'box-a'}) => bus.publishChange(ProjectFilesChanged(deviceId: owner, projectId: project, version: version));
  Future<void> initial(int version, {String? next}) async {
    final work = cubit.refresh();
    await repo.waitFor(1);
    repo.reads[0].done.complete(page(version, 'initial', next: next));
    await work;
  }

  test('silent refresh ignores progress and restores a multi-page window before publishing', () async {
    await initial(1, next: 'p2');
    final more = cubit.loadMore();
    repo.reads[1].done.complete(page(1, 'second'));
    await more;
    final observed = <GalleryState>[];
    final subscription = cubit.stream.listen(observed.add);
    addTearDown(subscription.cancel);
    bus.publishChange(const RecognitionFactsChanged(deviceId: 'box-a', projectId: 'trip', fileIds: {'new'}));
    await repo.waitFor(3);
    repo.progress?.call(PhotoQueryProgress(scannedCount: 1, matchedCount: 1, previewItems: page(2, 'new').items));
    repo.reads[2].done.complete(page(2, 'new', next: 'next'));
    await repo.waitFor(4);
    expect(repo.reads.last.query.cursor, 'next');
    expect(cubit.state.items.map((e) => e.id), ['initial', 'second']);
    repo.reads[3].done.complete(PhotoPage(items: [...page(2, 'initial').items, ...page(2, 'second').items], hasMore: false, projectVersion: 2));
    await until(() => cubit.state.items.length == 3);
    expect(cubit.state.items.map((e) => e.id), ['initial', 'second', 'new']);
    expect(observed.every((s) => s.items.length >= 2 && s.resultComplete && !s.loading && !s.filtering), isTrue);
  });

  test('partial fallback is retryable without shrinking the previous window', () async {
    await initial(1);
    reconnect.requestRefresh();
    await repo.waitFor(2);
    repo.reads.last.done.complete(const PhotoPage(items: [], hasMore: false, resultComplete: false, cacheScope: PhotoCacheScope.partial, fromCache: true, projectVersion: 1));
    await until(() => !cubit.state.resultComplete);
    expect(cubit.state.items.single.id, 'initial');
    expect(cubit.state.refreshPending, isFalse);
    final retry = cubit.refresh(force: true);
    repo.reads.last.done.complete(page(2, 'recovered'));
    await retry;
    expect(cubit.state.items.single.id, 'recovered');
    expect(cubit.state.resultComplete, isTrue);
  });

  test('B5 event before first snapshot releases ownership and performs a fresh follow-up', () async {
    final states = <GalleryState>[];
    final sub = cubit.stream.listen(states.add);
    addTearDown(sub.cancel);
    final first = cubit.refresh(query: const PhotoQuery(keepState: 'keep'));
    await repo.waitFor(1);
    changed(2);
    await Future<void>.delayed(Duration.zero);
    repo.reads[0].done.complete(page(1, 'obsolete'));
    await first;
    await repo.waitFor(2);
    expect(repo.reads[1].fresh, true);
    expect(repo.reads[1].query.keepState, 'keep');
    repo.reads[1].done.complete(page(2, 'current'));
    await until(() => cubit.state.resultComplete && cubit.state.items.firstOrNull?.id == 'current');
    expect(states.any((s) => s.items.any((p) => p.id == 'obsolete')), false);
  });

  test('B5 first route entry restores its exact filter and reads current data even without a retained event', () async {
    final first = cubit.restoreAndRefresh(const PhotoQuery(keepState: 'keep'), restoreSavedView: false);
    await repo.waitFor(1);
    expect(repo.reads.single.fresh, true);
    expect(repo.reads.single.query.keepState, 'keep');
    repo.reads.single.done.complete(page(2, 'initial-current'));
    await first;
    expect(cubit.state.resultComplete, true);
  });

  test('B5 drained notifications retain their version floor until REST catches up', () async {
    await initial(1);
    changed(3);
    await repo.waitFor(2);
    repo.reads[1].done.complete(page(2, 'still-old'));
    await repo.waitFor(3);
    expect(cubit.state.items.single.id, 'initial');
    repo.reads[2].done.complete(page(3, 'newest'));
    await until(() => cubit.state.items.firstOrNull?.id == 'newest' && cubit.state.resultComplete);
  });

  test('B5 a new notification during a follow-up cannot be erased by the drained queue', () async {
    await initial(1);
    changed(2);
    await repo.waitFor(2);
    changed(4);
    changed(3);
    await Future<void>.delayed(Duration.zero);
    repo.reads[1].done.complete(page(2, 'old-follow-up'));
    await repo.waitFor(3);
    repo.reads[2].done.complete(page(4, 'v4'));
    await until(() => cubit.state.resultComplete && cubit.state.items.firstOrNull?.id == 'v4');
    changed(3);
    changed(4);
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(repo.reads, hasLength(3));
  });

  test('B5 a response already covering the event avoids a redundant reread', () async {
    final first = cubit.refresh();
    await repo.waitFor(1);
    changed(2);
    await Future<void>.delayed(Duration.zero);
    repo.reads[0].done.complete(page(2, 'covered'));
    await first;
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(cubit.state.resultComplete, true);
    expect(repo.reads, hasLength(1));
  });

  test('B5 an old same-device version cannot replace a newer displayed snapshot', () async {
    await initial(5);
    final old = cubit.refresh(force: true);
    await repo.waitFor(2);
    repo.reads[1].done.complete(page(4, 'rollback'));
    await old;
    await repo.waitFor(3);
    expect(cubit.state.items.single.id, 'initial');
    repo.reads[2].done.complete(page(5, 'v5'));
    await until(() => cubit.state.items.firstOrNull?.id == 'v5');
  });

  test('B5 a late old query finally cannot clear the newer query token', () async {
    final old = cubit.refresh(query: const PhotoQuery(search: 'old'));
    await repo.waitFor(1);
    final current = cubit.refresh(query: const PhotoQuery(search: 'new'));
    await repo.waitFor(2);
    changed(2);
    await Future<void>.delayed(Duration.zero);
    repo.reads[0].done.complete(page(1, 'old'));
    await old;
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(repo.reads, hasLength(2));
    repo.reads[1].done.complete(page(1, 'new-but-stale'));
    await current;
    await repo.waitFor(3);
    expect(repo.reads[2].query.search, 'new');
    repo.reads[2].done.complete(page(2, 'new-current'));
    await until(() => cubit.state.items.firstOrNull?.id == 'new-current');
  });

  test('B5 a switched device cannot apply late snapshots or retain the previous version floor', () async {
    final old = cubit.refresh();
    await repo.waitFor(1);
    changed(9);
    await Future<void>.delayed(Duration.zero);
    device = 'box-b';
    final current = cubit.refresh();
    await repo.waitFor(2);
    repo.reads[1].done.complete(page(1, 'box-b'));
    await current;
    repo.reads[0].done.complete(page(9, 'box-a'));
    await old;
    changed(10);
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(cubit.state.items.single.id, 'box-b');
    expect(repo.reads, hasLength(2));
  });

  test('B5 foreign projects/devices and invalid versions cannot invalidate this gallery', () async {
    await initial(2);
    changed(3, project: 'other');
    changed(3, owner: 'box-b');
    changed(-1);
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(cubit.state.resultComplete, true);
    expect(repo.reads, hasLength(1));
  });

  test('B5 a changed pagination version restarts the first page without mixing versions', () async {
    await initial(1, next: 'page-2');
    final more = cubit.loadMore();
    await repo.waitFor(2);
    repo.reads[1].done.complete(page(2, 'mixed-second'));
    await more;
    await repo.waitFor(3);
    expect(repo.reads[2].query.cursor, isNull);
    expect(cubit.state.items.any((p) => p.id == 'mixed-second'), false);
    repo.reads[2].done.complete(page(2, 'fresh-first'));
    await until(() => cubit.state.items.firstOrNull?.id == 'fresh-first');
  });

  test('B5 identical pagination versions append normally', () async {
    await initial(2, next: 'page-2');
    final more = cubit.loadMore();
    await repo.waitFor(2);
    repo.reads[1].done.complete(page(2, 'second'));
    await more;
    expect(cubit.state.items.map((p) => p.id), ['initial', 'second']);
  });

  test('B5 continuous stale responses stop automatically and manual refresh can recover', () async {
    final first = cubit.refresh();
    await repo.waitFor(1);
    changed(2);
    await Future<void>.delayed(Duration.zero);
    repo.reads[0].done.complete(page(1, 'old'));
    await first;
    await repo.waitFor(2);
    repo.reads[1].done.complete(page(1, 'old'));
    await repo.waitFor(3);
    repo.reads[2].done.complete(page(1, 'old'));
    await until(() => cubit.state.error is PhotoSnapshotChanged);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(repo.reads, hasLength(3));
    final retry = cubit.refresh(force: true);
    await repo.waitFor(4);
    repo.reads[3].done.complete(page(2, 'recovered'));
    await retry;
    expect(cubit.state.error, isNull);
    expect(cubit.state.resultComplete, true);
  });

  test('B5 invalidation failure keeps a visible retry state and does not spin', () async {
    await initial(1);
    repo.failInvalidation = true;
    changed(2);
    await until(() => cubit.state.error != null);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(repo.reads, hasLength(1));
    repo.failInvalidation = false;
    final retry = cubit.refresh(force: true);
    await repo.waitFor(2);
    repo.reads[1].done.complete(page(2, 'recovered'));
    await retry;
    expect(cubit.state.resultComplete, true);
  });

  test('B5 reconnect after a recently completed read still forces current data', () async {
    await initial(1);
    reconnect.requestRefresh();
    reconnect.requestRefresh();
    await repo.waitFor(2);
    expect(repo.reads[1].fresh, true);
    repo.reads[1].done.complete(page(2, 'after-reconnect'));
    await until(() => cubit.state.items.firstOrNull?.id == 'after-reconnect');
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(repo.reads, hasLength(2));
  });

  test('B5 closing a batch cancels scheduled work and ignores its late response', () async {
    final first = cubit.refresh();
    await repo.waitFor(1);
    changed(2);
    await Future<void>.delayed(Duration.zero);
    await cubit.close();
    repo.reads[0].done.complete(page(1, 'late'));
    await first;
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(repo.reads, hasLength(1));
  });

  test('B5 diagnostics contain query scope and versions without search text; sink failure is harmless', () async {
    final records = <Map<String, dynamic>>[];
    cubit.diagnostic = (record) {
      records.add(record);
      throw StateError('journal unavailable');
    };
    final first = cubit.refresh(query: const PhotoQuery(search: 'private search phrase'));
    await repo.waitFor(1);
    repo.reads[0].done.complete(page(1, 'ok'));
    await first;
    expect(cubit.state.items.single.id, 'ok');
    expect(jsonEncode(records), isNot(contains('private search phrase')));
    expect(records.last['returned_project_version'], 1);
    expect(records.last['request_generation'], isA<int>());
  });
}

PhotoPage page(int? version, String id, {String? next}) => PhotoPage(
  items: [PhotoSummary(id: id, filename: '$id.jpg', format: 'jpg', preview: const PreviewRef(), analysisState: AnalysisState.completed, keepState: 'keep')],
  hasMore: next != null,
  nextCursor: next,
  projectVersion: version,
);

Future<void> until(bool Function() predicate) async {
  for (var i = 0; i < 500; i++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('Gallery did not converge');
}

class _Read {
  _Read(this.query, this.fresh);
  final PhotoQuery query;
  final bool fresh;
  final done = Completer<PhotoPage>();
}

class _Repo implements PhotoRepository, PhotoQueryExecutionRepository, PhotoFreshQueryRepository {
  final reads = <_Read>[];
  bool failInvalidation = false;
  PhotoQueryProgressCallback? progress;
  Future<void> waitFor(int count) => until(() => reads.length >= count);
  Future<PhotoPage> read(PhotoQuery query, bool fresh) {
    final request = _Read(query, fresh);
    reads.add(request);
    return request.done.future;
  }

  void release() {
    for (final read in reads) {
      if (!read.done.isCompleted) read.done.complete(const PhotoPage(items: [], hasMore: false));
    }
  }

  @override
  Future<PhotoPage> page(String batchId, PhotoQuery query) => read(query, false);
  @override
  Future<PhotoPage> pageWithProgress(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken}) => read(query, false);
  @override
  Future<PhotoPage> freshPage(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken}) {
    progress = onProgress;
    return read(query, true);
  }

  @override
  Future<void> invalidateLocalQueries(String batchId, {Iterable<AppDataChange> changes = const []}) async {
    if (failInvalidation) throw StateError('cache unavailable');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
