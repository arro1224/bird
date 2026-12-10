import 'package:flutter_test/flutter_test.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'mb4_support.dart';
import 'support.dart';

void main() {
  test('damaged persisted intent cannot turn a missing species into restore AI', () {
    final json = intentFor().toJson()..remove('user_species');
    expect(() => MultiBirdDecisionIntent.fromJson(json), throwsA(isA<ProtocolCompatibilityException>()));
  });
  for (final name in ['history_first_page', 'history_empty', 'history_has_more', 'history_second_page']) {
    test('strict history DTO accepts $name', () {
      expect(historyFixture(name).fileId, 'test-file');
    });
  }
  for (final name in ['extra', 'missing', 'duplicate', 'ordinal', 'scope', 'file', 'time', 'cursor', 'empty_more', 'too_many']) {
    test('strict history DTO rejects $name', () {
      final json = Map<String, dynamic>.from(fixtureValue('history_first_page')['data'] as Map);
      final items = json['items'] as List;
      switch (name) {
        case 'extra':
          json['unexpected'] = true;
        case 'missing':
          json.remove('through_event_seq');
        case 'duplicate':
          items.add(cloneJson(items.first as Map<String, dynamic>));
        case 'ordinal':
          items[0]['display_ordinal_at_change'] = 0;
        case 'scope':
          items[0]['scope'] = 'photo';
        case 'file':
          items[0]['file_id'] = 'other-file';
        case 'time':
          items[0]['occurred_at'] = '2026-02-30T09:00:00Z';
        case 'cursor':
          json['next_event_seq'] = 0;
        case 'empty_more':
          json['items'] = [];
          json['has_more'] = true;
        case 'too_many':
          json['items'] = List.generate(101, (_) => cloneJson(items.first as Map<String, dynamic>));
      }
      expect(() => MultiBirdHistoryPage.fromJson(json), throwsA(isA<ProtocolCompatibilityException>()));
    });
  }
  test('decision receipt must explicitly confirm applied and reject unknown fields', () {
    final json = receiptFor(intentFor()).toJson();
    json['applied'] = false;
    expect(() => MultiBirdDecisionReceipt.fromJson(json), throwsA(isA<ProtocolCompatibilityException>()));
    json['applied'] = true;
    json['queued'] = true;
    expect(() => MultiBirdDecisionReceipt.fromJson(json), throwsA(isA<ProtocolCompatibilityException>()));
  });
  test('request identity and human text length follow Unicode code points', () {
    final name = List.filled(256, '𠮷').join();
    final request = intentFor(name: name, id: null);
    expect(receiptFor(request).snapshot.subjects[1].humanDecision.species, name);
    expect(() => intentFor(name: '$name鸟', id: null), throwsA(isA<ProtocolCompatibilityException>()));
    expect(() => intentFor(name: null, id: 'old-id'), throwsA(isA<ProtocolCompatibilityException>()));
  });
}
