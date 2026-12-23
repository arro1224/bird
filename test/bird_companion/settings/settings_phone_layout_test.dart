import 'dart:io';

import 'package:aves/bird_companion/features/review/presentation/widgets/photo_filmstrip.dart';

import 'package:aves/bird_companion/app/theme/app_theme.dart';
import 'package:aves/bird_companion/features/settings/presentation/bird_settings_controller.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/copy_backup_settings_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/display_settings_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/help_center_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/network_diagnostics_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/system_logs_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_showcase_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/device_details_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/photo_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _phoneSize = Size(426, 923);

void main() {
  setUpAll(() async {
    await _loadFont(
      'Noto Sans SC',
      'test/bird_companion/goldens/fonts/NotoSansSC-Settings.ttf',
    );
    await _loadFont(
      'MaterialIcons',
      'test/bird_companion/goldens/fonts/MaterialIcons-Settings.otf',
    );
  });

  testWidgets('narrow phone with enlarged text keeps controls accessible and technical detail optional', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = BirdSettingsController();
    addTearDown(controller.dispose);
    Future<void> open(Widget page) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: page,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: page.runtimeType.toString());
    }

    Future<void> reveal(Finder finder) async {
      await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(finder.hitTestable(), findsOneWidget);
    }

    await open(const SettingsShowcasePage(embedded: true));
    await reveal(find.byKey(const Key('showcase-help-center')));
    await open(DeviceDetailsPage(controller: controller));
    final technical = find.byKey(const Key('device-technical-details'));
    await reveal(technical);
    await tester.tap(technical);
    await tester.pumpAndSettle();
    await reveal(find.text('连接安全'));
    await open(DisplaySettingsPage(controller: controller));
    await reveal(find.byKey(const Key('display-reset')));
    await open(const HelpCenterPage());
    await reveal(find.text('查看用户指南'));
    await open(PhotoSettingsPage(controller: controller));
    await reveal(find.byKey(const Key('photo-default-filter')));
    await open(CopyBackupSettingsPage(controller: controller));
    final marks = find.byKey(const Key('copy-mark-details'));
    expect(find.textContaining('XMP'), findsNothing);
    await reveal(marks);
    await tester.tap(marks);
    await tester.pumpAndSettle();
    expect(find.textContaining('XMP'), findsOneWidget);
    await reveal(find.byKey(const Key('copy-naming-policy')));
    await open(const NetworkDiagnosticsPage());
    expect(find.text('手机与盒子'), findsNothing);
    final details = find.byKey(const Key('network-details'));
    await reveal(details);
    await tester.tap(details);
    await tester.pumpAndSettle();
    await reveal(find.text('状态更新'));
  });

  testWidgets('display options stay beside their labels at standard phone width', (tester) async {
    final controller = BirdSettingsController();
    addTearDown(controller.dispose);
    await _pumpPhone(tester, DisplaySettingsPage(controller: controller));
    for (final pair in {'每行照片数': '4列', '连拍小图大小': '中'}.entries) {
      final label = tester.getCenter(find.text(pair.key));
      final choice = tester.getCenter(find.text(pair.value));
      expect(choice.dx, greaterThan(label.dx));
      expect(choice.dy, closeTo(label.dy, 2));
    }
    await tester.tap(find.text('5列'));
    await tester.pumpAndSettle();
    expect(controller.gridColumns, 5);
    await tester.tap(find.text('大'));
    await tester.pumpAndSettle();
    expect(controller.thumbnailSize.label, '大');
  });

  testWidgets('burst size changes the filmstrip, leaves album alone and resets to medium', (tester) async {
    final controller = BirdSettingsController();
    addTearDown(controller.dispose);
    await _pumpPhone(tester, DisplaySettingsPage(controller: controller));
    final album = find.byKey(const Key('display-album-preview'));
    final original = tester.getSize(album);
    final frames = find.byType(PhotoFilmstripFrame);
    final medium = tester.getSize(frames.first);
    expect(medium.height, 48);
    for (final option in ['小', '大']) {
      await tester.tap(find.text(option));
      await tester.pumpAndSettle();
      final shots = find.descendant(of: frames, matching: find.byType(Image));
      final sources = tester.widgetList<Image>(shots).map((image) => (image.image as AssetImage).assetName);
      expect(sources.toSet(), hasLength(frames.evaluate().length));
      expect(find.descendant(of: frames, matching: find.byType(Opacity)), findsNothing);
      final size = tester.getSize(frames.first);
      expect(size.height, option == '小' ? 40 : 66);
      expect(size.width, option == '小' ? lessThan(medium.width) : greaterThan(medium.width));
      expect(tester.getSize(album), original);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text('保留或弃用后自动翻页'));
    await tester.pumpAndSettle();
    expect(controller.autoAdvance, isFalse);
    await tester.tap(find.byKey(const Key('display-reset')));
    await tester.pumpAndSettle();
    expect(controller.autoAdvance, isTrue);
    expect(tester.getSize(frames.first), medium);
  });

  testWidgets('album preview follows columns, marks and reset without loading user photos', (tester) async {
    final controller = BirdSettingsController();
    addTearDown(controller.dispose);
    await _pumpPhone(tester, DisplaySettingsPage(controller: controller));
    final preview = find.byKey(const Key('display-album-preview'));
    final images = find.descendant(of: preview, matching: find.byType(Image));
    Finder mark(String state) => find.descendant(of: preview, matching: find.byKey(ValueKey('photo-status-$state')));
    const states = ['keep', 'pending', 'discard', 'featured', 'keep'];
    expect(images, findsNWidgets(4));
    expect(tester.widgetList<Image>(images).map((image) => (image.image as AssetImage).assetName.split('/').last), ['kingfisher.webp', 'sandpiper.webp', 'warbler.webp', 'egret.webp']);
    final original = tester.getSize(images.first);
    expect(original.width / original.height, closeTo(.78, .001));
    expect(tester.getTopLeft(images.at(1)).dx - tester.getTopRight(images.first).dx, closeTo(6, .01));
    for (final count in [3, 5]) {
      await tester.tap(find.text('$count列'));
      await tester.pumpAndSettle();
      expect(images, findsNWidgets(count));
      expect(tester.widgetList<Image>(images).map((image) => image.image).toSet(), hasLength(count));
      expect(tester.getSize(images.first).width, count == 3 ? greaterThan(original.width) : lessThan(original.width));
      expect(tester.getTopLeft(images.first).dy, tester.getTopLeft(images.last).dy);
      for (final state in states.toSet()) {
        expect(mark(state), findsNWidgets(states.take(count).where((value) => value == state).length));
      }
    }
    await tester.tap(find.byKey(const Key('display-rating-overlay')));
    await tester.pumpAndSettle();
    for (final state in states.toSet()) {
      expect(mark(state), findsNothing);
    }
    expect(find.text('4.8'), findsNothing);
    expect(images, findsNWidgets(5));
    await tester.tap(find.byKey(const Key('display-reset')));
    await tester.pumpAndSettle();
    expect(images, findsNWidgets(4));
    for (final state in states.toSet()) {
      expect(mark(state), findsOneWidget);
    }
    expect(find.text('4.8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('approved display and copy actions are visible on first phone screen', (
    tester,
  ) async {
    final controller = BirdSettingsController();
    addTearDown(controller.dispose);

    await _pumpPhone(
      tester,
      DisplaySettingsPage(controller: controller),
    );
    _expectInFirstScreen(tester, find.byKey(const Key('display-reset')));

    await _pumpPhone(
      tester,
      CopyBackupSettingsPage(controller: controller),
    );
    _expectInFirstScreen(tester, find.text('默认复制范围'));
  });

  testWidgets('approved support page endings are visible on first phone screen', (
    tester,
  ) async {
    await _pumpPhone(tester, const NetworkDiagnosticsPage());
    _expectInFirstScreen(
      tester,
      find.byKey(const Key('network-recheck')),
    );

    await _pumpPhone(tester, const SystemLogsPage());
    await tester.scrollUntilVisible(
      find.byKey(const Key('logs-export-package')),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('logs-export-package')), findsOneWidget);

    await _pumpPhone(tester, const HelpCenterPage());
    final search = find.byKey(const Key('help-search'));
    _expectInFirstScreen(tester, search);
    final left = tester.getTopLeft(search).dx;
    for (final label in ['常见问题', '连接不上设备', '更多帮助', '整理问题描述']) {
      expect(tester.getTopLeft(find.text(label)).dx, closeTo(left, 1));
    }
    await tester.enterText(search, '相机卡');
    await tester.pumpAndSettle();
    expect(find.text('搜索结果'), findsOneWidget);
    expect(find.text('读不到相机卡'), findsOneWidget);
    expect(find.text('连接不上设备'), findsNothing);
  });
}

Future<void> _pumpPhone(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = _phoneSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light().copyWith(
        textTheme: AppTheme.light().textTheme.apply(
          fontFamily: 'Noto Sans SC',
        ),
      ),
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _loadFont(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

void _expectInFirstScreen(WidgetTester tester, Finder finder) {
  expect(finder, findsOneWidget);
  expect(tester.getBottomRight(finder).dy, lessThanOrEqualTo(_phoneSize.height));
}
