import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/acceptance/mb0_multibird_readiness.dart';

const _directory = 'docs/contracts/proposals/multibird-v1';

void main() {
  late Map<String, dynamic> baseline;
  late Map<String, dynamic> matrix;
  late Map<String, dynamic> design;
  late Map<String, dynamic> handoff;
  late Directory evidenceDirectory;
  late Map<String, dynamic> reference;

  Map<String, dynamic> read(String name) => jsonDecode(File('$_directory/$name').readAsStringSync()) as Map<String, dynamic>;

  setUp(() {
    baseline = read('mb0-baseline.json');
    matrix = read('mb0-state-matrix.json');
    design = read('mb0-design-manifest.json');
    handoff = read('mb0-backend-handoff.template.json');
    evidenceDirectory = Directory.systemTemp.createTempSync('mb0-validator-test-');
    final file = File('${evidenceDirectory.path}/synthetic-validator-evidence.txt')..writeAsStringSync('Synthetic unit-test data. Not real backend evidence.');
    reference = {'path': file.path, 'sha256': sha256.convert(file.readAsBytesSync()).toString()};
  });
  tearDown(() => evidenceDirectory.deleteSync(recursive: true));

  Mb0ReadinessResult validate() => Mb0ReadinessValidator.validate(
    baseline: baseline,
    matrix: matrix,
    design: design,
    handoff: handoff,
    repoRoot: Directory.current,
  );

  // This helper exercises input validation only. Its generated records must never
  // be copied into the checked-in baseline or used as real-backend evidence.
  void completeSyntheticInputs() {
    handoff['backend'] = {
      'repository': 'unit-test-only-repository',
      'branch': 'unit-test',
      'commit': '1' * 40,
      'verification': 'current_source_reviewed',
      'source_review': {...reference},
    };
    handoff['database'] = {'schema_version': 'test-1', 'migration_plan': 'synthetic migration review', 'rollback_plan': 'synthetic rollback review'};
    handoff['algorithm'] = {
      'model_version': 'unit-test-model',
      'model_sha256': '2' * 64,
      'subject_identity_policy': 'unit-test identity policy',
      'coordinate_policy': 'unit-test upright mapping',
      'primary_selection_policy': 'unit-test fixed per revision',
      'filter_and_threshold_policy': 'unit-test policy version',
      'max_subjects': 16,
      'truncation_policy': 'unit-test explicit truncation',
      'score_mapping': <String, dynamic>{'status': 'confirmed', 'source': 'unit-test source', 'scale_max': 10, 'legacy_interpretation': 'unit-test old values', 'display_policy': 'unit-test explicit scale'},
    };
    handoff['compatibility'] = {
      'legacy_primary_projection': 'unit-test transactional projection',
      'reanalysis_human_decision_policy': 'unit-test separate revisions',
      'transaction_and_idempotency': 'unit-test atomic receipt',
    };
    handoff['owners'] = {
      for (final role in ['protocol', 'flutter_core', 'box_api', 'qa_release']) role: {'contact': 'unit-test contact', 'reviewed': true},
    };
    handoff['review'] = {
      'status': 'accepted_joint_inputs',
      'record': {...reference},
    };
    handoff['real_output'] = {
      'origin': 'real_model_output',
      'model_version': 'unit-test-model',
      'original_image': {...reference},
      'raw_output': {...reference},
      'mapping_review': {...reference},
      'verified_findings': mb0RequiredFindings.toList(),
    };
  }

  test('local package is usable without claiming the empty backend template is ready', () {
    final result = validate();
    expect(result.localReady, isTrue, reason: result.localFailures.join('\n'));
    expect(result.jointInputsReady, isFalse);
    expect(result.externalPending, isNotEmpty);
    expect(result.toJson()['can_prepare_mb1_draft'], isTrue);
    expect(result.toJson()['status'], 'local_ready_backend_pending');
  });

  test('recorded input completeness can pass before deployment but never implies HTTP or release verification', () {
    completeSyntheticInputs();
    expect(handoff['deployment']['integration_base_url'], isNull);
    final result = validate();
    expect(result.jointInputsReady, isTrue, reason: result.externalPending.join('\n'));
    expect(result.toJson()['backend_http_verified'], isFalse);
    expect(result.toJson()['deployment_verified'], isFalse);
    expect(result.toJson()['release_ready'], isFalse);
  });

  test('a historical reported commit cannot stand in for reviewed current source', () {
    completeSyntheticInputs();
    handoff['backend']['commit'] = '9136fb6b6e6a9d83a47219c5c7607f4a84308ada';
    handoff['backend']['verification'] = 'historical_reported';
    final result = validate();
    expect(result.jointInputsReady, isFalse);
    expect(result.externalPending, contains(contains('historical reports are insufficient')));
  });

  test('design and mock output cannot satisfy the actual-model input requirement', () {
    completeSyntheticInputs();
    for (final origin in ['design', 'mock', 'fixture']) {
      handoff['real_output']['origin'] = origin;
      expect(validate().externalPending, contains(contains('not design/mock/fixture')));
    }
  });

  test('missing identity or coordinate mapping findings cannot pass the joint input gate', () {
    completeSyntheticInputs();
    handoff['real_output']['verified_findings'] = ['four_targets'];
    expect(validate().externalPending, contains('real_output mapping review missing: upright_bbox_mapping'));
    expect(validate().externalPending, contains('real_output mapping review missing: stable_subject_identity'));
  });

  test('evidence file changes are rejected even when all review flags are accepted', () {
    completeSyntheticInputs();
    File(reference['path'] as String).writeAsStringSync('Changed after review');
    final result = validate();
    expect(result.jointInputsReady, isFalse);
    expect(result.externalPending, contains(contains('fingerprint mismatch')));
  });

  test('frozen contract drift invalidates local readiness', () {
    final protected = (baseline['protected_artifacts'] as List).cast<Map<String, dynamic>>();
    protected.first['sha256'] = '0' * 64;
    expect(validate().localReady, isFalse);
    expect(validate().localFailures, contains(contains('protected_artifacts fingerprint mismatch')));
  });

  test('missing page state and combined photo tags save invalidate the local rules', () {
    final states = (matrix['states'] as List).cast<Map<String, dynamic>>();
    states.removeWhere((s) => s['id'] == 'A6');
    states.singleWhere((s) => s['id'] == 'C1')['write_scope'] = 'subject_and_photo_tags';
    final result = validate();
    expect(result.localReady, isFalse);
    expect(result.localFailures, contains('state must appear once: A6'));
    expect(result.localFailures, contains('C1 must not combine photo tags with subject save'));
  });

  test('unknown score scale is rejected without guessing a conversion', () {
    completeSyntheticInputs();
    handoff['algorithm']['score_mapping']['scale_max'] = null;
    expect(validate().jointInputsReady, isFalse);
    expect(validate().externalPending, contains('confirmed score scale_max must be positive and finite'));
    expect(handoff['algorithm']['score_mapping']['scale_max'], isNull);
  });

  test('an explicitly unavailable AI score is acceptable with an old-data and display policy', () {
    completeSyntheticInputs();
    handoff['algorithm']['score_mapping'] = {
      'status': 'unavailable_by_design',
      'source': null,
      'scale_max': null,
      'legacy_interpretation': 'synthetic documented old-value policy',
      'display_policy': 'show score unavailable',
    };
    final result = validate();
    expect(result.jointInputsReady, isTrue, reason: result.externalPending.join('\n'));
  });

  test('wrong model output and pending owner reviews keep the joint gate closed', () {
    completeSyntheticInputs();
    handoff['real_output']['model_version'] = 'different-model';
    handoff['owners']['box_api']['reviewed'] = false;
    final result = validate();
    expect(result.jointInputsReady, isFalse);
    expect(result.externalPending, contains('real_output.model_version must match the reviewed model'));
    expect(result.externalPending, contains('owners.box_api needs an actual contact and review'));
  });
}
