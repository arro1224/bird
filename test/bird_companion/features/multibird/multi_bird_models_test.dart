import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  for (final row in (fixtureBundle()['cases'] as List).cast<Map<String, dynamic>>().where((c) => c['schema'] == 'Snapshot')) {
    final context = row['context'] as Map;
    if (context.isNotEmpty) continue; // Scope and advertised limits are repository checks.
    test('production DTO: ${row['id']}', () {
      final raw = cloneJson(row['value'] as Map<String, dynamic>);
      if (row['valid'] == true) {
        final parsed = MultiBirdSnapshot.fromJson(raw);
        expect(parsed.toJson(), equals(raw));
      } else {
        expect(() => MultiBirdSnapshot.fromJson(raw), throwsA(isA<ProtocolCompatibilityException>()));
      }
    });
  }

  for (final id in ['capabilities_supported', 'capabilities_legacy', 'capabilities_null', 'capabilities_future']) {
    test('capability compatibility: $id', () {
      final cap = MultiBirdCapabilities.fromApiData(Map<String, dynamic>.from(fixtureValue(id)['data'] as Map));
      expect(cap.snapshot, id == 'capabilities_supported');
      expect(cap.recognizesProtocol, id == 'capabilities_supported');
    });
  }

  test('recognized malformed capabilities fail rather than silently enabling writes', () {
    final data = Map<String, dynamic>.from(fixtureValue('capabilities_supported')['data'] as Map);
    (data['multibird'] as Map)['snapshot'] = false;
    expect(() => MultiBirdCapabilities.fromApiData(data), throwsA(isA<ProtocolCompatibilityException>()));
  });

  test('models, candidates and serialization do not retain mutable wire objects', () {
    final raw = fixtureValue('snapshot_four_targets');
    final snapshot = MultiBirdSnapshot.fromJson(raw);
    (raw['subjects'] as List).clear();
    expect(snapshot.subjects, hasLength(4));
    expect(snapshot.subjects.clear, throwsUnsupportedError);
    expect(() => snapshot.subjects.first.classification.candidates.clear(), throwsUnsupportedError);
    (snapshot.toJson()['subjects'] as List).clear();
    expect(snapshot.subjects, hasLength(4));
  });

  test('human override has no model probability and keeps the original AI candidates', () {
    final raw = fixtureValue('snapshot_four_targets');
    final subject = (raw['subjects'] as List)[1] as Map;
    subject['human_decision'] = {'user_species_id': null, 'user_species': '人工名称', 'updated_at': '2026-12-09T10:00:00+08:00'};
    final parsed = MultiBirdSnapshot.fromJson(raw);
    expect(parsed.subjects[1].displaySpecies, '人工名称');
    expect(parsed.subjects[1].displayModelConfidence, isNull);
    expect(parsed.subjects[1].classification.candidates.first.confidence, .678);
    expect(parsed.primarySubjectId, parsed.subjects.first.id);
    expect(parsed.photoScore, isNull);
  });

  test('a legacy count or Top-K cannot become a new snapshot', () {
    expect(() => MultiBirdSnapshot.fromJson({'num_birds': 6, 'top5': []}), throwsA(isA<ProtocolCompatibilityException>()));
  });

  test('only the new completed zero-subject snapshot means no bird', () {
    expect(testSnapshot(count: 0).isNoBird, isTrue);
    for (final id in ['snapshot_detection_pending', 'snapshot_detection_processing', 'snapshot_detection_failed']) {
      expect(MultiBirdSnapshot.fromJson(fixtureValue(id)).isNoBird, isFalse);
    }
  });

  test('nonfinite values and missing required numbers are rejected', () {
    for (final value in [double.nan, double.infinity, null]) {
      final raw = fixtureValue('snapshot_four_targets');
      ((raw['subjects'] as List).first['bbox'] as Map)['width'] = value;
      expect(() => MultiBirdSnapshot.fromJson(raw), throwsA(isA<ProtocolCompatibilityException>()));
    }
  });
}
