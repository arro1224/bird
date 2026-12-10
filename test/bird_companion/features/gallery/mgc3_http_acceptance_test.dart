import 'dart:convert';
import 'dart:io';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';
import 'package:aves/bird_companion/features/copy/data/copy_api.dart';
import 'package:aves/bird_companion/features/copy/data/copy_repository_impl.dart';
import 'package:aves/bird_companion/features/gallery/data/photo_api.dart';
import 'package:aves/bird_companion/features/gallery/data/photo_repository_impl.dart';
import 'package:aves/bird_companion/features/gallery/data/multibird_gallery_api.dart';
import 'package:aves/bird_companion/features/gallery/data/multibird_gallery_repository.dart';
import 'package:aves/bird_companion/features/gallery/domain/gallery_copy_scope.dart';
import 'package:aves/bird_companion/features/gallery/domain/multibird_gallery_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_api.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../../../tool/acceptance/multibird_gallery_lab_server.dart';
import '../../nov18_repair_test_support.dart';

class Mgc3HttpEnvironment {
  final lab = MultibirdGalleryLabServer();
  final client = ApiClient();
  final cache = RepairMemoryCache();
  final pending = PendingOperationStore.memory();
  bool online = true;
  late final birds = MultiBirdRepositoryImpl(MultiBirdApi(client), cache, deviceId: () => 'test-box-a', isConnected: () => online, projectWrites: pending);
  late final legacy = PhotoRepositoryImpl(PhotoApi(client), RepairConnectivity(), pending, cache, () => 'test-box-a', () => 'test-box-a', null, () => online);
  late final photos = MultibirdGalleryRepository(legacy: legacy, summaries: birds, api: MultibirdGalleryApi(client), cache: cache, deviceId: () => 'test-box-a', connected: () => online);
  Future<void> start() async {
    await lab.start();
    client.configure(lab.uri);
    client.setSession(accessToken: MultibirdGalleryLabServer.token);
  }

  Future<void> close() async {
    await birds.dispose();
    await pending.dispose();
    await client.dispose();
    await lab.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const output = 'outputs/多鸟分类_补充3_验收_20261210';
  late Mgc3HttpEnvironment env;
  final evidence = <Map<String, dynamic>>[];
  setUp(() async {
    HttpOverrides.global = null;
    env = Mgc3HttpEnvironment();
    await env.start();
  });
  tearDown(() async {
    evidence.add({'origin': 'synthetic_loopback_http_not_real_box', 'mode': env.lab.mode, 'requests': List.of(env.lab.audit)});
    await env.close();
  });
  tearDownAll(() async {
    await Directory(output).create(recursive: true);
    await File('$output/http-evidence.json').writeAsString('${const JsonEncoder.withIndent('  ').convert({'real_backend_verified': false, 'runs': evidence})}\n');
  });

  test('MGC3 real HTTP server mode enumerates photos and counts without losing or duplicating pages', () async {
    final ids = <String>{};
    String? cursor;
    do {
      final page = await env.photos.page('test-project', PhotoQuery(multiBirdOnly: true, pageSize: 2, cursor: cursor));
      expect(page.multiBirdCount, 4);
      expect(page.unknownBirdCount, 2);
      for (final p in page.items) {
        expect(ids.add(p.id), isTrue);
      }
      cursor = page.nextCursor;
      if (!page.hasMore) break;
    } while (true);
    expect(ids, {'multi-same', 'multi-filtered', 'multi-truncated', 'multi-other'});
    expect(env.lab.audit.any((r) => r['path'].toString().contains('summaries/query')), isTrue);
  });
  test('MGC3 real HTTP N3-only scan reconciles all 123 source photos and unknown bucket', () async {
    env.lab.mode = 'n3';
    final progress = <PhotoQueryProgress>[];
    final page = await env.photos.pageWithProgress('test-project', const PhotoQuery(multiBirdOnly: true), onProgress: progress.add);
    expect(page.scannedCount, 123);
    expect(page.multiBirdCount, 4);
    expect(page.unknownBirdCount, 2);
    expect(page.items, hasLength(4));
    expect(progress.first.matchedCount, 0);
    expect(env.lab.audit.where((r) => r['path'].toString().endsWith('summaries/query')), hasLength(3));
  });
  test('MGC3 real HTTP combinations preserve keep plus featured without secondary-species expansion', () async {
    final page = await env.photos.page('test-project', const PhotoQuery(multiBirdOnly: true, keepState: 'keep'));
    expect(page.items.map((p) => p.id).toSet(), {'multi-same', 'multi-truncated'});
    expect(page.multiBirdCount, 4);
    expect(page.matchedCount, 2);
  });
  test('MGC3 reanalysis between pages rejects the old cursor and refresh changes membership', () async {
    final first = await env.photos.page('test-project', const PhotoQuery(multiBirdOnly: true, pageSize: 2));
    env.lab.reanalyze('multi-other', count: 1);
    await expectLater(env.photos.page('test-project', PhotoQuery(multiBirdOnly: true, pageSize: 2, cursor: first.nextCursor)), throwsA(isA<PhotoSnapshotChanged>()));
    final current = await env.photos.freshPage('test-project', const PhotoQuery(multiBirdOnly: true));
    expect(current.multiBirdCount, 3);
    expect(current.items.any((p) => p.id == 'multi-other'), isFalse);
  });
  test('MGC3 offline restore never reports current-project totals and reconnection refreshes', () async {
    const q = PhotoQuery(multiBirdOnly: true);
    await env.photos.page('test-project', q);
    env.online = false;
    final cached = await env.photos.page('test-project', q);
    expect(cached.fromCache, isTrue);
    expect(cached.resultComplete, isFalse);
    expect(cached.multiBirdCount, isNull);
    env.lab.reanalyze('multi-other', count: 1);
    env.online = true;
    final fresh = await env.photos.freshPage('test-project', q);
    expect(fresh.multiBirdCount, 3);
    expect(fresh.fromCache, isFalse);
  });
  test('MGC3 unsupported legacy and real HTTP auth failure cannot masquerade as empty success', () async {
    env.lab.mode = 'legacy';
    await expectLater(env.photos.page('test-project', const PhotoQuery(multiBirdOnly: true)), throwsA(isA<MultibirdGalleryUnavailable>()));
    env.client.setSession();
    await expectLater(env.photos.page('test-project', const PhotoQuery(multiBirdOnly: true)), throwsA(predicate((e) => e.toString().contains('401'))));
  });
  test('MGC3 real HTTP copy selection reconciles four photos to three manifest assets', () async {
    final args = await galleryCopyArgsForQuery(batchId: 'test-project', query: const PhotoQuery(multiBirdOnly: true), photos: env.photos, copies: CopyRepositoryImpl(CopyApi(env.client)), isCurrent: () => env.online);
    expect(args.scope, 'selected_assets');
    expect(args.filter, isNull);
    expect(args.selectionPhotoCount, 3);
    expect(env.lab.selectedAssets, {'shared-raw-jpeg', 'manifest-multi-truncated', 'manifest-multi-other'});
    expect(env.lab.audit.where((r) => r['path'].toString().contains('copy-jobs')), isEmpty);
  });
}
