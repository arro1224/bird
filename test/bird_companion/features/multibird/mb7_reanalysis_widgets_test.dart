import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_detail_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_photo_canvas.dart';
import 'multi_bird_detail_cubit_test.dart' show DetailReadRepository;
import 'multi_bird_detail_section_test.dart' show detailPhoto;
import 'mb7_support.dart';

void main() {
  late Uint8List pixels;
  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 300, 200), ui.Paint()..color = Colors.green);
    final picture = recorder.endRecording();
    final image = await picture.toImage(300, 200);
    pixels = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
  });
  testWidgets('large negotiated target sets build only one selector page and keep stable subject IDs', (tester) async {
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: manyBirds(256));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MultiBirdDetailSection(
              repository: repo,
              projectId: 'test-project',
              photo: detailPhoto,
              photoVersion: 12,
              imageBuilder: (fit, ready) => const SizedBox.expand(),
              legacyContent: const Text('legacy'),
              photoActions: const Text('photo actions'),
              moreInformation: const Text('more'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder selectors() => find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('multibird-selector-'));
    expect(selectors(), findsNWidgets(24));
    expect(find.byKey(const ValueKey('multibird-selector-subject-24')), findsNothing);
    final next = find.byKey(const ValueKey('multibird-targets-next'));
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('multibird-selector-subject-24')), findsOneWidget);
    expect(selectors(), findsNWidgets(24));
    final target = find.byKey(const ValueKey('multibird-selector-subject-30'));
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(find.ancestor(of: target, matching: find.byType(Semantics)).first).properties.selected, true);
    expect(tester.takeException(), isNull);
  });
  testWidgets('large text and narrow screens can paginate every target without horizontal overflow', (tester) async {
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: manyBirds(256));
    final section = MultiBirdDetailSection(
      repository: repo,
      projectId: 'test-project',
      photo: detailPhoto,
      photoVersion: 12,
      imageBuilder: (fit, ready) => const SizedBox.expand(),
      legacyContent: const Text('legacy'),
      photoActions: const Text('actions'),
      moreInformation: const Text('more'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Center(
              child: SizedBox(width: 290, child: SingleChildScrollView(child: section)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final next = find.byKey(const ValueKey('multibird-targets-next'));
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('multibird-selector-subject-24')), findsOneWidget);
  });
  testWidgets('a decoded large target set paints bounded frames and retains a selected hidden target', (tester) async {
    final canvas = MultiBirdPhotoCanvas(
      photo: detailPhoto,
      snapshot: manyBirds(256),
      selectedId: 'subject-255',
      onSelect: (_) {},
      imageBuilder: (fit, ready) => Image.memory(
        pixels,
        fit: fit,
        frameBuilder: (context, child, frame, sync) {
          if (sync || frame != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) ready();
            });
          }
          return child;
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SizedBox(width: 390, child: canvas)),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('multibird-box-subject-255')), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('multibird-box-')), findsNWidgets(96));
    expect(find.textContaining('仅显示部分框'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
