import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/gallery_bird_summary_notice.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/photo_tile.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'mb6_support.dart';
import 'support.dart';

void main() {
  Future<void> tile(
    WidgetTester tester,
    MultiBirdSummary? summary, {
    int? version = 12,
    bool cached = false,
    bool selected = false,
    bool rating = true,
    double width = 125,
    double scale = 1,
    VoidCallback? tap,
    VoidCallback? longPress,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                height: 175,
                child: PhotoTile(
                  photo: PhotoSummary(
                    id: 'photo',
                    filename: 'photo.jpg',
                    format: 'JPEG',
                    preview: const PreviewRef(),
                    analysisState: AnalysisState.completed,
                    version: version,
                    rating: const RatingResult(totalScore: 4.7),
                    keepState: 'keep',
                  ),
                  selected: selected,
                  onTap: tap ?? () {},
                  onLongPress: longPress ?? () {},
                  birdSummary: summary,
                  birdSummaryFromCache: cached,
                  showRatingOverlay: rating,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('multi-target badge and primary species preserve photo-level score', (tester) async {
    await tile(tester, summaryFor('photo', 12));
    expect(find.text('多目标 · 4'), findsOneWidget);
    expect(find.text('主鸟 · 白鹭'), findsOneWidget);
    expect(find.text('4.7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('single bird has primary summary without a multi-target badge', (tester) async {
    await tile(tester, summaryFor('photo', 12, count: 1));
    expect(find.text('主鸟 · 白鹭'), findsOneWidget);
    expect(find.textContaining('多目标'), findsNothing);
  });
  for (final id in ['summary_zero', 'summary_pending', 'summary_processing', 'summary_failed']) {
    testWidgets('$id stays distinct on a photo card', (tester) async {
      final raw = fixtureValue(id)..['file_id'] = 'photo';
      await tile(tester, MultiBirdSummary.fromJson(raw));
      expect(
        find.text(switch (id) {
          'summary_zero' => '未检测到鸟',
          'summary_pending' => '待检测',
          'summary_processing' => '检测中',
          _ => '检测失败',
        }),
        findsOneWidget,
      );
      if (id != 'summary_zero') expect(find.text('未检测到鸟'), findsNothing);
    });
  }
  testWidgets('known and unknown truncated totals remain explicit', (tester) async {
    await tile(tester, summaryFor('photo', 12, count: 16, truncated: true, total: 23));
    expect(find.text('多目标 · 23 截断'), findsOneWidget);
    await tile(tester, summaryFor('photo', 12, count: 16, truncated: true));
    expect(find.text('多目标 · ≥16 截断'), findsOneWidget);
  });
  testWidgets('cache state cannot look like a fresh multi-target count', (tester) async {
    await tile(tester, summaryFor('photo', 12), cached: true);
    expect(find.text('缓存 · 多目标 · 4'), findsOneWidget);
  });
  testWidgets('stale version, missing version, wrong photo and legacy suppress badges', (tester) async {
    await tile(tester, summaryFor('photo', 13));
    expect(find.textContaining('多目标'), findsNothing);
    await tile(tester, summaryFor('photo', 12), version: null);
    expect(find.textContaining('多目标'), findsNothing);
    await tile(tester, summaryFor('other', 12));
    expect(find.textContaining('多目标'), findsNothing);
    final legacy = Map<String, dynamic>.from((fixtureValue('summary_page_mixed')['data'] as Map)['items'][2] as Map)..addAll({'file_id': 'photo', 'photo_version': 12});
    await tile(tester, MultiBirdSummary.fromJson(legacy));
    expect(find.textContaining('多目标'), findsNothing);
    expect(find.text('4.7'), findsOneWidget);
  });
  testWidgets('badge shares the original photo tap and long-press selection target', (tester) async {
    var taps = 0, selections = 0;
    await tile(tester, summaryFor('photo', 12), tap: () => taps++, longPress: () => selections++);
    await tester.tapAt(tester.getCenter(find.text('多目标 · 4')));
    await tester.longPressAt(tester.getCenter(find.text('多目标 · 4')));
    expect(taps, 1);
    expect(selections, 1);
  });
  testWidgets('selection check and count survive hidden rating overlays', (tester) async {
    await tile(tester, summaryFor('photo', 12), selected: true, rating: false);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.text('多目标 · 4'), findsOneWidget);
    expect(find.text('4.7'), findsNothing);
  });
  testWidgets('narrow cards and large text do not overflow their layout', (tester) async {
    for (final width in [54.0, 90.0, 200.0]) {
      await tile(tester, summaryFor('photo', 12, species: '很长的主鸟名称' * 12), width: width, scale: 2);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('narrow badge starts with its count and score never overlaps the status label', (tester) async {
    await tile(tester, summaryFor('photo', 12), width: 90);
    expect(find.text('4目标'), findsOneWidget);
    final score = tester.getRect(find.text('4.7'));
    final status = tester.getRect(find.text('需要确认'));
    final species = tester.getRect(find.text('主鸟 · 白鹭'));
    expect(score.overlaps(status), false);
    expect(score.overlaps(species), false);
  });
  testWidgets('failed or missing summaries offer refresh rather than a fake zero', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GalleryBirdSummaryNotice(
            state: const GalleryState(birdSummaryStatus: GalleryBirdSummaryStatus.failed),
            onRetry: () => retries++,
          ),
        ),
      ),
    );
    expect(find.textContaining('暂不可用'), findsOneWidget);
    expect(find.text('未检测到鸟'), findsNothing);
    await tester.tap(find.text('刷新'));
    expect(retries, 1);
  });
}
