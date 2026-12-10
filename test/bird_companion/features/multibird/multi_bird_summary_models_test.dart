import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';
import 'mb6_support.dart';

void main() {
  for (final fixture in (fixtureBundle()['cases'] as List).cast<Map<String, dynamic>>().where((c) => c['schema'] == 'Summary' && c['valid'] == true)) {
    test('N3 frozen fixture ${fixture['id']} roundtrips without synthetic values', () {
      final json = Map<String, dynamic>.from(fixture['value'] as Map);
      expect(MultiBirdSummary.fromJson(json).toJson(), json);
    });
  }
  for (final id in ['reject_summary_legacy_zero', 'reject_summary_not_found_version']) {
    test('N3 rejects $id', () => expect(() => MultiBirdSummary.fromJson(fixtureValue(id)), throwsA(isA<ProtocolCompatibilityException>())));
  }
  test('N3 mixed page keeps unavailable values null', () {
    final page = MultiBirdSummaryPage.fromJson(Map<String, dynamic>.from(fixtureValue('summary_page_mixed')['data'] as Map));
    expect(page.items.map((s) => s.availability), [MultiBirdSummaryAvailability.ready, MultiBirdSummaryAvailability.notFound, MultiBirdSummaryAvailability.legacy]);
    expect(page.items[1].candidateCount, isNull);
  });
  for (final mutate in <String, void Function(Map<String, dynamic>)>{
    'missing field': (v) => v.remove('candidate_count'),
    'unknown field': (v) => v['num_birds'] = 4,
    'negative count': (v) => v['candidate_count'] = -1,
    'fractional count': (v) => v['candidate_count'] = 1.5,
    'unsafe integer': (v) => v['photo_version'] = 9007199254740992,
    'missing ready version': (v) => v['snapshot_version'] = null,
    'invalid count total': (v) => v['total_detected_count'] = 7,
    'invalid truncated count': (v) => v['truncated'] = true,
    'missing primary for species': (v) => v['primary_subject_id'] = null,
    'unknown availability': (v) => v['availability'] = 'complete',
    'overlong unicode species': (v) => v['primary_display_species'] = '鸟' * 257,
  }.entries) {
    test('N3 rejects ${mutate.key}', () {
      final json = summaryFor('file', 12).toJson();
      mutate.value(json);
      expect(() => MultiBirdSummary.fromJson(json), throwsA(isA<ProtocolCompatibilityException>()));
    });
  }
  test('N3 explicit truncated total may be unknown and filtered-only primary may be absent', () {
    final value = summaryFor('file', 12, count: 16, truncated: true).toJson()..addAll({'primary_subject_id': null, 'primary_display_species': null});
    expect(MultiBirdSummary.fromJson(value).totalDetectedCount, isNull);
  });
  test('N3 duplicate response IDs are rejected before attachment', () {
    final page = Map<String, dynamic>.from(fixtureValue('summary_page_mixed')['data'] as Map);
    (page['items'] as List).add((page['items'] as List).first);
    expect(() => MultiBirdSummaryPage.fromJson(page), throwsA(isA<ProtocolCompatibilityException>()));
  });
  test('N3 response exceeding sixty photos is rejected', () {
    expect(() => summaryPageFor({for (var i = 0; i < 61; i++) '$i': 12}), throwsA(isA<ProtocolCompatibilityException>()));
  });
}
