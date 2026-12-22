import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_detail_section.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_photo_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'multi_bird_detail_cubit_test.dart' show DetailReadRepository;
import 'support.dart';

const detailPhoto = PhotoDetail(
  summary: PhotoSummary(id: 'test-file', filename: 'PHOTO.JPG', format: 'JPEG', preview: PreviewRef(), analysisState: AnalysisState.completed),
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Uint8List image;
  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 300, 200), Paint()..color = const Color(0xff91a27c));
    final decoded = await recorder.endRecording().toImage(300, 200);
    image = (await decoded.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    decoded.dispose();
  });
  MultiBirdImageBuilder builder() =>
      (fit, ready) => Image.memory(
        image,
        fit: fit,
        frameBuilder: (context, child, frame, sync) {
          if (sync || frame != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) ready();
            });
          }
          return child;
        },
      );
  Future<void> pump(WidgetTester tester, DetailReadRepository repo, {double width = 390, double scale = 1, VoidCallback? onPhotoAction}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 850);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              MultiBirdDetailSection(
                key: ObjectKey(repo),
                repository: repo,
                projectId: 'test-project',
                photo: detailPhoto,
                photoVersion: 12,
                imageBuilder: builder(),
                legacyContent: const Text('旧详情内容'),
                photoActions: Wrap(
                  children: [
                    TextButton(onPressed: onPhotoAction ?? () {}, child: const Text('保留照片')),
                    const Text('照片标签'),
                  ],
                ),
                moreInformation: const ExpansionTile(title: Text('更多信息'), children: [Text('PHOTO.JPG')]),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.runAsync(() => precacheImage(MemoryImage(image), tester.element(find.byType(MultiBirdDetailSection))));
    await tester.pumpAndSettle();
  }

  testWidgets('selecting frame and number changes the current bird while photo actions remain photo scoped', (tester) async {
    final repo = DetailReadRepository();
    var saves = 0;
    await pump(tester, repo, onPhotoAction: () => saves++);
    final second = testSnapshot().subjects[1].id;
    await tester.tap(find.byKey(ValueKey('multibird-box-$second')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '池鹭');
    expect(find.text('主要对象：1 号'), findsOneWidget);
    expect(saves, 0);
    expect(repo.reads, 1);
    await tester.ensureVisible(find.text('保留照片'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保留照片'));
    expect(saves, 1);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
  });
  for (final entry in {'snapshot_four_targets': '目标过小', 'snapshot_blurred': '画面模糊'}.entries) {
    testWidgets('filtered view ${entry.value} has no invented zero probability or edit entry', (tester) async {
      final snapshot = MultiBirdSnapshot.fromJson(fixtureValue(entry.key));
      final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: snapshot);
      await pump(tester, repo);
      final subject = entry.key == 'snapshot_blurred' ? snapshot.subjects[2] : snapshot.subjects.last;
      await tester.ensureVisible(find.byKey(ValueKey('multibird-selector-${subject.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('multibird-selector-${subject.id}')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, entry.value);
      expect(find.byKey(const ValueKey('multibird-current-confidence')), findsNothing);
      expect(find.text('0.0%'), findsNothing);
    });
  }
  testWidgets('candidate details belong to the selected target and photo score is not inferred', (tester) async {
    final repo = DetailReadRepository();
    await pump(tester, repo);
    final id = testSnapshot().subjects[1].id;
    await tester.ensureVisible(find.byKey(ValueKey('multibird-selector-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('multibird-selector-$id')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('multibird-view-candidates')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('multibird-view-candidates')));
    await tester.pumpAndSettle();
    expect(find.text('AI 原始鸟种候选 · 2 号鸟'), findsOneWidget);
    expect(find.text('绿鹭'), findsOneWidget);
    expect(find.text('中白鹭'), findsNothing);
    expect(find.text('评分信息待确认'), findsOneWidget);
    expect(find.byKey(const ValueKey('multibird-photo-clarity')), findsOneWidget);
  });
  testWidgets('box toggle hides frames but leaves number selection available', (tester) async {
    await pump(tester, DetailReadRepository());
    await tester.tap(find.byKey(const ValueKey('multibird-box-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('multibird-box-${testSnapshot().subjects.first.id}')), findsNothing);
    final id = testSnapshot().subjects[1].id;
    await tester.tap(find.byKey(ValueKey('multibird-selector-$id')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '池鹭');
  });
  testWidgets('single subject hides the strip; unsupported boxes preserve legacy content', (tester) async {
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: testSnapshot(count: 1));
    await pump(tester, repo);
    expect(find.byKey(ValueKey('multibird-selector-${testSnapshot().subjects.first.id}')), findsNothing);
    final unsupported = DetailReadRepository()..value = const MultiBirdReadResult(source: MultiBirdReadSource.unsupported);
    await pump(tester, unsupported);
    expect(find.text('旧详情内容'), findsOneWidget);
  });
  for (final id in ['snapshot_zero', 'snapshot_detection_processing', 'snapshot_detection_failed']) {
    testWidgets('detection state $id is not conflated with other empty states', (tester) async {
      final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: MultiBirdSnapshot.fromJson(fixtureValue(id)));
      await pump(tester, repo);
      expect(find.text('这张照片未检测到鸟'), id == 'snapshot_zero' ? findsOneWidget : findsNothing);
      expect(find.text('本图 0 个候选目标'), findsNothing);
    });
  }
  testWidgets('offline zero result is labelled historical', (tester) async {
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.cache, snapshot: testSnapshot(count: 0));
    await pump(tester, repo);
    expect(find.text('上次结果未检测到鸟'), findsOneWidget);
    expect(find.text('这张照片未检测到鸟'), findsNothing);
  });
  testWidgets('wrong preview aspect never draws misplaced bird frames', (tester) async {
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: MultiBirdSnapshot.fromJson(fixtureValue('snapshot_upright_portrait')));
    await pump(tester, repo);
    expect(find.byKey(const ValueKey('multibird-image-mismatch')), findsOneWidget);
    expect(find.byKey(ValueKey('multibird-box-${testSnapshot().subjects.first.id}')), findsNothing);
  });
  testWidgets('large picture view supports zoom and retains selection on return', (tester) async {
    await pump(tester, DetailReadRepository());
    await tester.tap(find.byKey(const ValueKey('multibird-enlarge')));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    final second = testSnapshot().subjects[1].id;
    await tester.tap(find.byKey(ValueKey('multibird-selector-$second')).last);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '池鹭');
  });
  testWidgets('tapping photo opens fullscreen zoom view while tapping unselected bird switches first', (tester) async {
    await pump(tester, DetailReadRepository());
    final second = testSnapshot().subjects[1].id;
    // First tap on unselected bird switches selection instead of enlarging.
    await tester.tap(find.byKey(ValueKey('multibird-box-$second')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '池鹭');
    // Second tap on the now-selected bird opens fullscreen zoom view.
    await tester.tap(find.byKey(ValueKey('multibird-box-$second')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('第 2 只鸟 · 查看大图'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Single-bird photo opens fullscreen zoom view directly on first tap.
    await pump(tester, DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: testSnapshot(count: 1)));
    await tester.tap(find.byKey(const ValueKey('multibird-photo-hit-area')));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });
  for (final width in [320.0, 390.0, 426.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('read-only layout fits ${width}dp at ${scale}x', (tester) async {
        await pump(tester, DetailReadRepository(), width: width, scale: scale);
        await tester.ensureVisible(find.byKey(const ValueKey('multibird-details-toggle')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('multibird-details-toggle')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('更多信息'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
