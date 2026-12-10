import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/contracts/contract_validator.dart';
import '../../tool/contracts/multibird_contract_validator.dart';

void main() {
  final root = Directory.current;
  final validator = MultiBirdContractValidator(root);
  final fixtures = jsonDecode(File('$multibirdFixtureDirectory/fixtures.json').readAsStringSync()) as Map<String, dynamic>;

  void checkExample(Map<String, dynamic> example, List<String> errors) {
    if (example['valid'] == true) {
      expect(errors, isEmpty, reason: errors.join('\n'));
    } else {
      expect(errors, isNotEmpty, reason: 'Invalid example was accepted');
      expect(errors.any((e) => e.startsWith(example['expected_error'] as String)), isTrue, reason: errors.join('\n'));
    }
  }

  for (final example in maps(fixtures['cases'])) {
    test('MB1 ${example['id']}', () {
      checkExample(example, validator.validate(example['schema'] as String, example['value'], context: map(example['context'])));
    });
  }
  for (final example in maps(fixtures['transitions'])) {
    test('MB1 transaction example ${example['id']}', () => checkExample(example, validator.validateTransition(example)));
  }
  for (final example in maps(fixtures['receipt_replays'])) {
    test('MB1 replay example ${example['id']}', () => checkExample(example, validator.validateReplay(example)));
  }

  test('MB1 local package preserves the frozen v1 contract and covers every design state', () async {
    final result = await validateMultiBirdContracts(root: root);
    expect(result.errors, isEmpty, reason: result.errors.join('\n'));
    expect(result.counts['operations'], 5);
    expect(result.counts['states'], 10);
  });

  test('empty backend evidence and sign-off cannot silently claim joint freeze or deployment', () async {
    final result = await validateMultiBirdContracts(root: root);
    expect(result.localValid, isTrue, reason: result.errors.join('\n'));
    expect(result.jointInputsReady, isFalse);
    expect(result.jointPending, contains('MB1 joint sign-off pending'));
    expect(result.toJson()['joint_frozen'], isFalse);
    expect(result.toJson()['deployment_verified'], isFalse);
    expect(result.toJson()['backend_http_verified'], isFalse);
  });

  test('only completed zero-target snapshots produce a no-bird result', () {
    final examples = {for (final c in maps(fixtures['cases'])) c['id']: c};
    expect(MultiBirdContractValidator.isCompletedNoBird(map(examples['snapshot_zero']!['value'])), isTrue);
    for (final id in ['snapshot_single', 'snapshot_detection_pending', 'snapshot_detection_processing', 'snapshot_detection_failed']) {
      expect(MultiBirdContractValidator.isCompletedNoBird(map(examples[id]!['value'])), isFalse);
    }
    expect(MultiBirdContractValidator.isCompletedNoBird({'subjects': [], 'candidate_count': 0}), isFalse);
  });

  test('reordered JSON keys do not change an already committed intent or receipt', () {
    final example = map(jsonDecode(jsonEncode(maps(fixtures['receipt_replays']).first)));
    final submitted = map(example['submitted_request']);
    final body = map(submitted['body']);
    submitted['body'] = {for (final key in body.keys.toList().reversed) key: body[key]};
    example['submitted_request'] = submitted;
    expect(validator.validateReplay(example), isEmpty);
  });

  test('the schema subset enforces conditional branches and both array bounds', () {
    final subset = JsonSchemaSubsetValidator(root);
    final file = File('test/contracts/multibird-v1/inline.schema.json');
    final schema = <String, dynamic>{
      'type': 'object',
      'properties': {
        'status': {
          'enum': ['skipped', 'classified'],
        },
        'values': {'type': 'array', 'minItems': 0, 'maxItems': 2},
      },
      'required': ['status', 'values'],
      'if': {
        'properties': {
          'status': {'const': 'skipped'},
        },
      },
      'then': {
        'properties': {
          'values': {'maxItems': 0},
        },
      },
      'else': {
        'properties': {
          'values': {'minItems': 1},
        },
      },
    };
    expect(subset.validate({'status': 'skipped', 'values': []}, schema, file), isEmpty);
    expect(
      subset.validate(
        {
          'status': 'skipped',
          'values': [1],
        },
        schema,
        file,
      ),
      isNotEmpty,
    );
    expect(subset.validate({'status': 'classified', 'values': []}, schema, file), isNotEmpty);
    expect(
      subset.validate(
        {
          'status': 'classified',
          'values': [1, 2, 3],
        },
        schema,
        file,
      ),
      isNotEmpty,
    );
  });

  test('numeric exclusive bounds, finite numbers and string limits are enforced', () {
    final subset = JsonSchemaSubsetValidator(root);
    final file = File('test/contracts/multibird-v1/inline.schema.json');
    final schema = <String, dynamic>{'type': 'number', 'exclusiveMinimum': 0, 'exclusiveMaximum': 1};
    for (final value in [0, 1, double.nan, double.infinity]) {
      expect(subset.validate(value, schema, file), isNotEmpty);
    }
    expect(subset.validate(0.5, schema, file), isEmpty);
    expect(subset.validate('abcd', {'type': 'string', 'maxLength': 3}, file), isNotEmpty);
  });

  test('photo score source references are checked when a primary context is available', () {
    final score = {'value': 4, 'scale_max': 5, 'source': 'fixture-source', 'policy_version': 'fixture-policy', 'derived_from_subject_id': 'subject-1'};
    expect(validator.validate('PhotoScore', score), isEmpty);
    expect(validator.validate('PhotoScore', score, context: {'primary_subject_id': 'subject-1'}), isEmpty);
    expect(validator.validate('PhotoScore', score, context: {'primary_subject_id': 'subject-2'}), contains('score_subject'));
  });

  test('unsupported schema assertions and ref siblings fail the draft audit', () {
    final bundle = map(jsonDecode(File('$multibirdDirectory/multibird-v1.schema.json').readAsStringSync()));
    final definitions = bundle[r'$defs'] as Map<String, dynamic>;
    definitions['UnimplementedAssertion'] = {
      'type': 'string',
      'not': {'const': 'bad'},
    };
    expect(auditMultibirdSchemaBundle(bundle), contains(contains('unsupported schema keyword')));
    definitions.remove('UnimplementedAssertion');
    definitions['BadRefSibling'] = {
      r'$ref': '#/\$defs/Subject',
      'required': ['new_field'],
    };
    expect(auditMultibirdSchemaBundle(bundle), contains(contains('unsupported ref sibling')));
  });

  test('invalid query context is rejected rather than crashing or weakening pagination', () {
    final examples = {for (final c in maps(fixtures['cases'])) c['id']: c};
    expect(
      validator.validate(
        'HistoryPageResponse',
        examples['history_first_page']!['value'],
        context: {
          'query': {'after_event_seq': 'wrong-type', 'page_size': 50},
        },
      ),
      contains(startsWith('schema:')),
    );
    expect(
      validator.validate(
        'SummaryPageResponse',
        examples['summary_page_mixed']!['value'],
        context: {
          'query': {'file_ids': [], 'expected_project_version': 30},
        },
      ),
      contains(startsWith('schema:')),
    );
  });

  test('a replay example must identify the original intent and its committed resource', () {
    final example = map(jsonDecode(jsonEncode(maps(fixtures['receipt_replays']).first)));
    example['original_request'] = {};
    expect(validator.validateReplay(example), contains('replay_intent_identity'));
    final wrong = map(jsonDecode(jsonEncode(maps(fixtures['receipt_replays']).first)));
    wrong['original_request']['file_id'] = 'other-photo';
    expect(validator.validateReplay(wrong), contains('replay_receipt_scope'));
  });
}
