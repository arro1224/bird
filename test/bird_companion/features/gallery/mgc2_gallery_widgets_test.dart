import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/features/gallery/data/multibird_gallery_repository.dart';
import 'package:aves/bird_companion/features/gallery/domain/multibird_gallery_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_page.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/filter_sheet.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/photo_tile.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../nov18_navigation_test_support.dart';
import 'mgc2_support.dart';

class MgcWidgetPhotos extends B4Photos implements PhotoQueryExecutionRepository, PhotoFreshQueryRepository, PhotoCachedQueryRepository {
  late MultibirdGalleryRepository repository;
  @override
  Future<PhotoPage> page(String batchId, PhotoQuery query) => repository.page(batchId, query);
  @override
  Future<PhotoPage> freshPage(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken}) =>
      repository.freshPage(batchId, query, onProgress: onProgress, cancellationToken: cancellationToken);
  @override
  Future<PhotoPage> pageWithProgress(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken}) =>
      repository.pageWithProgress(batchId, query, onProgress: onProgress, cancellationToken: cancellationToken);
  @override
  PhotoPage? cachedPage(String projectId, PhotoQuery query) => repository.cachedPage(projectId, query);
  @override
  Future<void> invalidateLocalQueries(String batchId, {Iterable<AppDataChange> changes = const []}) => repository.invalidateLocalQueries(batchId, changes: changes);
}

class MgcWidgetDependencies extends B4Dependencies {
  final legacy = MgcPhotos();
  final _summaries = MgcSummaries();
  @override
  MgcSummaries get multiBirdRepository => _summaries;
  final _photos = MgcWidgetPhotos();
  @override
  MgcWidgetPhotos get photoRepository => _photos;
  late final api = MgcApi(apiClient);
  MgcWidgetDependencies() {
    photoRepository.repository = MultibirdGalleryRepository(legacy: legacy, summaries: multiBirdRepository, api: api, cache: cache, deviceId: () => deviceSessionCubit.state.device?.id, connected: () => deviceSessionCubit.state.isConnected);
  }
}

void main() {
  testWidgets('MGC2 multi category and pinned filter are visible at 320px on the real album', (tester) async {
    final dependencies = MgcWidgetDependencies();
    addTearDown(dependencies.close);
    await pumpB4(tester, const GalleryPage(batchId: 'project', rootMode: true, restoreSavedView: false), dependencies);
    tester.view.physicalSize = const Size(320, 800);
    await tester.pumpAndSettle();
    final all = find.byKey(const ValueKey('gallery-category-all'));
    final multi = find.byKey(const ValueKey('gallery-category-multibird'));
    final filter = find.byKey(const ValueKey('album-filter-button'));
    expect(tester.getCenter(multi).dx, greaterThan(tester.getCenter(all).dx));
    expect(tester.getRect(multi).right, lessThanOrEqualTo(320));
    expect(tester.getRect(filter).bottom, lessThanOrEqualTo(tester.getRect(multi).top));
    expect(tester.getRect(filter).right, lessThanOrEqualTo(320));
    await tester.tap(multi);
    await tester.pumpAndSettle();
    final state = tester.element(multi).read<GalleryCubit>().state;
    expect(state.query.multiBirdOnly, isTrue);
    expect(state.items.map((p) => p.id), ['pair', 'truncated']);
    expect(state.multiBirdCount, 2);
    expect(tester.widget<Semantics>(multi).properties.selected, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('MGC2 filter reset keeps multi classification and saved view version 3', (tester) async {
    final dependencies = MgcWidgetDependencies();
    addTearDown(dependencies.close);
    await pumpB4(
      tester,
      const GalleryPage(
        batchId: 'project',
        rootMode: true,
        restoreSavedView: false,
        initialQuery: PhotoQuery(multiBirdOnly: true, keepState: 'keep'),
      ),
      dependencies,
    );
    await tester.tap(find.byKey(const ValueKey('album-filter-button')));
    await tester.pumpAndSettle();
    expect(find.text('筛选多鸟照片'), findsOneWidget);
    await tester.tap(find.text('重置'));
    await tester.tap(find.text('应用筛选'));
    await tester.pumpAndSettle();
    final state = tester.element(find.byKey(const ValueKey('gallery-category-multibird'))).read<GalleryCubit>().state;
    expect(state.query.multiBirdOnly, isTrue);
    expect(state.query.keepState, isNull);
    expect(state.items, hasLength(2));
    final saved = dependencies.cache.read<Map>(albumViewCacheKey(deviceNamespace: 'box-a', projectId: 'project'))!;
    expect(saved['view_schema_version'], 3);
    expect(saved['bird_count_min'], 2);
    expect(saved.containsKey('cursor'), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('MGC2 unsupported boxes keep the entry and explain the missing support', (tester) async {
    final dependencies = MgcWidgetDependencies()..api.caps = const MultibirdGalleryCapabilities(summaries: false);
    addTearDown(dependencies.close);
    await pumpB4(tester, const GalleryPage(batchId: 'project', rootMode: true, restoreSavedView: false, initialQuery: PhotoQuery(multiBirdOnly: true)), dependencies);
    expect(find.byKey(const ValueKey('gallery-category-multibird')), findsOneWidget);
    expect(find.textContaining('当前盒子暂不支持多鸟分类'), findsOneWidget);
    expect(find.text('多鸟 0'), findsNothing);
    expect(find.byType(PhotoTile), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('MGC2 an unknown-only project has an explained empty result', (tester) async {
    final dependencies = MgcWidgetDependencies();
    dependencies.legacy.items = [mgcPhoto('single')];
    dependencies.multiBirdRepository.unknown['single'] = MultiBirdSummaryAvailability.processing;
    addTearDown(dependencies.close);
    await pumpB4(tester, const GalleryPage(batchId: 'project', rootMode: true, restoreSavedView: false, initialQuery: PhotoQuery(multiBirdOnly: true)), dependencies);
    expect(find.textContaining('另有 1 张尚无完整识别结果'), findsOneWidget);
    expect(find.text('多鸟 0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('MGC2 applying a pending-review condition retains the multi category', (tester) async {
    final dependencies = MgcWidgetDependencies();
    addTearDown(dependencies.close);
    PhotoQuery? applied;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FilterSheet(initial: const PhotoQuery(multiBirdOnly: true), onApply: (query) => applied = query),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('待确认'),
      150,
      scrollable: find.descendant(of: find.byType(FilterSheet), matching: find.byType(Scrollable)).first,
    );
    await tester.tap(find.text('待确认'));
    await tester.tap(find.text('应用筛选'));
    expect(applied!.multiBirdOnly, isTrue);
    expect(applied!.recognitionState, 'needs_review');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
