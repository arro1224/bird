import 'dart:convert';
import 'package:aves/bird_companion/features/connection/domain/ble_diagnostic_export.dart';
import 'package:aves/bird_companion/features/connection/presentation/widgets/ble_diagnostic_export_dialog.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('short release timeline distinguishes request, acceptance, timeout and explicit recovery', () {
    final types = ['gatt_release_requested', 'gatt_release_request_accepted', 'controlled_release_disconnect_timeout', 'gatt_release_recovered'];
    final events = [
      for (final type in types)
        <String, dynamic>{
          'trace_id': 'trace',
          'flow_id': 'flow',
          'event_type': type,
          'connection_generation': 4,
          'gatt_instance_id': 2,
          'result_code': type == 'gatt_release_recovered' ? 'adapter_disabled_and_native_absent' : 'test',
        },
      <String, dynamic>{'trace_id': 'other', 'flow_id': 'other', 'event_type': 'gatt_release_confirmed'},
    ];
    final result = BleDiagnosticExport(traceId: 'flow', scans: const [], events: events, generatedAt: DateTime.utc(2026, 10, 21));
    final summary = jsonDecode(result.summaryJson) as Map;
    expect((summary['release_timeline'] as List).map((e) => (e as Map)['event_type']), types);
    expect((jsonDecode(result.fullJson) as Map)['connection_events'], events);
    expect(utf8.encode(result.summaryJson).length, lessThanOrEqualTo(4096));
  });
  BleDiagnosticExport build(List<Map<String, dynamic>> events) => BleDiagnosticExport(
    traceId: 'ble-test-trace',
    scans: const [
      {
        'end_reason': 'timeout',
        'raw_result_count': 3,
        'package_id': 'deckers.thibault.aves.bird.scan.a',
        'scan_flavor': 'birdScanA',
        'build_type': 'debug',
        'app_version_name': '1.14.9',
        'app_version_code': '174',
        'git_commit': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        'apk_sha256': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      },
    ],
    events: events,
    generatedAt: DateTime.utc(2026, 10, 4),
  );

  test('large Unicode trace is lossless, valid JSON and bounded per part', () {
    final events = List.generate(1000, (i) => <String, dynamic>{'event_type': 'event_$i', 'sanitized_message': '鸟🐦\\"\n\u0001' * 100});
    final export = build(events);
    final parts = export.parts.map((s) {
      expect(utf8.encode(s).length, lessThanOrEqualTo(4096));
      return jsonDecode(s) as Map<String, dynamic>;
    }).toList();
    expect(parts.length, greaterThan(1));
    expect(parts.map((e) => e['part']), orderedEquals(List.generate(parts.length, (i) => i + 1)));
    expect(parts.every((e) => e['total_parts'] == parts.length), isTrue);
    final restored = parts.map((e) => e['payload'] as String).join();
    expect(restored, export.fullJson);
    final checksum = sha256.convert(utf8.encode(restored)).toString();
    expect(parts.every((e) => e['full_sha256'] == checksum), isTrue);
    expect((jsonDecode(restored) as Map)['connection_events'], events);
    expect(utf8.encode(export.summaryJson).length, lessThanOrEqualTo(4096));
  });

  test('summary keeps first root error and latest state, explicitly not full evidence', () {
    final export = build([
      {'event_type': 'write_failed', 'gatt_status': 5, 'error_code': 'authentication_required', 'bond_state': 'not_bonded'},
      {'event_type': 'disconnect', 'error_code': 'invalid_state'},
      {'event_type': 'bond_state_changed', 'bond_state': 'bonded'},
    ]);
    final value = jsonDecode(export.summaryJson) as Map;
    expect(value['full_record_included'], isFalse);
    expect(value['retained_event_count'], 3);
    expect(value['build']['package_id'], 'deckers.thibault.aves.bird.scan.a');
    expect(value['build']['flavor'], 'birdScanA');
    expect(value['build']['version_code'], '174');
    expect(value['first_error']['gatt_status'], 5);
    expect(value['latest_state']['bond_state'], 'bonded');
  });

  test('summary exports BLE-14 correlation fields without sensitive payload', () {
    final export = build([
      {
        'event_type': 'security_write_callback_timeout',
        'attempt_id': 'request-1:3:7:1000',
        'request_id': 'request-1',
        'connection_generation': 3,
        'gatt_generation': 7,
        'characteristic_uuid': '6f7d0005-7a66-4c45-a1b9-5f4d2e3c1000',
        'write_api_accepted': true,
        'write_callback_received': false,
        'security_write_elapsed_ms': 2000,
        'fallback_trigger': 'write_callback_timeout',
        'bond_state_at_trigger': 'not_bonded',
        'create_bond_invoked': true,
        'create_bond_returned': true,
        'create_bond_state_before': 'not_bonded',
        'create_bond_state_after': 'bonding',
        'terminal_outcome': 'ble_pairing_timeout',
        'cleanup_outcome': 'complete',
      },
    ]);
    final summary = jsonDecode(export.summaryJson) as Map<String, dynamic>;
    final error = summary['first_error'] as Map<String, dynamic>;

    expect(error['attempt_id'], 'request-1:3:7:1000');
    expect(error['gatt_generation'], 7);
    expect(error['fallback_trigger'], 'write_callback_timeout');
    expect(error['create_bond_state_before'], 'not_bonded');
    expect(error['create_bond_state_after'], 'bonding');
    expect(error['cleanup_outcome'], 'complete');
    expect(export.fullJson, isNot(contains('password')));
    expect(export.fullJson, isNot(contains('payload')));
  });

  test('empty trace and oversized fields remain parseable and bounded', () {
    expect((jsonDecode(build([]).summaryJson) as Map)['first_error'], isNull);
    final value = {
      for (final key in [
        'event_type',
        'operation_name',
        'platform_method',
        'pending_operation',
        'native_state',
        'security_phase',
        'bond_state',
        'actual_bond_state',
        'characteristic_uuid',
        'request_id',
        'result_code',
        'error_code',
        'bond_initiation_source',
      ])
        key: '🐦' * 10000,
    };
    expect(utf8.encode(build([value]).summaryJson).length, lessThanOrEqualTo(4096));
  });

  testWidgets('copy summary and numbered parts without auto advancing or truncation', (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final export = build([
      {'sanitized_message': '鸟' * 4000},
    ]);
    await tester.pumpWidget(MaterialApp(home: BleDiagnosticExportDialog(export: export)));
    expect(find.text('复制短摘要'), findsNothing);
    await tester.tap(find.text('诊断详情与复制'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制短摘要'));
    await tester.pumpAndSettle();
    expect(clipboard, export.summaryJson);
    await tester.tap(find.text('分段复制备用'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('复制当前段'));
    await tester.tap(find.text('复制当前段'));
    await tester.pumpAndSettle();
    expect(clipboard, export.parts[0]);
    expect(find.text('完整记录：第 1 / ${export.parts.length} 段'), findsOneWidget);
    await tester.ensureVisible(find.text('下一段'));
    await tester.tap(find.text('下一段'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('复制当前段'));
    await tester.tap(find.text('复制当前段'));
    await tester.pumpAndSettle();
    expect(clipboard, export.parts[1]);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') throw PlatformException(code: 'clipboard_unavailable');
      return null;
    });
    await tester.ensureVisible(find.text('复制当前段'));
    await tester.tap(find.text('复制当前段'));
    await tester.pumpAndSettle();
    expect(find.text('复制失败，请重试'), findsOneWidget);
  });
}
