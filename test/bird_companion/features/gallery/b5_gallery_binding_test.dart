import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_page.dart';
import 'package:aves/bird_companion/features/gallery/presentation/selection_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../nov18_navigation_test_support.dart';
import 'b5_version_convergence_test.dart' show page;

void main() {
  testWidgets('B5 reusing a gallery page for a new project replaces its query owner and selection', (tester) async {
    final dependencies = _Dependencies();
    addTearDown(dependencies.close);
    final project = ValueNotifier('trip-a');
    addTearDown(project.dispose);
    await pumpB4(
      tester,
      ValueListenableBuilder<String>(
        valueListenable: project,
        builder: (_, value, _) => GalleryPage(
          batchId: value,
          restoreSavedView: false,
          initialQuery: const PhotoQuery(keepState: 'keep'),
        ),
      ),
      dependencies,
    );
    GalleryCubit owner() => tester.element(find.byType(Scaffold).first).read<GalleryCubit>();
    SelectionCubit selection() => tester.element(find.byType(Scaffold).first).read<SelectionCubit>();
    final old = owner();
    selection().toggle('box-a:trip-a');
    await tester.pumpAndSettle();
    project.value = 'trip-b';
    await tester.pumpAndSettle();
    expect(owner(), isNot(same(old)));
    expect(owner().batchId, 'trip-b');
    expect(owner().state.items.single.id, 'box-a:trip-b');
    expect(selection().state.ids, isEmpty);
    expect(owner().state.query.keepState, 'keep');
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
      expect(old.isClosed, true);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('B5 switching the actual device rebuilds the gallery and clears the old selection', (tester) async {
    final dependencies = _Dependencies();
    addTearDown(dependencies.close);
    await pumpB4(tester, const GalleryPage(batchId: 'trip', restoreSavedView: false), dependencies);
    final context = tester.element(find.byType(Scaffold).first);
    final old = context.read<GalleryCubit>();
    context.read<SelectionCubit>().toggle('box-a:trip');
    await tester.pumpAndSettle();
    dependencies.deviceSessionCubit.switchDevice();
    await tester.pumpAndSettle();
    final current = tester.element(find.byType(Scaffold).first);
    expect(current.read<GalleryCubit>(), isNot(same(old)));
    expect(current.read<GalleryCubit>().state.items.single.id, 'box-b:trip');
    expect(current.read<SelectionCubit>().state.ids, isEmpty);
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
      expect(old.isClosed, true);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('B5 pull-to-refresh requests fresh data with the currently selected filter', (tester) async {
    final dependencies = _Dependencies();
    addTearDown(dependencies.close);
    await pumpB4(
      tester,
      const GalleryPage(
        batchId: 'trip',
        restoreSavedView: false,
        initialQuery: PhotoQuery(keepState: 'keep'),
      ),
      dependencies,
    );
    final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pumpAndSettle();
    await refresh;
    expect(dependencies.photoRepository.freshQueries, hasLength(2));
    expect(dependencies.photoRepository.freshQueries.last.keepState, 'keep');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _Dependencies extends B4Dependencies {
  late final _Photos _photos = _Photos(() => deviceSessionCubit.state.device!.id);
  @override
  _Photos get photoRepository => _photos;
}

class _Photos extends B4Photos implements PhotoFreshQueryRepository {
  _Photos(this.device);
  final String Function() device;
  final freshQueries = <PhotoQuery>[];
  @override
  Future<PhotoPage> page(String batchId, PhotoQuery query) async => _photoPage(batchId);
  PhotoPage _photoPage(String batch) => _page(device(), batch);
  @override
  Future<PhotoPage> freshPage(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken}) async {
    freshQueries.add(query);
    return _photoPage(batchId);
  }
}

PhotoPage _page(String device, String batch) => page(1, '$device:$batch');
