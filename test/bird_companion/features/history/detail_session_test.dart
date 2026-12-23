import 'dart:async';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/features/history/history_api.dart';
import 'package:aves/bird_companion/features/history/detail_session.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_stage_bodies.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Box extends ApiClient {
  int sequence = 8;
  String? file;
  int opens = 0, reads = 0;
  final writes = <Payload>[], prepared = <Payload>[], viewed = <Payload>[];
  final keys = <String>{};
  bool timeout = false;
  Future<Payload> Function()? prepare;
  @override
  Future<Payload> post(String path, {Object? data, String? idempotencyKey, Map<String, String>? headers}) async {
    if (!keys.add(idempotencyKey!)) throw StateError('duplicate key');
    if (path == '${HistoryApi.root}/detail-sessions') {
      opens++;
      return {'viewer_id': 'viewer', 'sequence': sequence};
    }
    if (!path.startsWith('${HistoryApi.root}/detail-sessions/viewer/')) throw StateError(path);
    if (path.endsWith('/viewed')) {
      viewed.add(data as Payload);
      return {};
    }
    if (!path.endsWith('/prepare')) throw StateError(path);
    prepared.add(data as Payload);
    if (prepare != null) return prepare!();
    return {'status': 'ready'};
  }

  @override
  Future<Payload> putJson(String path, {required Object data, required String idempotencyKey}) async {
    if (!keys.add(idempotencyKey)) throw StateError('duplicate key');
    if (!path.endsWith('/viewer/current')) throw StateError(path);
    final body = data as Payload;
    if (body['sequence'] <= sequence) throw StateError('sequence did not advance');
    writes.add(body);
    sequence = body['sequence'];
    file = body['file_id'];
    if (timeout) {
      timeout = false;
      throw const ApiException(message: '', code: 'NETWORK_UNREACHABLE');
    }
    return body;
  }

  @override
  Future<Payload> get(String path, {Payload? queryParameters, Map<String, String>? headers}) async {
    if (!path.endsWith('/viewer')) throw StateError(path);
    reads++;
    return {'file_id': file, 'sequence': sequence};
  }
}

void main() {
  late _Box box;
  late DetailSession session;
  late List<String> reloads, notices;
  const stable = Duration(milliseconds: 600);
  setUp(() {
    box = _Box();
    reloads = [];
    notices = [];
    session = DetailSession(HistoryApi(box, 'k7', () => true), reload: reloads.add, notice: notices.add, visible: () => true);
  });

  testWidgets('reused viewer, fast swipe, decode and close use the correct sequence', (t) async {
    session.show('a');
    session.missing('a');
    await t.pump();
    await t.pump(const Duration(milliseconds: 490));
    session.show('b');
    session.missing('b');
    await t.pump();
    expect(box.prepared, isEmpty);
    await t.pump(stable);
    expect(box.prepared, [
      {'sequence': 10, 'file_id': 'b'},
    ]);
    expect(reloads, ['b']);
    expect(box.viewed, isEmpty);
    session.presented('a');
    await t.pump(stable);
    expect(box.viewed, isEmpty);
    session.presented('b');
    await t.pump(stable);
    expect(box.viewed, box.prepared);
    session.close();
    await t.pump();
    expect(box.writes.last, {'sequence': 11, 'file_id': null});
  });

  testWidgets('late ready never replaces a newer cached image', (t) async {
    final wait = Completer<Payload>();
    box.prepare = () => wait.future;
    session.show('a');
    session.missing('a');
    await t.pump();
    await t.pump(stable);
    session.show('b');
    session.presented('b');
    wait.complete({'state': 'ready'});
    await t.pump();
    await t.pump(stable);
    expect(reloads, isEmpty);
    expect(box.viewed.single['file_id'], 'b');
    session.close();
    await t.pump();
  });

  testWidgets('reconcile timeout, resync stale sequence and wait for queued preview', (t) async {
    box.timeout = true;
    box.prepare = () async {
      if (box.prepared.length == 1) {
        box.sequence = 23;
        throw const ApiException(message: '', code: 'detail_sequence_stale');
      }
      if (box.prepared.length == 2) return {'state': 'queued'};
      return {'status': 'ready'};
    };
    session.show('a');
    session.missing('a');
    await t.pump();
    for (var i = 0; i < 4; i++) {
      await t.pump(stable);
    }
    expect(box.reads, 1);
    expect(box.opens, 2);
    expect(box.sequence, 24);
    expect(reloads, ['a']);
    expect(box.viewed, isEmpty);
    session.close();
    await t.pump();
  });
  for (final entry in {'cache_source_unavailable': '相机卡', 'cache_source_changed': '已变化', 'cache_capacity_blocked': '空间不足'}.entries) {
    testWidgets('${entry.key} keeps the thumbnail, no auto loop or viewed', (t) async {
      box.prepare = () async => throw ApiException(message: '', code: entry.key, statusCode: 409);
      session.show('a');
      session.missing('a');
      await t.pump();
      await t.pump(stable);
      await t.pump(const Duration(seconds: 30));
      expect(notices.last, contains(entry.value));
      expect(box.prepared, hasLength(1));
      expect(box.viewed, isEmpty);
      box.prepare = null;
      session.retry();
      await t.pump();
      await t.pump(stable);
      expect(reloads, ['a']);
      session.close();
      await t.pump();
    });
  }

  test('timestamps and archived copy summary tolerate aliases but never fabricate proof', () {
    final date = DateTime.utc(2026, 12, 19, 8, 33);
    expect(historyTimestamp(date.millisecondsSinceEpoch / 1000 + .41), historyTimestamp(date.toIso8601String()));
    expect(historyTimestamp(null), '时间未知');
    expect(
      copyReceiptSummary({
        'stats': {'copied_files': 8},
        'receipt_integrity': 'verified',
      }),
      contains('8 个文件'),
    );
    expect(copyReceiptSummary({'verified': true, 'receipt_integrity': 'failed'}), contains('验证失败'));
    expect(copyReceiptSummary({'verified': false, 'receipt_integrity': 'verified'}), isNot(contains('已验证')));
  });

  testWidgets('110 photos: 38 recognized, 48 uncertain, 24 skipped, no inferred 62', (t) async {
    for (final n in [38, 0, null]) {
      final batch = BatchSummary(
        id: 'p',
        name: '杭州湾',
        createdAt: DateTime(2026),
        totalFiles: 110,
        analyzedCount: 110,
        reviewCount: 48,
        keepCount: 0,
        discardCount: 0,
        pendingCopyCount: 0,
        copyState: 'idle',
        recognizedCount: n,
        filteredCount: 24,
        previewCount: 0,
        thumbnailCount: 110,
      );
      expect(BatchSummary.fromJson(batch.toJson()).photoSummary, contains('盒子预览 0 张'));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TaskV5NeedsReviewBody(activeBatch: batch, pendingCount: 48, previewPhotos: const [], onOpenRecommended: () {}),
            ),
          ),
        ),
      );
      expect(find.text('62 张'), findsNothing);
      expect(find.text('48 张'), findsOneWidget);
      expect(find.textContaining('已跳过 24 张'), findsOneWidget);
      expect(find.text('${n ?? 110} 张'), findsOneWidget);
    }
  });
}
