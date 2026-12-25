import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_page.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:aves/bird_companion/features/gallery/presentation/selection_cubit.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/photo_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../nov18_navigation_test_support.dart';
import 'mb6_gallery_support.dart';

void main() {
  testWidgets('real gallery badge opens one photo with the verified project and photo sequence', (tester) async {
    final dependencies = MB6GalleryDependencies();
    addTearDown(dependencies.close);
    PhotoDetailArgs? received;
    await pumpB4(
      tester,
      const GalleryPage(batchId: 'test-project', totalCount: 60, restoreSavedView: false),
      dependencies,
      routes: (settings) {
        if (settings.name == BirdRoutes.photoDetail) received = settings.arguments as PhotoDetailArgs;
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(body: Text('detail route')),
        );
      },
    );
    expect(find.byType(PhotoTile), findsNWidgets(3));
    expect(find.byKey(const ValueKey('multibird-badge-photo-0')), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('multibird-badge-photo-0'))));
    await tester.pumpAndSettle();
    expect(received!.fileId, 'photo-0');
    expect(received!.reviewContext!.batchId, 'test-project');
    expect(received!.sequence, ['photo-0', 'photo-1', 'photo-2']);
    expect(received!.totalCount, 3);
    expect(received!.displayIndex, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('real gallery long-press and tap count photos, not detected targets', (tester) async {
    final dependencies = MB6GalleryDependencies();
    addTearDown(dependencies.close);
    await pumpB4(tester, const GalleryPage(batchId: 'test-project', totalCount: 3, restoreSavedView: false), dependencies);
    await tester.longPressAt(tester.getCenter(find.byKey(const ValueKey('multibird-badge-photo-0'))));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(PhotoTile).first);
    expect(context.read<SelectionCubit>().state.ids, {'photo-0'});
    await tester.tap(find.byKey(const ValueKey('photo-1')));
    await tester.pumpAndSettle();
    expect(context.read<SelectionCubit>().state.ids, {'photo-0', 'photo-1'});
    expect(tester.widget<PhotoTile>(find.byKey(const ValueKey('photo-1'))).ordinal, 2);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(context.read<SelectionCubit>().state.ids, isEmpty);
    expect(context.read<GalleryCubit>().state.items, hasLength(3));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('real gallery failure keeps existing photo entries usable', (tester) async {
    final dependencies = MB6GalleryDependencies()..multiBirdRepository.fail = true;
    addTearDown(dependencies.close);
    await pumpB4(tester, const GalleryPage(batchId: 'test-project', restoreSavedView: false), dependencies);
    expect(find.byType(PhotoTile), findsNWidgets(3));
    expect(find.textContaining('摘要暂不可用'), findsOneWidget);
    expect(find.text('未检测到鸟'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
