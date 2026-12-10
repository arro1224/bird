import 'dart:io';
import 'dart:ui' as ui;
import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/theme/app_theme.dart';
import 'package:aves/bird_companion/core/session/device_session.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_page.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_summaries.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../nov18_navigation_test_support.dart';
import 'mgc2_gallery_widgets_test.dart' show MgcWidgetPhotos;
import 'mgc3_http_acceptance_test.dart' show Mgc3HttpEnvironment;

class _PreviewPhotos extends MgcWidgetPhotos {
  late PhotoPage snapshot;
  @override
  Future<PhotoPage> freshPage(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken}) async => snapshot;
  @override
  Future<PhotoPage> pageWithProgress(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken}) async => snapshot;
}

class _PreviewDependencies extends B4Dependencies {
  _PreviewDependencies(this.env, this.proof) {
    _photos.repository = env.photos;
    deviceSessionCubit.emit(DeviceSessionState(phase: DeviceSessionPhase.connected, device: B4Session.connection('test-box-a')));
  }
  final Mgc3HttpEnvironment env;
  final MultiBirdSummaryResult proof;
  late final _birds = _PreviewSummaries(env, proof);
  final _photos = _PreviewPhotos();
  @override
  _PreviewPhotos get photoRepository => _photos;
  @override
  MultiBirdRepository get multiBirdRepository => _birds;
}

class _PreviewSummaries extends Fake implements MultiBirdRepository, MultiBirdSummaries {
  _PreviewSummaries(this.env, this.proof);
  final Mgc3HttpEnvironment env;
  final MultiBirdSummaryResult proof;
  @override
  Future<bool?> summarySupport() async => true;
  @override
  Future<MultiBirdSummaryResult> summaries(String projectId, {required int expectedProjectVersion, required Map<String, int> photoVersions, bool forceRefresh = false}) async => MultiBirdSummaryResult(
    source: env.online ? MultiBirdReadSource.remote : MultiBirdReadSource.cache,
    items: {
      for (final e in photoVersions.entries)
        if (proof.items[e.key]?.photoVersion == e.value) e.key: proof.items[e.key]!,
    },
  );
}

void main() {
  testWidgets('MGC3 exports actual production gallery with synthetic HTTP data and offline scope', (tester) async {
    HttpOverrides.global = null;
    final env = Mgc3HttpEnvironment();
    await tester.runAsync(env.start);
    final page = (await tester.runAsync(() => env.photos.page('test-project', const PhotoQuery(multiBirdOnly: true))))!;
    final proof = (await tester.runAsync(() => env.birds.summaries('test-project', expectedProjectVersion: page.projectVersion!, photoVersions: {for (final p in page.items) p.id: p.version!})))!;
    final dependencies = _PreviewDependencies(env, proof)..photoRepository.snapshot = page;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(env.close);
    addTearDown(dependencies.close);
    final font = File('C:/Windows/Fonts/msyh.ttc');
    if (font.existsSync()) {
      for (final family in ['LabChinese', 'Roboto', 'Ahem']) {
        final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
        await tester.runAsync(loader.load);
      }
    }
    final icons = File('D:/flutter344/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await tester.runAsync(loader.load);
    }
    final key = GlobalKey();
    final baseTheme = AppTheme.light();
    final label = WidgetStatePropertyAll(baseTheme.textTheme.labelLarge?.copyWith(fontFamily: 'LabChinese'));
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: BirdCompanionScope(
          dependencies: dependencies,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: baseTheme.copyWith(
              textTheme: baseTheme.textTheme.apply(fontFamily: 'LabChinese'),
              textButtonTheme: TextButtonThemeData(style: baseTheme.textButtonTheme.style?.copyWith(textStyle: label)),
              outlinedButtonTheme: OutlinedButtonThemeData(style: baseTheme.outlinedButtonTheme.style?.copyWith(textStyle: label)),
            ),
            home: const Column(
              children: [
                Material(
                  color: Color(0xFFFFE7A8),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('合成契约数据演示 · 无真实照片/模型结果', style: TextStyle(fontFamily: 'LabChinese')),
                    ),
                  ),
                ),
                Expanded(
                  child: GalleryPage(batchId: 'test-project', batchName: '合成多鸟验收', rootMode: true, restoreSavedView: false, initialQuery: PhotoQuery(multiBirdOnly: true)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Future<GalleryCubit> ready() async {
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        final context = tester.element(find.byKey(const ValueKey('gallery-category-multibird')));
        final gallery = context.read<GalleryCubit>();
        if (!gallery.state.loading && gallery.state.items.length == 4) return gallery;
      }
      throw StateError('HTTP preview did not finish');
    }

    final gallery = await ready();
    expect(gallery.state.multiBirdCount, 4);
    Future<void> save(String name) async {
      await tester.pump();
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('outputs/多鸟分类_补充3_验收_20261210/$name.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await save('01_多鸟首页_合成HTTP');
    env.online = false;
    dependencies.photoRepository.snapshot = (await tester.runAsync(() => env.photos.page('test-project', const PhotoQuery(multiBirdOnly: true))))!;
    dependencies.deviceSessionCubit.emit(DeviceSessionState(phase: DeviceSessionPhase.disconnected, device: B4Session.connection('test-box-a')));
    await tester.runAsync(() => gallery.refresh(force: true));
    await tester.pump();
    expect(gallery.state.fromCache, isTrue);
    expect(gallery.state.multiBirdCount, isNull);
    expect(find.textContaining('仅显示已缓存范围'), findsOneWidget);
    await save('02_多鸟离线_缓存范围');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
