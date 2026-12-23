import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/theme/app_theme.dart';
import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/features/batches/domain/batch_page.dart';
import 'package:aves/bird_companion/features/batches/presentation/batch_list_page.dart';
import 'package:aves/bird_companion/features/history/history_api.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_showcase_page.dart';
import 'package:aves/bird_companion/simulation/mock_history.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../nov18_navigation_test_support.dart';
import '../../nov18_repair_test_support.dart';

const _first = 'mock-batch-history-01', _protected = 'mock-batch-history-02', _busy = 'mock-batch-history-03';

class _HistoryClient extends ApiClient {
  _HistoryClient(this.history);
  final MockHistory history;
  final projects = [
    for (final (id, name) in [(_first, '杭州湾湿地'), (_protected, '鄱阳湖'), (_busy, '江苏盐城湿地')]) {...B4Batches.batch.toJson(), 'project_id': id, 'name': name, 'state': id == _busy ? 'analyzing' : 'completed'},
  ];

  Payload request(String method, String path, Object? data) {
    expect(path, startsWith('${HistoryApi.root}/'));
    final (status, result) = history.handle(method, path.substring(HistoryApi.root.length + 1), data as Payload? ?? {}, projects);
    expect(status, inInclusiveRange(200, 299), reason: '$path $result');
    return result;
  }

  @override
  Future<Payload> get(String path, {Payload? queryParameters, Map<String, String>? headers}) async => request('GET', path, null);
  @override
  Future<Payload> post(String path, {Object? data, String? idempotencyKey, Map<String, String>? headers}) async => request('POST', path, data);
}

class _Batches extends B4Batches {
  _Batches(this.client);
  final _HistoryClient client;
  @override
  Future<BatchSummary?> current() async => (await page()).items.firstOrNull;
  @override
  Future<BatchPage> page({String? state, String? sort, String? cursor}) async => BatchPage(
    items: [
      for (final p in client.projects)
        if (!client.history.hidden(p['project_id'])) BatchSummary.fromJson(p),
    ],
    hasMore: false,
  );
}

class _Cache extends RepairMemoryCache {
  final invalidated = <String>{};
  @override
  Iterable<String> cachedBatchIds(String device) => const [];
  @override
  Future<void> invalidateDeletedRecords(String device, Set<String> projects) async => invalidated.addAll(projects);
}

class _Dependencies extends B4Dependencies {
  _Dependencies(this._client);
  final _HistoryClient _client;
  late final _batches = _Batches(_client);
  final _cache = _Cache();

  @override
  _HistoryClient get apiClient => _client;
  @override
  _Batches get batchRepository => _batches;
  @override
  _Cache get cache => _cache;
}

void main() {
  for (final deleting in [true, false]) {
    testWidgets(deleting ? 'Album skips busy records and deletes only after consent' : 'Device requires consent for protected previews and preserves the record', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final history = MockHistory(tester.binding.clock.now);
      final deps = _Dependencies(_HistoryClient(history));
      addTearDown(deps.close);
      const channel = MethodChannel('bird_companion/secure_session');
      String? journal;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return journal;
        journal = call.method == 'write' ? call.arguments['payload'] as String : null;
        return null;
      });
      await tester.pumpWidget(
        BirdCompanionScope(
          dependencies: deps,
          child: MaterialApp(theme: AppTheme.light(), home: deleting ? const BatchListPage() : const SettingsShowcasePage(embedded: true)),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      if (deleting) {
        await tap(find.text('全部拍摄'));
        await tap(find.byKey(const Key('manage-history')));
        await tap(find.text('杭州湾湿地'));
        await tap(find.text('江苏盐城湿地'));
        await tap(find.text('核对删除范围'));
      } else {
        await tap(find.byKey(const Key('showcase-history-storage')));
        final links = [
          for (final title in ['定期清理预览图', '保护预览图免于自动清理', '清理记录', '已删记录的复制摘要']) find.ancestor(of: find.text(title), matching: find.byType(ListTile)),
        ];
        await tester.ensureVisible(links.last);
        await tester.pumpAndSettle();
        for (var index = 1; index < links.length; index++) {
          expect(tester.getTopLeft(links[index]).dy - tester.getBottomLeft(links[index - 1]).dy, closeTo(1, .1));
        }
        await tap(find.text('选择要清理的放大预览图'));
        await tap(find.text('鄱阳湖'));
        await tap(find.text('核对清理范围'));
      }
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '请先勾选确认范围')).onPressed, isNull);
      expect(history.state['tasks'], isEmpty);
      await tap(find.text(deleting ? '同意跳过无法处理的记录' : '本次也清理受保护的预览图'));
      await tester.tap(find.text(deleting ? '永久删除' : '确认清理'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(deleting ? '删除进度' : '清理进度'), findsOneWidget);
      expect(history.state['tasks'], hasLength(1));
      expect(journal, isNotNull);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text(deleting ? '已删除 1 条拍摄记录' : '已清理 12 张预览图'), findsOneWidget);
      expect(history.state['deleted'], deleting ? [_first] : isEmpty);
      expect(history.state['cleared'], [deleting ? _first : _protected]);
      expect(history.state['protected'], [_protected]);
      expect(deps.cache.invalidated, deleting ? {_first} : isEmpty);
      expect(journal, isNull);
      await tap(find.text('完成'));
      expect(find.text('杭州湾湿地'), deleting ? findsNothing : findsOneWidget);
      expect(find.text('鄱阳湖'), findsOneWidget);
      expect(find.text('江苏盐城湿地'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
