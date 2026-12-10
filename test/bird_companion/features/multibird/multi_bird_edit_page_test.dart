import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aves/bird_companion/app/theme/app_theme.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_edit_page.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_history_page.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_detail_section.dart';
import 'mb4_support.dart';
import 'support.dart';

const _photo = PhotoDetail(
  summary: PhotoSummary(id: 'test-file', filename: 'PHOTO.JPG', format: 'JPEG', preview: PreviewRef(), analysisState: AnalysisState.completed),
);
void main() {
  Future<void> open(WidgetTester tester, ActionRepository repo, {double width = 390, double scale = 1, Future<List<SpeciesCandidate>> Function(String)? search, Stream<String?>? devices, ValueChanged<MultiBirdEditOutcome?>? result}) async {
    await tester.binding.setSurfaceSize(Size(width, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final outcome = await Navigator.of(context).push<MultiBirdEditOutcome>(
                  MaterialPageRoute(
                    builder: (_) => MultiBirdEditPage(repository: repo, actions: repo, snapshot: repo.value, subjectId: repo.value.subjects[1].id, photo: _photo, searchSpecies: search, devices: devices),
                  ),
                );
                result?.call(outcome);
              },
              child: const Text('打开编辑'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开编辑'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    if (target.evaluate().isEmpty) await tester.scrollUntilVisible(target, 250, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String text) async {
    final field = find.byType(TextField);
    if (field.evaluate().isEmpty) await tester.scrollUntilVisible(field, 220, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await tester.enterText(field, text);
  }

  testWidgets('C1 saves only selected bird; no photo tags or score form', (tester) async {
    final repo = ActionRepository();
    MultiBirdEditOutcome? result;
    await open(tester, repo, result: (v) => result = v);
    expect(find.text('正在修改 2 号鸟'), findsOneWidget);
    expect(find.text('人工标签'), findsNothing);
    expect(find.text('稍后再定'), findsNothing);
    await enter(tester, '自由鸟名');
    await tap(tester, find.byKey(const ValueKey('multibird-save-decision')));
    expect(result!.result, isNotNull);
    expect(repo.submitted.single.subjectId, testSnapshot().subjects[1].id);
    expect(repo.submitted.single.speciesId, isNull);
    expect(repo.submitted.single.species, '自由鸟名');
    expect(tester.takeException(), isNull);
  });
  testWidgets('unsaved back requires a choice and cancellation preserves draft', (tester) async {
    final repo = ActionRepository();
    await open(tester, repo);
    await enter(tester, '未保存');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('返回照片？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '未保存');
    expect(repo.submitted, isEmpty);
  });
  testWidgets('unknown result locks input, retains original key and remains resumable on back', (tester) async {
    final repo = ActionRepository()..decideWith = (_) async => throw const ApiException(message: 'timeout');
    await open(tester, repo);
    await enter(tester, '夜鹭');
    await tap(tester, find.byKey(const ValueKey('multibird-save-decision')));
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    final key = repo.submitted.single.key;
    await tap(tester, find.byKey(const ValueKey('multibird-retry-decision')));
    expect(repo.submitted.last.key, key);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('不会自动发送'), findsOneWidget);
  });
  testWidgets('restore AI requires confirmation and clears both species fields', (tester) async {
    final repo = ActionRepository()..value = receiptFor(intentFor()).snapshot;
    await open(tester, repo);
    await tap(tester, find.byKey(const ValueKey('multibird-restore-ai')));
    expect(repo.submitted, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, '恢复 AI'));
    await tester.pumpAndSettle();
    expect(repo.submitted.single.species, isNull);
    expect(repo.submitted.single.speciesId, isNull);
  });
  testWidgets('stale dictionary search cannot replace the current query or attach an obsolete ID', (tester) async {
    final repo = ActionRepository();
    final first = Completer<List<SpeciesCandidate>>(), second = Completer<List<SpeciesCandidate>>();
    await open(tester, repo, search: (q) => q == '第一' ? first.future : second.future);
    await enter(tester, '第一');
    await tester.pump(const Duration(milliseconds: 400));
    await enter(tester, '第二');
    await tester.pump(const Duration(milliseconds: 400));
    second.complete(const [SpeciesCandidate(name: '第二结果', speciesId: 'second', confidence: 1)]);
    await tester.pumpAndSettle();
    first.complete(const [SpeciesCandidate(name: '过期结果', speciesId: 'old', confidence: 1)]);
    await tester.pumpAndSettle();
    expect(find.text('过期结果'), findsNothing);
    await tap(tester, find.text('第二结果'));
    await enter(tester, '第二结果改名');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('multibird-save-decision')));
    expect(repo.submitted.single.speciesId, isNull);
  });
  testWidgets('device ABA disables old editor even after original device returns', (tester) async {
    final devices = StreamController<String?>.broadcast();
    addTearDown(devices.close);
    final repo = ActionRepository();
    await open(tester, repo, devices: devices.stream);
    devices.add('other');
    await tester.pumpAndSettle();
    devices.add('test-box-a');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(repo.submitted, isEmpty);
  });
  for (final width in [320.0, 390.0, 426.0]) {
    testWidgets('editor fits ${width}dp with 1.5x text', (tester) async {
      await open(tester, ActionRepository(), width: width, scale: 1.5);
      await tap(tester, find.byKey(const ValueKey('multibird-save-decision')));
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('detail returns to selected stable bird after online save', (tester) async {
    final repo = ActionRepository();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListView(
            children: [MultiBirdDetailSection(repository: repo, projectId: 'test-project', photo: _photo, photoVersion: 12, legacyContent: const Text('旧页面'), photoActions: const Text('照片操作'), moreInformation: const SizedBox())],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(ValueKey('multibird-selector-${repo.value.subjects[1].id}')));
    await tap(tester, find.byKey(const ValueKey('multibird-edit-current')));
    await enter(tester, '夜鹭');
    await tap(tester, find.byKey(const ValueKey('multibird-save-decision')));
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-target'))).data, contains('2 号'));
    expect(tester.widget<Text>(find.byKey(const ValueKey('multibird-current-species'))).data, '夜鹭');
    expect(find.text('人工修正'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('history uses one high-water window and keeps old revision labels', (tester) async {
    final repo = ActionRepository()..historyWith = (after, through) async => historyFixture(after == 0 ? 'history_has_more' : 'history_second_page');
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBirdHistoryPageView(actions: repo, deviceId: 'test-box-a', projectId: 'test-project', fileId: 'test-file'),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('加载更多'));
    expect(repo.queries.last, (after: 1, through: 2));
    expect(find.textContaining('修改时识别版本'), findsNWidgets(2));
  });
  testWidgets('expired history requires explicit new window and is never shown as empty', (tester) async {
    final repo = ActionRepository()..historyWith = (_, _) async => throw const ApiException(message: 'expired', statusCode: 410);
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBirdHistoryPageView(actions: repo, deviceId: 'test-box-a', projectId: 'test-project', fileId: 'test-file'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂无逐鸟修改记录'), findsNothing);
    expect(find.textContaining('历史窗口已过期'), findsOneWidget);
    repo.historyWith = null;
    await tap(tester, find.text('重新加载'));
    expect(repo.queries.last, (after: 0, through: null));
    expect(find.textContaining('人工修正'), findsOneWidget);
  });
  testWidgets('history rejects repeated operation IDs across pages', (tester) async {
    final repo = ActionRepository()
      ..historyWith = (after, through) async {
        if (after == 0) return historyFixture('history_has_more');
        final json = Map<String, dynamic>.from(fixtureValue('history_second_page')['data'] as Map);
        (json['items'] as List)[0]['operation_id'] = 'fixture-server-operation-001';
        return MultiBirdHistoryPage.fromJson(json);
      };
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBirdHistoryPageView(actions: repo, deviceId: 'test-box-a', projectId: 'test-project', fileId: 'test-file'),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('加载更多'));
    expect(find.textContaining('暂时无法读取逐鸟历史'), findsOneWidget);
    expect(find.textContaining('恢复 AI'), findsNothing);
  });
}
