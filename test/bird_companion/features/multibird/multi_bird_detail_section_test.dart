import 'dart:async';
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
  late Uint8List portrait;
  setUpAll(() async {
    Future<Uint8List> makeImage(int width, int height) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = const Color(0xff91a27c));
      final decoded = await recorder.endRecording().toImage(width, height);
      final bytes = (await decoded.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      decoded.dispose();
      return bytes;
    }

    image = await makeImage(300, 200);
    portrait = await makeImage(200, 300);
  });
  MultiBirdImageBuilder builder(Uint8List bytes) =>
      (fit, ready) => Image.memory(
        bytes,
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
  Future<void> pump(WidgetTester tester, DetailReadRepository repo, {double width = 390, double height = 850, double scale = 1, VoidCallback? onPhotoAction, Uint8List? bytes, Stream<void>? refreshes}) async {
    final preview = bytes ?? image;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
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
          body: MultiBirdDetailSection(
            key: ObjectKey(repo),
            repository: repo,
            projectId: 'test-project',
            photo: detailPhoto,
            photoVersion: 12,
            imageBuilder: builder(preview),
            refreshes: refreshes,
            legacyContent: const Text('旧详情内容'),
            photoActions: Wrap(
              children: [
                TextButton(onPressed: onPhotoAction ?? () {}, child: const Text('保留照片')),
                const Text('照片标签'),
              ],
            ),
            moreInformation: const ExpansionTile(title: Text('更多信息'), children: [Text('PHOTO.JPG')]),
          ),
        ),
      ),
    );
    await tester.runAsync(() => precacheImage(MemoryImage(preview), tester.element(find.byType(MultiBirdDetailSection))));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  MultiBirdPhotoCanvas inspection(WidgetTester tester) => tester.widget<MultiBirdPhotoCanvas>(find.byType(MultiBirdPhotoCanvas));

  Finder onPhoto(Finder matching) => find.descendant(of: find.byType(MultiBirdPhotoCanvas), matching: matching);

  testWidgets('single bird keeps its frame without a number or primary label', (tester) async {
    final snapshot = testSnapshot(count: 1);
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: snapshot);
    await pump(tester, repo);
    expect(find.byKey(ValueKey('multibird-box-${snapshot.subjects.single.id}')), findsOneWidget);
    expect(onPhoto(find.text('1')), findsNothing);
    expect(onPhoto(find.textContaining('主鸟')), findsNothing);
  });

  testWidgets('multiple birds show only their ordinal on each frame', (tester) async {
    final snapshot = testSnapshot();
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: snapshot);
    await pump(tester, repo);
    for (final subject in snapshot.subjects) {
      expect(onPhoto(find.text(subject.ordinal.toString())), findsOneWidget);
    }
    expect(onPhoto(find.textContaining('主鸟')), findsNothing);
  });

  testWidgets('selecting frame and number changes the current bird while photo actions remain photo scoped', (tester) async {
    final repo = DetailReadRepository();
    var saves = 0;
    await pump(tester, repo, onPhotoAction: () => saves++);
    final second = testSnapshot().subjects[1].id;
    await tester.tapAt(tester.getCenter(find.byKey(ValueKey('multibird-box-$second'))));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '池鹭');
    expect(find.text('主鸟：1 号'), findsOneWidget);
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
    expect(find.text('查看候选'), findsNothing);
    await tap(tester, find.byKey(const ValueKey('multibird-metrics-link')));
    expect(find.text('详细指标'), findsOneWidget);
    expect(find.text('第 2 只鸟'), findsOneWidget);
    expect(find.text('候选鸟种'), findsOneWidget);
    expect(find.text('识别置信度'), findsOneWidget);
    expect(find.text('绿鹭'), findsOneWidget);
    expect(find.text('中白鹭'), findsNothing);
    expect(find.text('整张照片'), findsNothing);
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.text('绿鹭'), findsNothing);
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '池鹭');
  });
  testWidgets('pinned preview tracks inline subject changes, keeps the photo score and restores the picking offset', (tester) async {
    final snapshot = MultiBirdSnapshot.fromJson(fixtureValue('snapshot_explicit_score'));
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: snapshot);
    await pump(tester, repo, height: 670);
    final photo = find.byType(MultiBirdPhotoCanvas);
    final before = tester.getRect(photo);
    final panel = find.byKey(const ValueKey('multibird-metrics-link'));
    final info = find.byKey(const ValueKey('photo-detail-info-scroll'));
    await tester.ensureVisible(panel);
    await tester.pumpAndSettle();
    final originalOffset = tester.getTopLeft(panel).dy;
    expect(tester.getRect(photo), before);
    expect(find.text('8.7 / 10'), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-metrics-thumbnail')), findsNothing);
    await tester.tap(panel);
    await tester.pumpAndSettle();
    expect(Navigator.of(tester.element(panel)).canPop(), isFalse);
    expect(tester.getRect(photo), before);
    expect(tester.getTopLeft(panel).dy, closeTo(before.bottom, 1));
    expect(find.byKey(const ValueKey('photo-metrics-thumbnail')), findsOneWidget);
    expect(find.text('93.2%'), findsOneWidget);
    expect(find.text('盒子评分'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator).first).value, .932);
    await tester.tapAt(tester.getCenter(find.byKey(ValueKey('multibird-box-${snapshot.subjects[1].id}'))));
    await tester.pumpAndSettle();
    expect(find.text('93.2%'), findsNothing);
    expect(find.text('67.8%'), findsOneWidget);
    expect(find.text('8.7 / 10'), findsOneWidget);
    expect(find.text('绿鹭'), findsOneWidget);
    expect(repo.reads, 1);
    await tester.drag(info, const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(tester.getRect(photo), before);
    expect(tester.getTopLeft(panel).dy, lessThan(before.bottom));
    await tap(tester, find.text('收起'));
    expect(tester.getTopLeft(panel).dy, closeTo(originalOffset, 1));
    expect(tester.getRect(photo), before);
  });
  testWidgets('changing from focused bird to a tiny target clears the crop and probabilities only', (tester) async {
    final snapshot = MultiBirdSnapshot.fromJson(fixtureValue('snapshot_explicit_score'));
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: snapshot);
    await pump(tester, repo, width: 320, height: 568, scale: 1.5);
    await tap(tester, find.text('详细指标'));
    await tap(tester, find.text('看这只'));
    expect(inspection(tester).focusSelected, isTrue);
    await tap(tester, find.byKey(ValueKey('multibird-selector-${snapshot.subjects.last.id}')));
    expect(inspection(tester).focusSelected, isFalse);
    expect(find.byKey(const ValueKey('photo-metrics-focus')), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('目标过小，暂时无法识别'), findsOneWidget);
    expect(find.text('8.7 / 10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('box toggle hides frames but leaves number selection available', (tester) async {
    await pump(tester, DetailReadRepository());
    final toggle = find.byKey(const ValueKey('multibird-box-toggle'));
    final enlarge = find.byKey(const ValueKey('multibird-enlarge'));
    expect(tester.getCenter(toggle).dy, closeTo(tester.getCenter(enlarge).dy, 1));
    expect(tester.getTopRight(toggle).dx, lessThan(tester.getTopLeft(enlarge).dx));
    await tester.tap(toggle);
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
    expect(find.text('点选鸟框或下方编号查看结果'), findsNothing);
    expect(find.text('查看候选'), findsNothing);
    expect(find.text('隐藏鸟框'), findsOneWidget);
    final unsupported = DetailReadRepository()..value = const MultiBirdReadResult(source: MultiBirdReadSource.unsupported);
    await pump(tester, unsupported);
    expect(find.text('旧详情内容'), findsOneWidget);
  });
  for (final entry in {'snapshot_zero': '这张没发现鸟', 'snapshot_detection_processing': '还在识别', 'snapshot_detection_failed': '这次没识别出来'}.entries) {
    final id = entry.key;
    testWidgets('detection state $id is not conflated with other empty states', (tester) async {
      final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: MultiBirdSnapshot.fromJson(fixtureValue(id)));
      await pump(tester, repo);
      expect(find.text('这张照片未检测到鸟'), id == 'snapshot_zero' ? findsOneWidget : findsNothing);
      expect(find.text('本图 0 个候选目标'), findsNothing);
      final link = find.byKey(const ValueKey('multibird-metrics-link'));
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-metrics-candidates')), findsNothing);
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
    await tap(tester, find.byKey(const ValueKey('multibird-enlarge')));
    expect(inspection(tester).focusSelected, isFalse);
    expect(find.text('看这只'), findsNothing);
    expect(find.byKey(const ValueKey('multibird-image-mismatch')), findsOneWidget);
  });
  testWidgets('large picture starts on the selected bird and preserves it through comparison and return', (tester) async {
    await pump(tester, DetailReadRepository());
    final second = testSnapshot().subjects[1].id;
    await tap(tester, find.byKey(ValueKey('multibird-selector-$second')));
    await tap(tester, find.byKey(const ValueKey('multibird-enlarge')));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('第 2 只鸟'), findsOneWidget);
    expect(inspection(tester).focusSelected, isTrue);
    await tap(tester, find.text('看原图'));
    expect(inspection(tester).focusSelected, isFalse);
    expect(find.byKey(ValueKey('multibird-box-$second')), findsOneWidget);
    expect(onPhoto(find.text('2')), findsOneWidget);
    expect(find.byKey(ValueKey('multibird-box-${testSnapshot().subjects.first.id}')), findsNothing);
    await tap(tester, find.text('看这只'));
    expect(inspection(tester).focusSelected, isTrue);
    await tap(tester, find.byTooltip('返回'));
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '池鹭');
  });
  testWidgets('portrait metrics preserves the original framing choice when opened in full view', (tester) async {
    final snapshot = MultiBirdSnapshot.fromJson(fixtureValue('snapshot_upright_portrait'));
    final repo = DetailReadRepository()..value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: snapshot);
    await pump(tester, repo, bytes: portrait);
    await tap(tester, find.byKey(const ValueKey('multibird-metrics-link')));
    expect(inspection(tester).focusSelected, isFalse);
    await tap(tester, find.text('看这只'));
    expect(inspection(tester).focusSelected, isTrue);
    await tap(tester, find.text('看原图'));
    final primary = snapshot.primarySubjectId;
    expect(find.byKey(ValueKey('multibird-box-$primary')), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('multibird-enlarge')));
    expect(inspection(tester).focusSelected, isFalse);
    await tap(tester, find.text('看这只'));
    expect(inspection(tester).focusSelected, isTrue);
    await tap(tester, find.byTooltip('返回'));
    expect(inspection(tester).focusSelected, isFalse);
  });
  testWidgets('a small unclassified target stays on the original in metrics and crops in the viewer', (tester) async {
    final snapshot = testSnapshot();
    final subject = snapshot.subjects.last;
    await pump(tester, DetailReadRepository());
    await tap(tester, find.byKey(ValueKey('multibird-selector-${subject.id}')));
    await tap(tester, find.byKey(const ValueKey('multibird-metrics-link')));
    expect(inspection(tester).focusSelected, isFalse);
    expect(find.text('看这只'), findsNothing);
    expect(find.text('目标过小，暂时无法识别'), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-metrics-candidates')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('multibird-enlarge')));
    expect(inspection(tester).focusSelected, isTrue);
  });
  testWidgets('new recognition revisions invalidate the viewer target even when its ID is reused', (tester) async {
    final refreshes = StreamController<void>.broadcast();
    addTearDown(refreshes.close);
    final repo = DetailReadRepository();
    await pump(tester, repo, refreshes: refreshes.stream);
    await tap(tester, find.byKey(const ValueKey('multibird-enlarge')));
    expect(inspection(tester).focusSelected, isTrue);
    repo.value = MultiBirdReadResult(
      source: MultiBirdReadSource.remote,
      snapshot: testSnapshot(revision: 'replacement', photoVersion: 13),
    );
    refreshes.add(null);
    await tester.pumpAndSettle();
    expect(find.text('识别结果已更新，请返回照片重新选鸟'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsNothing);
    await tap(tester, find.text('返回照片'));
    expect(find.byKey(const ValueKey('multibird-enlarge')), findsOneWidget);
  });
  for (final width in [320.0, 390.0, 426.0]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('read-only layout fits ${width}dp at ${scale}x', (tester) async {
        await pump(tester, DetailReadRepository(), width: width, scale: scale);
        await tester.ensureVisible(find.byKey(const ValueKey('multibird-metrics-link')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('multibird-metrics-link')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('候选鸟种'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
