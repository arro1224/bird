import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/contracts/multibird_gallery_contract_validator.dart';

Map<String, dynamic> object(Object? raw) => Map<String, dynamic>.from(raw! as Map);
List<Map<String, dynamic>> objects(Object? raw) => (raw! as List).map(object).toList();
Map<String, dynamic> clone(Map<String, dynamic> raw) => object(jsonDecode(jsonEncode(raw)));

void main() {
  final root = Directory.current;
  final validator = MultiBirdGalleryContractValidator(root);
  final fixture = object(jsonDecode(File('$galleryFixtureDirectory/fixtures.json').readAsStringSync()));
  final cases = objects(fixture['cases']);
  final byId = {for (final example in cases) example['id']: example};
  Map<String, dynamic> value(String id) => clone(object(byId[id]!['value']));

  for (final example in [...cases, ...objects(fixture['transitions'])]) {
    test('MGC1 ${example['id']}', () {
      final errors = validator.validate(example['schema'] as String, example['value'], context: object(example['context']));
      if (example['valid'] == true) {
        expect(errors, isEmpty, reason: errors.join('\n'));
      } else {
        expect(errors, isNotEmpty, reason: 'Invalid example was accepted');
        expect(errors.any((e) => e.startsWith(example['expected_error'] as String)), isTrue, reason: errors.join('\n'));
      }
    });
  }

  test('MGC1 package integrity includes immutable original contracts', () async {
    final result = await validateMultiBirdGalleryContracts(root: root);
    expect(result['errors'], isEmpty);
    expect(result['local_valid'], isTrue);
    expect(result['old_v1_mb0_mb1_intact'], isTrue);
    expect(result['app_runtime_wired'], isFalse);
    expect(result['home_category_button_implemented'], isFalse);
    expect(result['backend_http_verified'], isFalse);
    expect(result['runtime_baseline_checked'], isFalse);
    expect(result['runtime_unchanged'], isNull);
  });

  test('MGC1 normalization keeps all predicates and canonicalizes tags', () {
    final filter = validator.normalizeFilter({
      'bird_count_min': 2,
      'species': '  EGRET ',
      'search': ' WetLAND ',
      'tags': [' 湿地 ', 'A', 'a'],
      'keep_state': 'keep',
      'scene_id': 'Scene-A',
    });
    expect(filter['bird_count_min'], 2);
    expect(filter['species'], 'egret');
    expect(filter['search'], 'wetland');
    expect(filter['tags'], ['a', '湿地']);
    expect(filter['keep_state'], 'keep');
    expect(filter['scene_id'], 'Scene-A');
    expect(filter.keys.length, 13);
  });

  test('MGC1 no manual label or legacy payload can create multi membership', () {
    final context = object(byId['page_multi']!['context']);
    final dataset = clone(object(context['dataset']));
    final rows = objects(dataset['rows']);
    final single = rows.firstWhere((r) => object(r['photo'])['file_id'] == 'single');
    expect(object(single['photo'])['user_tags'], contains('多鸟'));
    expect(validator.classify(object(single['summary'])), 'single');
    expect(validator.matchingRows(dataset, {'bird_count_min': 2}).map((r) => object(r['photo'])['file_id']), isNot(contains('single')));
    expect(
      () => validator.classify({
        'file_id': 'legacy',
        'num_birds': 3,
        'species_topn': [{}, {}],
      }),
      throwsFormatException,
    );
  });

  test('MGC1 complete detection includes filtered and truncated targets', () {
    for (final id in ['membership_two_same_species', 'membership_filtered_targets', 'membership_classification_pending_but_detection_ready', 'membership_truncated_one_unknown_total']) {
      expect(validator.classify(object(value(id)['summary'])), 'multi');
    }
    for (final state in ['pending', 'processing', 'failed', 'legacy', 'not_found']) {
      expect(validator.classify(object(value('membership_$state')['summary'])), 'unknown');
    }
  });

  test('MGC1 project counts do not depend on page size or a primary species filter', () {
    final dataset = object(object(byId['page_multi']!['context'])['dataset']);
    final counts = validator.projectCounts(dataset);
    expect(counts['project_photo_count'], 8);
    expect(counts['multibird_photo_count'], 4);
    expect(counts['unknown_photo_count'], 2);
    expect(validator.matchingRows(dataset, {'bird_count_min': 2, 'species': '夜鹭'}).length, 1);
    expect(validator.projectCounts(dataset), counts);
  });

  test('MGC1 equal sort values use Unicode code points for stable file identity', () {
    final dataset = clone(object(object(byId['page_multi']!['context'])['dataset']));
    final row = clone(objects(dataset['rows']).first);
    final rows = <Map<String, dynamic>>[];
    for (final id in ['😀', '\uE000', 'a']) {
      final copy = clone(row);
      (copy['photo'] as Map)['file_id'] = id;
      (copy['summary'] as Map)['file_id'] = id;
      rows.add(copy);
    }
    dataset['rows'] = rows;
    expect(validator.validate('Dataset', dataset), isEmpty);
    expect(validator.matchingRows(dataset, {'bird_count_min': 2}).map((r) => object(r['photo'])['file_id']), ['a', '\uE000', '😀']);
  });

  test('MGC1 a stale cursor cannot survive another device or page size', () {
    final example = byId['page_continuation']!;
    for (final pair in [('device_id', 'other-device'), ('page_size', 3)]) {
      final context = clone(object(example['context']));
      (context['cursor_origin'] as Map)[pair.$1] = pair.$2;
      expect(validator.validate('GalleryPageResponse', example['value'], context: context), contains(startsWith('cursor:')));
    }
  });

  test('MGC1 incomplete scans cannot invent totals even when no matches found', () {
    final presentation = value('presentation_scan');
    presentation['observed_matching_photo_count'] = 0;
    expect(validator.validate('CountPresentation', presentation), isEmpty);
    presentation['confirmed_empty'] = true;
    expect(validator.validate('CountPresentation', presentation), isNotEmpty);
  });

  test('MGC1 copy resolves manifest assets rather than subject IDs or old aliases', () {
    final example = byId['copy_raw_jpeg_same_asset']!;
    final proof = value('copy_raw_jpeg_same_asset');
    expect(proof['selected_photo_count'], 2);
    expect(proof['expected_unique_count'], 1);
    expect(validator.validate('CopySelectionProof', proof, context: object(example['context'])), isEmpty);
    proof['asset_ids'] = ['primary-multi-same'];
    expect(validator.validate('CopySelectionProof', proof, context: object(example['context'])), isNotEmpty);
  });

  test('MGC1 an explicit subset never authorizes copying all filtered results', () {
    final example = byId['copy_explicit_partial_selection']!;
    final proof = value('copy_explicit_partial_selection');
    proof['selection_mode'] = 'all_filtered_photos';
    proof['coverage'] = 'complete_project_snapshot';
    expect(validator.validate('CopySelectionProof', proof, context: object(example['context'])), contains(startsWith('copy: visible page')));
  });
}
