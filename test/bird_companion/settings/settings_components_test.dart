import 'package:aves/bird_companion/app/theme/app_theme.dart';
import 'package:aves/bird_companion/features/settings/presentation/bird_settings_controller.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/display_settings_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/photo_settings_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_controls.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('all sort labels fit photo settings and display reset leaves the order intact', (tester) async {
    final controller = BirdSettingsController();
    addTearDown(controller.dispose);
    await tester.binding.setSurfaceSize(const Size(360, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final scale in [1.0, 1.35]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: PhotoSettingsPage(controller: controller),
        ),
      );
      for (final order in BirdPhotoSortOrder.values) {
        controller.setSortOrder(order);
        await tester.pumpAndSettle();
        final label = tester.getRect(find.text(order.label));
        final frame = tester.getRect(find.byKey(const Key('photo-sort')));
        expect(label.bottom, lessThanOrEqualTo(frame.bottom), reason: order.label);
        expect(label.right, lessThanOrEqualTo(frame.right), reason: order.label);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: DisplaySettingsPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('默认照片排序'), findsNothing);
      controller.setAutoAdvance(false);
      await tester.pumpAndSettle();
      if (find.byKey(const Key('display-reset')).hitTestable().evaluate().isEmpty) {
        await tester.drag(find.byType(ListView), const Offset(0, -360));
        await tester.pumpAndSettle();
      }
      final reset = find.byKey(const Key('display-reset'));
      expect(reset.hitTestable(), findsOneWidget);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(controller.autoAdvance, isTrue);
      expect(controller.sortOrder, BirdPhotoSortOrder.values.last);
      // Don't carry the reset confirmation over the next scale's controls.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('settings typography uses a local font without changing the app theme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const BirdSettingsScaffold(
          title: '设备详情',
          body: BirdSettingsRow(title: '存储设备', subtitle: '可用 338 GB'),
        ),
      ),
    );
    TextStyle rendered(String text) => tester
        .widget<RichText>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        )
        .text
        .style!;
    expect(rendered('设备详情').color, const Color(0xFF1C1C1E));
    expect(rendered('设备详情').fontWeight, FontWeight.w700);
    expect(rendered('设备详情').fontSize, 24);
    expect(rendered('存储设备').fontSize, 20);
    expect(rendered('可用 338 GB').fontSize, 17);
    expect(Theme.of(tester.element(find.text('存储设备'))).textTheme.bodyMedium?.fontSize, 18);
    expect(rendered('存储设备').fontWeight, FontWeight.w500);
    expect(rendered('存储设备').color, const Color(0xFF202124));
    expect(rendered('可用 338 GB').color, const Color(0xFF4D5257));
    expect(rendered('可用 338 GB').fontWeight, FontWeight.w400);
    for (final text in ['设备详情', '存储设备', '可用 338 GB']) {
      expect(rendered(text).fontFamily, 'NotoSansSCSettings');
    }
    expect(AppTheme.light().textTheme.bodyMedium?.fontFamily, isNot('NotoSansSCSettings'));
  });

  testWidgets('single-line settings center both the label and the value vertically', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: BirdSettingsRow(
            title: '电量',
            trailing: Expanded(child: Text('78%', textAlign: TextAlign.end)),
          ),
        ),
      ),
    );
    final row = tester.getRect(find.byType(InkWell));
    expect(row.height, greaterThanOrEqualTo(48));
    for (final value in ['电量', '78%']) {
      expect(tester.getCenter(find.text(value)).dy, closeTo(row.center.dy, 1));
    }
    tester.platformDispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('78%')).dy, closeTo(tester.getCenter(find.text('电量')).dy, 1));
  });

  test('settings controller exposes approved defaults and updates values', () {
    final controller = BirdSettingsController();
    addTearDown(controller.dispose);

    expect(controller.gridColumns, 4);
    expect(controller.sortOrder, BirdPhotoSortOrder.newest);
    expect(controller.copyMode, BirdCopyMode.keptAssets);
    expect(controller.reviewExportEnabled, isTrue);

    controller
      ..setGridColumns(5)
      ..setSortOrder(BirdPhotoSortOrder.recommendedFirst)
      ..setCopyMode(BirdCopyMode.batchAllAssets)
      ..setReviewExportEnabled(false);

    expect(controller.gridColumns, 5);
    expect(controller.sortOrder, BirdPhotoSortOrder.recommendedFirst);
    expect(controller.copyMode, BirdCopyMode.batchAllAssets);
    expect(controller.reviewExportEnabled, isFalse);
  });

  test('default photo sorts match the gallery sort protocol', () {
    expect(BirdPhotoSortOrder.values, [
      BirdPhotoSortOrder.newest,
      BirdPhotoSortOrder.qualityDescending,
      BirdPhotoSortOrder.recommendedFirst,
      BirdPhotoSortOrder.confidenceDescending,
    ]);
    expect(
      BirdPhotoSortOrder.values.map((value) => value.querySort),
      [
        'captured_at_desc',
        'score_desc',
        'recommended_desc',
        'confidence_desc',
      ],
    );
  });

  testWidgets('settings scaffold provides a 48dp back target and centered title', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const BirdSettingsScaffold(
          title: '显示设置',
          body: SizedBox.shrink(),
        ),
      ),
    );

    expect(find.text('显示设置'), findsOneWidget);
    final back = tester.getSize(find.byKey(const Key('settings-back')));
    expect(back.width, greaterThanOrEqualTo(48));
    expect(back.height, greaterThanOrEqualTo(48));
    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.systemOverlayStyle?.statusBarIconBrightness, Brightness.dark);
  });

  testWidgets('settings device icon uses the v1 K7 line illustration', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BirdSettingsDeviceIcon())),
    );

    expect(find.byKey(const Key('v1-device-illustration')), findsOneWidget);
    expect(find.bySemanticsLabel('拍鸟伴侣 K7 设备'), findsOneWidget);
    expect(find.byIcon(Icons.router_rounded), findsNothing);
  });
}
