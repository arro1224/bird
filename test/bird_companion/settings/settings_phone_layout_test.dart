import 'dart:io';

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
    expect(find.text('盒子会话'), findsNothing);
    final details = find.byKey(const Key('network-details'));
    await reveal(details);
    await tester.tap(details);
    await tester.pumpAndSettle();
    await reveal(find.text('实时状态更新'));
  });

  testWidgets('display options stay beside their labels at standard phone width', (tester) async {
    final controller = BirdSettingsController();
    addTearDown(controller.dispose);
    await _pumpPhone(tester, DisplaySettingsPage(controller: controller));
    for (final pair in {'每行照片数': '4列', '连拍缩略图大小': '中'}.entries) {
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
    _expectInFirstScreen(tester, find.byKey(const Key('help-support-hours')));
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
