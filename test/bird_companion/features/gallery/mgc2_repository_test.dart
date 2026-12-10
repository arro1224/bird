import 'dart:async';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/features/gallery/domain/multibird_gallery_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'mgc2_support.dart';

void main() {
  late MgcEnvironment env;
  const query = PhotoQuery(multiBirdOnly: true);
  setUp(() => env = MgcEnvironment());
  tearDown(() => env.close());

  test('MGC2 finds a multi photo beyond the first page and limits N3 batches to 60', () async {
    env.photos.items = [for (var i = 0; i < 123; i++) mgcPhoto('photo-$i')];
    env.summaries.counts.addAll({for (var i = 0; i < 122; i++) 'photo-$i': 1});
    final progress = <PhotoQueryProgress>[];
    final page = await env.repo.pageWithProgress('project', query, onProgress: progress.add);
    expect(page.items.single.id, 'photo-122');
    expect(page.multiBirdCount, 1);
    expect(page.scannedCount, 123);
    expect(page.resultComplete, isTrue);
    expect(env.summaries.requests.map((r) => r.length), [60, 60, 3]);
    expect(progress.first.complete, isFalse);
    expect(progress.first.matchedCount, 0);
    expect(progress.first.multiBirdCount, isNull);
    expect(env.photos.queries.every((q) => !q.multiBirdOnly), isTrue);
  });

  test('MGC2 local paging preserves AND filters and project-wide counts', () async {
    final page = await env.repo.page('project', query.copyWith(keepState: 'keep', pageSize: 1));
    expect(page.multiBirdCount, 2);
    expect(page.matchedCount, 2);
    expect(page.items.single.id, 'pair');
    final next = await env.repo.page('project', query.copyWith(keepState: 'keep', pageSize: 1, cursor: page.nextCursor));
    expect(next.items.single.id, 'truncated');
    expect(next.hasMore, isFalse);
    expect(env.photos.queries, hasLength(1));
  });

  test('MGC2 pending failed and legacy are unknown and truncated one remains multi', () async {
    env.photos.items.addAll([mgcPhoto('failed'), mgcPhoto('legacy')]);
    env.summaries.unknown.addAll({'pair': MultiBirdSummaryAvailability.processing, 'failed': MultiBirdSummaryAvailability.failed, 'legacy': MultiBirdSummaryAvailability.legacy});
    final page = await env.repo.page('project', query);
    expect(page.items.single.id, 'truncated');
    expect(page.multiBirdCount, 1);
    expect(page.unknownBirdCount, 3);
  });

  test('MGC2 cancelled scans never finish or save a current result', () async {
    final token = PhotoQueryCancellationToken();
    env.summaries.beforeRead = (_) async {
      token.cancel();
    };
    await expectLater(env.repo.pageWithProgress('project', query, cancellationToken: token), throwsA(isA<PhotoQueryCancelled>()));
    expect(env.repo.cachedPage('project', query), isNull);
  });

  test('MGC2 photo or project version changes invalidate an entire scan', () async {
    env.photos.items = [for (var i = 0; i < 61; i++) mgcPhoto('p$i')];
    env.summaries.beforeRead = (_) async {
      env.photos.version = 51;
    };
    await expectLater(env.repo.page('project', query), throwsA(isA<PhotoSnapshotChanged>()));
    expect(env.repo.cachedPage('project', query), isNull);
  });

  test('MGC2 a not_found summary is not a single bird or a valid list member', () async {
    env.summaries.unknown['pair'] = MultiBirdSummaryAvailability.notFound;
    await expectLater(env.repo.page('project', query), throwsA(isA<PhotoSnapshotChanged>()));
  });

  test('MGC2 cached N3 data cannot establish a complete online result', () async {
    env.summaries.source = MultiBirdReadSource.cache;
    await expectLater(env.repo.page('project', query), throwsA(isA<MultibirdGalleryUnavailable>()));
  });

  test('MGC2 old unsupported boxes explain support rather than return zero', () async {
    env.api.caps = const MultibirdGalleryCapabilities(summaries: false);
    await expectLater(env.repo.page('project', query), throwsA(isA<MultibirdGalleryUnavailable>().having((e) => e.message, 'message', contains('暂不支持'))));
    expect(env.photos.queries, isEmpty);
  });

  test('MGC2 offline results are a verified cached subset with no global counts', () async {
    await env.repo.page('project', query);
    env.connected = false;
    final cached = await env.repo.page('project', query);
    expect(cached.items.map((p) => p.id), ['pair', 'truncated']);
    expect(cached.fromCache, isTrue);
    expect(cached.resultComplete, isFalse);
    expect(cached.multiBirdCount, isNull);
    expect(cached.matchedCount, isNull);
    expect(cached.multiBirdMessage, contains('已缓存范围'));
    env.device = 'box-b';
    await expectLater(env.repo.page('project', query), throwsA(isA<MultibirdGalleryUnavailable>()));
  });

  test('MGC2 changed query cannot reuse another cursor', () async {
    final page = await env.repo.page('project', query.copyWith(pageSize: 1));
    await expectLater(env.repo.page('project', query.copyWith(pageSize: 1, keepState: 'discard', cursor: page.nextCursor)), throwsA(isA<PhotoSnapshotChanged>()));
  });

  test('MGC2 invalidated cursors cannot continue an old project snapshot', () async {
    final page = await env.repo.page('project', query.copyWith(pageSize: 1));
    await env.repo.invalidateLocalQueries('project');
    await expectLater(env.repo.page('project', query.copyWith(pageSize: 1, cursor: page.nextCursor)), throwsA(isA<PhotoSnapshotChanged>()));
  });

  test('MGC2 a late response from the previous session is ignored even after ABA', () async {
    final gate = Completer<void>();
    env.summaries.beforeRead = (_) => gate.future;
    final work = env.repo.page('project', query);
    await pumpEventQueue();
    env.client.configure(Uri.parse('http://other.local'));
    env.client.configure(Uri.parse('http://synthetic-box.local'));
    final assertion = expectLater(work, throwsA(isA<PhotoQueryCancelled>()));
    gate.complete();
    await assertion;
    expect(env.repo.cachedPage('project', query), isNull);
  });

  test('MGC2 authentication errors never downgrade to cached results', () async {
    await env.repo.page('project', query);
    env.api.capabilityError = const ApiException(message: 'reauth', statusCode: 401);
    await expectLater(env.repo.page('project', query), throwsA(isA<ApiException>()));
  });

  test('MGC2 retryable failure uses only a labelled cache subset', () async {
    await env.repo.page('project', query);
    env.api.capabilityError = const ApiException(message: 'busy', statusCode: 503);
    final page = await env.repo.page('project', query);
    expect(page.fromCache, isTrue);
    expect(page.multiBirdCount, isNull);
  });

  test('MGC2 server path carries cursor version and rejects an invalid N3 member', () async {
    env.api.caps = const MultibirdGalleryCapabilities(summaries: true, filter: true);
    env.api.load = (q, cursor, version, loaded) async {
      if (cursor == null) return PhotoPage(items: [mgcPhoto('pair')], hasMore: true, nextCursor: 'opaque', projectVersion: 50);
      expect(version, 50);
      expect(loaded, 1);
      return PhotoPage(items: [mgcPhoto('single')], hasMore: false, projectVersion: 50);
    };
    final page = await env.repo.page('project', query);
    expect(page.multiBirdMessage, contains('未提供项目统计'));
    await expectLater(env.repo.page('project', query.copyWith(cursor: page.nextCursor)), throwsA(isA<ProtocolCompatibilityException>()));
    expect(env.api.cursors, [null, 'opaque']);
  });

  test('MGC2 ordinary galleries keep their original repository path', () async {
    final page = await env.repo.page('project', const PhotoQuery());
    expect(page.items, hasLength(3));
    expect(env.api.capReads, 0);
    expect(env.summaries.requests, isEmpty);
  });

  test('MGC2 changed cross-page counts at the same project version are rejected', () async {
    env.api.caps = const MultibirdGalleryCapabilities(summaries: true, filter: true, counts: true);
    env.api.load = (q, cursor, version, loaded) async => PhotoPage(
      items: [mgcPhoto(cursor == null ? 'pair' : 'truncated')],
      hasMore: cursor == null,
      nextCursor: cursor == null ? 'next' : null,
      projectVersion: 50,
      matchedCount: 2,
      multiBirdCount: cursor == null ? 2 : 3,
      unknownBirdCount: 0,
    );
    final first = await env.repo.page('project', query);
    await expectLater(env.repo.page('project', query.copyWith(cursor: first.nextCursor)), throwsA(isA<ProtocolCompatibilityException>()));
  });

  test('MGC2 valid multi detection cannot override an incompatible primary photo filter', () async {
    env.api.caps = const MultibirdGalleryCapabilities(summaries: true, filter: true);
    env.api.load = (q, cursor, version, loaded) async => PhotoPage(items: [mgcPhoto('pair', keep: 'keep')], hasMore: false, projectVersion: 50);
    await expectLater(env.repo.page('project', query.copyWith(keepState: 'discard')), throwsA(isA<ProtocolCompatibilityException>()));
  });

  test('MGC2 invalidation interrupts an in-flight read before it can recreate stale cache', () async {
    env.summaries.beforeRead = (_) => env.repo.invalidateLocalQueries('project');
    await expectLater(env.repo.page('project', query), throwsA(isA<PhotoQueryCancelled>()));
    expect(env.repo.cachedPage('project', query), isNull);
  });

  test('MGC2 gallery authentication failure removes a seeded cached multi result', () async {
    final gallery = GalleryCubit(env.repo, 'project', null, null, env.cache, null, () => env.device);
    addTearDown(gallery.close);
    await gallery.refresh(query: query);
    expect(gallery.state.items, hasLength(2));
    env.api.capabilityError = const ApiException(message: 'reauth', statusCode: 403);
    await gallery.refresh(force: true);
    expect(gallery.state.items, isEmpty);
    expect(gallery.state.multiBirdCount, isNull);
    expect(gallery.state.error, isA<ApiException>());
  });

  test('MGC2 scan previews carry a verified version and late reads cannot replace All', () async {
    final gate = Completer<void>();
    env.photos.items = [for (var i = 0; i < 61; i++) mgcPhoto('p$i')];
    env.summaries.beforeRead = (ids) => ids.containsKey('p60') ? gate.future : Future.value();
    final gallery = GalleryCubit(env.repo, 'project', null, null, env.cache, null, () => env.device);
    addTearDown(gallery.close);
    final scan = gallery.refresh(query: query);
    await pumpEventQueue();
    expect(gallery.state.filtering, isTrue);
    expect(gallery.state.projectVersion, 50);
    expect(gallery.state.multiBirdCount, isNull);
    expect(gallery.state.resultComplete, isFalse);
    await gallery.refresh(query: const PhotoQuery());
    gate.complete();
    await scan;
    expect(gallery.state.query.multiBirdOnly, isFalse);
    expect(gallery.state.error, isNull);
  });

  test('MGC2 v3 restore preserves multi plus unmarked without the legacy pending migration', () {
    final restored = resolveInitialPhotoQuery(fallback: const PhotoQuery(), savedView: {'view_schema_version': 3, 'bird_count_min': 2, 'keep_state': 'pending', 'scene_id': 'scene'}, restoreSavedView: true);
    expect(restored.multiBirdOnly, isTrue);
    expect(restored.keepState, 'pending');
    expect(restored.recognitionState, isNull);
    expect(restored.sceneId, 'scene');
  });

  test('MGC2 primary species alias matching is case insensitive', () async {
    env.photos.items = [
      PhotoSummary.fromJson({
        ...mgcPhoto('pair').toJson(),
        'recognition': const {
          'species_topn': [
            {'species_id': 'BIRD_1', 'name': '白鹭', 'confidence': .95},
          ],
          'verdict': 'high',
          'top1_class': 'BIRD_1',
        },
      }),
    ];
    env.photos.aliases = const [SpeciesCandidate(name: 'Another alias', speciesId: 'BIRD_1', confidence: 1)];
    final page = await env.repo.page('project', query.copyWith(species: 'Another alias'));
    expect(page.items.single.id, 'pair');
  });

  test('MGC2 cleared search and species become absent predicates instead of invalid empty wire values', () {
    final filter = multibirdGalleryFilter(const PhotoQuery(multiBirdOnly: true, search: ' ', species: '', tags: [' ', 'A', 'a']));
    expect(filter['search'], isNull);
    expect(filter['species'], isNull);
    expect(filter['tags'], ['a']);
  });
}
