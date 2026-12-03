import 'dart:async';

import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/copy/data/copy_api.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_config_cubit.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_confirmation_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_copy_environment.dart';

Widget _page(CopyConfigState state) => MaterialApp(
  home: CopyContentStep(
    state: state,
    onBack: () {},
    onScopeSelected: (_) {},
    onSourceSelected: (_) {},
    onTargetSelected: (_) {},
    onPairPolicySelected: (_) {},
    onConflictSelected: (_) {},
    onReviewExportChanged: (_) {},
    onEmbedChanged: (_) {},
    onSaveDefaults: () {},
    onNext: () {},
  ),
);

void main() {
  testWidgets('B2 initial unknown device state does not claim physical absence', (tester) async {
    await tester.pumpWidget(_page(const CopyConfigState(scope: CopyScope.batchAllAssets, loadingDevices: false, devicesFresh: false)));
    expect(find.text('源设备状态暂时无法确认，请重新检测'), findsOneWidget);
    expect(find.text('目标设备状态暂时无法确认，请重新检测'), findsOneWidget);
    expect(find.text('没有可用于复制的源设备'), findsNothing);
    expect(find.text('没有可用的目标设备，请检查盒子外接存储'), findsNothing);
  });

  testWidgets('B2 successful read with no target retains the real source and only reports target absence', (tester) async {
    await tester.pumpWidget(_page(CopyConfigState(scope: CopyScope.batchAllAssets, loadingDevices: false, devicesFresh: true, devices: [b3Device('source', source: true, target: false)], sourceMediaId: 'source')));
    expect(find.text('没有可用于复制的源设备'), findsNothing);
    expect(find.text('没有可用的目标设备，请检查盒子外接存储'), findsOneWidget);
  });

  testWidgets('B2 stale retained devices display the cache label', (tester) async {
    await tester.pumpWidget(_page(CopyConfigState(scope: CopyScope.batchAllAssets, loadingDevices: false, devicesFresh: false, devices: [b3Device('source', source: true, target: false)])));
    expect(find.byKey(const Key('copy-devices-cached')), findsOneWidget);
  });

  test('B2 old-session devices response cannot enter the current device cache', () async {
    final client = _DelayedApi()..configure(Uri.parse('http://192.0.2.10:8080'));
    addTearDown(client.dispose);
    final work = CopyApi(client).devices();
    final rejected = expectLater(work, throwsA(isA<ApiException>().having((e) => e.code, 'code', 'COPY_SESSION_CHANGED')));
    client.configure(Uri.parse('http://192.0.2.20:8080'));
    client.result.complete({'devices': []});
    await rejected;
  });
}

class _DelayedApi extends ApiClient {
  final result = Completer<Map<String, dynamic>>();
  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? queryParameters, Map<String, String>? headers}) => result.future;
}
