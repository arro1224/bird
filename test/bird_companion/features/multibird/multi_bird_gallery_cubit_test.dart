import 'dart:async';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_summaries.dart';
import 'package:flutter_test/flutter_test.dart';
import 'mb6_support.dart';

PhotoSummary galleryPhoto(String id, {int? version = 12}) => PhotoSummary(id: id, filename: '$id.jpg', format: 'JPEG', preview: const PreviewRef(), analysisState: AnalysisState.completed, version: version);

void main() {
  late _Photos photos;
  late _Summaries summaries;
  late GalleryCubit gallery;
  late AppDataChangeBus bus;
  var device = 'test-box-a';
  setUp(() {
    device = 'test-box-a';
    photos = _Photos();
    summaries = _Summaries();
    bus = AppDataChangeBus();
    gallery = GalleryCubit(photos, 'test-project', null, bus, null, null, () => device, null, null, null, summaries);
  });
  tearDown(() async {
    await gallery.close();
    await bus.dispose();
  });
  Future<void> load() async {
    await gallery.refresh();
    await pumpEventQueue();
  }

  test('one photo remains one item and N3 cannot change photo counters or query scope', () async {
    gallery.seedReviewCounts(pendingCount: 9, keepCount: 2, discardCount: 3);
    await gallery.refresh(
      query: const PhotoQuery(search: '白鹭', keepState: 'keep'),
    );
    await pumpEventQueue();
    expect(gallery.state.items, hasLength(1));
    expect(gallery.state.birdSummaries['photo']!.candidateCount, 4);
    expect(gallery.state.pendingCount, 9);
    expect(gallery.state.keepCount, 2);
    expect(gallery.state.query.search, '白鹭');
    expect(gallery.state.query.keepState, 'keep');
    expect(summaries.requests.single.versions, {'photo': 12});
  });
  test('large photo pages use sequential chunks of at most sixty unique IDs', () async {
    photos.load = (_) async => PhotoPage(items: [for (var i = 0; i < 125; i++) galleryPhoto('$i')], hasMore: false, projectVersion: 30);
    await load();
    expect(summaries.requests.map((r) => r.versions.length), [60, 60, 5]);
    expect(gallery.state.birdSummaries, hasLength(125));
    expect(gallery.state.items, hasLength(125));
  });
  test('pagination fetches only missing summaries and maintains the same project version', () async {
    photos.load = (q) async => PhotoPage(items: [galleryPhoto(q.cursor == null ? 'first' : 'second')], nextCursor: q.cursor == null ? 'next' : null, hasMore: q.cursor == null, projectVersion: 30);
    await load();
    await gallery.loadMore();
    await pumpEventQueue();
    expect(summaries.requests.map((r) => r.versions.keys.single), ['first', 'second']);
    expect(gallery.state.birdSummaries.keys, ['first', 'second']);
    expect(gallery.state.items, hasLength(2));
  });
  test('late summaries from a prior filter cannot attach to a reused file ID', () async {
    final late = Completer<MultiBirdSummaryResult>();
    summaries.query = (_, _) => late.future;
    await load();
    summaries.query = (v, files) async => _result(files);
    photos.load = (_) async => PhotoPage(items: [galleryPhoto('photo', version: 13)], hasMore: false, projectVersion: 31);
    await gallery.refresh(query: const PhotoQuery(search: 'changed'));
    await pumpEventQueue();
    late.complete(_result({'photo': 12}));
    await pumpEventQueue();
    expect(gallery.state.birdSummaries['photo']!.photoVersion, 13);
    expect(gallery.state.projectVersion, 31);
  });
  test('starting a new list query removes old badges before its response', () async {
    await load();
    final done = Completer<PhotoPage>();
    photos.load = (_) => done.future;
    final pending = gallery.refresh();
    expect(gallery.state.birdSummaries, isEmpty);
    done.complete(PhotoPage(items: [galleryPhoto('photo')], hasMore: false, projectVersion: 31));
    await pending;
    await pumpEventQueue();
  });
  test('a load-more supersedes an earlier in-flight summary safely', () async {
    final late = Completer<MultiBirdSummaryResult>();
    summaries.query = (_, _) => late.future;
    photos.load = (q) async => PhotoPage(items: [galleryPhoto(q.cursor == null ? 'first' : 'second')], hasMore: q.cursor == null, nextCursor: q.cursor == null ? 'next' : null, projectVersion: 30);
    await load();
    summaries.query = (_, files) async => _result(files);
    await gallery.loadMore();
    await pumpEventQueue();
    late.complete(_result({'first': 12}));
    await pumpEventQueue();
    expect(gallery.state.birdSummaries.keys.toSet(), {'first', 'second'});
  });
  test('unsupported box preserves old gallery even when list versions are missing', () async {
    summaries.supported = false;
    photos.load = (_) async => PhotoPage(items: [galleryPhoto('photo', version: null)], hasMore: false);
    await load();
    expect(gallery.state.birdSummaryStatus, GalleryBirdSummaryStatus.hidden);
    expect(summaries.requests, isEmpty);
  });
  test('no verified offline capability is unavailable rather than zero', () async {
    summaries.supported = null;
    await load();
    expect(gallery.state.birdSummaryStatus, GalleryBirdSummaryStatus.unavailable);
    expect(gallery.state.birdSummaries, isEmpty);
  });
  test('missing project version prevents N3 instead of borrowing a photo version', () async {
    photos.load = (_) async => PhotoPage(items: [galleryPhoto('photo')], hasMore: false);
    await load();
    expect(summaries.requests, isEmpty);
    expect(gallery.state.birdSummaryStatus, GalleryBirdSummaryStatus.needsVersion);
  });
  test('photos lacking versions are never requested or assigned synthesized versions', () async {
    photos.load = (_) async => PhotoPage(items: [galleryPhoto('known'), galleryPhoto('unknown', version: null)], hasMore: false, projectVersion: 30);
    await load();
    expect(summaries.requests.single.versions, {'known': 12});
    expect(gallery.state.birdSummaries.keys, ['known']);
    expect(gallery.state.birdSummaryStatus, GalleryBirdSummaryStatus.unavailable);
  });
  test('cached partial summaries remain explicitly stale', () async {
    photos.load = (_) async => PhotoPage(items: [galleryPhoto('known'), galleryPhoto('missing')], hasMore: false, projectVersion: 30);
    summaries.query = (_, _) async => _result({'known': 12}, source: MultiBirdReadSource.cache);
    await load();
    expect(gallery.state.birdSummaryStatus, GalleryBirdSummaryStatus.cache);
    expect(gallery.state.birdSummaries.keys, ['known']);
  });
  test('409 refreshes list first, then queries using the new project/photo versions', () async {
    summaries.query = (version, files) async {
      if (version == 30) throw const MultiBirdSummarySnapshotChanged(31);
      return _result(files);
    };
    photos.load = (_) async => PhotoPage(
      items: [galleryPhoto('photo', version: photos.calls == 1 ? 12 : 13)],
      hasMore: false,
      projectVersion: photos.calls == 1 ? 30 : 31,
    );
    await load();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await pumpEventQueue();
    expect(photos.calls, 2);
    expect(summaries.requests.map((r) => r.version), [30, 31]);
    expect(gallery.state.birdSummaries['photo']!.photoVersion, 13);
  });
  test('persistent version disagreement is bounded to three attempts and stays unavailable', () async {
    summaries.query = (_, _) async => throw const MultiBirdSummarySnapshotChanged(null);
    await load();
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await pumpEventQueue();
    expect(summaries.requests, hasLength(3));
    expect(photos.calls, 3);
    expect(gallery.state.birdSummaries, isEmpty);
    expect(gallery.state.birdSummaryStatus, GalleryBirdSummaryStatus.failed);
  });
  test('a wrong photo version from an alternate reader is rejected at the UI boundary', () async {
    summaries.query = (_, _) async => _result({'photo': 99});
    await load();
    expect(gallery.state.birdSummaries, isEmpty);
  });
  test('other-device and other-project ACKs cannot clear current badges', () async {
    await load();
    bus.publishChange(const MultiBirdDecisionApplied(deviceId: 'other', projectId: 'test-project', fileId: 'photo', photoVersion: 13, operationId: 'other'));
    bus.publishChange(const MultiBirdDecisionApplied(deviceId: 'test-box-a', projectId: 'other', fileId: 'photo', photoVersion: 13, operationId: 'other'));
    await pumpEventQueue();
    expect(gallery.state.birdSummaries, hasLength(1));
    expect(photos.calls, 1);
  });
  test('matching ACK clears old badge and refreshes old primary projection', () async {
    await load();
    photos.load = (_) async => PhotoPage(items: [galleryPhoto('photo', version: 13)], hasMore: false, projectVersion: 31);
    bus.publishChange(const MultiBirdDecisionApplied(deviceId: 'test-box-a', projectId: 'test-project', fileId: 'photo', photoVersion: 13, operationId: 'operation'));
    await pumpEventQueue();
    expect(gallery.state.birdSummaries, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await pumpEventQueue();
    expect(gallery.state.birdSummaries['photo']!.photoVersion, 13);
  });
  test('device A-B-A navigation cannot apply a late old summary', () async {
    final late = Completer<MultiBirdSummaryResult>();
    summaries.query = (_, _) => late.future;
    await load();
    device = 'b';
    summaries.query = (_, files) async => _result(files);
    await gallery.refresh();
    await pumpEventQueue();
    device = 'test-box-a';
    await gallery.refresh();
    await pumpEventQueue();
    late.complete(_result({'photo': 12}, source: MultiBirdReadSource.cache));
    await pumpEventQueue();
    expect(gallery.state.birdSummaryStatus, GalleryBirdSummaryStatus.fresh);
  });
  test('closing a gallery discards late reads without emitting after close', () async {
    final late = Completer<MultiBirdSummaryResult>();
    summaries.query = (_, _) => late.future;
    await load();
    await gallery.close();
    late.complete(_result({'photo': 12}));
    await pumpEventQueue();
    expect(gallery.isClosed, true);
  });
}

MultiBirdSummaryResult _result(Map<String, int> files, {MultiBirdReadSource source = MultiBirdReadSource.remote}) => MultiBirdSummaryResult(source: source, items: {for (final e in files.entries) e.key: summaryFor(e.key, e.value)});

class _Summaries implements MultiBirdSummaries {
  bool? supported = true;
  final requests = <({int version, Map<String, int> versions})>[];
  Future<MultiBirdSummaryResult> Function(int version, Map<String, int> files)? query;
  @override
  Future<bool?> summarySupport() async => supported;
  @override
  Future<MultiBirdSummaryResult> summaries(String projectId, {required int expectedProjectVersion, required Map<String, int> photoVersions, bool forceRefresh = false}) async {
    requests.add((version: expectedProjectVersion, versions: photoVersions));
    return query != null ? query!(expectedProjectVersion, photoVersions) : _result(photoVersions);
  }
}

class _Photos implements PhotoRepository {
  int calls = 0;
  Future<PhotoPage> Function(PhotoQuery)? load;
  @override
  Future<PhotoPage> page(String batchId, PhotoQuery query) async {
    calls++;
    return load != null ? load!(query) : PhotoPage(items: [galleryPhoto('photo')], hasMore: false, projectVersion: 30);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
