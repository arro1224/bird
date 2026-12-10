import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../acceptance/mb0_multibird_readiness.dart';
import 'contract_validator.dart';

const multibirdDraftVersion = '0.2.0-app-draft.1';
const multibirdDirectory = 'docs/contracts/proposals/multibird-v1/mb1';
const multibirdFixtureDirectory = 'test/contracts/multibird-v1';

const multibirdErrorStatuses = {
  'INVALID_REQUEST': 400,
  'INVALID_CURSOR': 400,
  'AUTH_REQUIRED': 401,
  'SESSION_EXPIRED': 401,
  'FORBIDDEN': 403,
  'FILE_NOT_FOUND': 404,
  'PROJECT_NOT_FOUND': 404,
  'SUBJECT_NOT_FOUND': 404,
  'MULTIBIRD_UNSUPPORTED': 404,
  'VERSION_CONFLICT': 409,
  'REVISION_CHANGED': 409,
  'PROJECT_SNAPSHOT_CHANGED': 409,
  'IDEMPOTENCY_KEY_REUSED': 409,
  'SUBJECT_REVISION_GONE': 410,
  'HISTORY_CURSOR_EXPIRED': 410,
  'INVALID_SUBJECT_DECISION': 422,
  'SUBJECT_READ_ONLY': 422,
  'RATE_LIMITED': 429,
  'INTERNAL_ERROR': 500,
  'MODEL_UNAVAILABLE': 503,
  'DEVICE_BUSY': 503,
};

/// Pure draft-contract checks. This is neither an App DTO nor a backend emulator.
class MultiBirdContractValidator {
  MultiBirdContractValidator(this.root) : schemaFile = File('${root.path}/$multibirdDirectory/multibird-v1.schema.json'), subset = JsonSchemaSubsetValidator(root);

  final Directory root;
  final File schemaFile;
  final JsonSchemaSubsetValidator subset;

  List<String> validate(String name, Object? value, {Map<String, dynamic> context = const {}}) {
    final shapeErrors = subset.validate(value, {r'$ref': '#/\$defs/$name'}, schemaFile);
    if (shapeErrors.isNotEmpty) return shapeErrors.map((e) => 'schema: $e').toList();
    final errors = <String>[];
    final raw = map(value);
    final type = name.endsWith('Response') && name != 'CapabilitiesResponse' ? name.substring(0, name.length - 'Response'.length) : name;
    final object = type == name ? raw : map(raw['data']);
    switch (type) {
      case 'Snapshot':
        _snapshot(object, context, errors);
      case 'Subject':
        _subject(object, errors);
      case 'BBox':
        _bbox(object, errors);
      case 'Classification':
        _classification(object, errors);
      case 'HumanDecision':
        _human(object, errors);
      case 'PhotoScore':
        _score(object, context['primary_subject_id'], errors, checkSubject: context.containsKey('primary_subject_id'));
      case 'SubjectDecisionRequest':
        _speciesPair(object, errors);
      case 'DecisionReceipt':
        _snapshot(map(object['snapshot']), context, errors);
      case 'DecisionHeaders':
        if (object.containsKey('Idempotency-Key') && object['Idempotency-Key'] != object['X-Idempotency-Key']) errors.add('idempotency_header_mismatch');
      case 'Summary':
        _summary(object, errors);
      case 'SummaryPage':
        _summaryPage(object, context, errors);
      case 'HistoryQuery':
        if (object['through_event_seq'] is int && object['after_event_seq'] > object['through_event_seq']) errors.add('history_bound');
      case 'HistoryEvent':
        _event(object, errors);
      case 'HistoryPage':
        _history(object, context, errors);
      case 'CapabilitiesResponse':
        final extension = map(map(object['data'])['multibird']);
        if (extension['contract_version'] == 'multibird-v1') {
          errors.addAll(validate('CapabilitiesExtension', extension));
        }
        if (context['expected_capability'] == 'unsupported' && recognizesMultibirdVersion(object)) errors.add('unexpected_capability_support');
      case 'CapabilitiesExtension':
        if (object['subject_decision'] == true && object['snapshot'] != true) errors.add('decision_requires_snapshot');
      case 'Error':
        if (context.containsKey('http_status') && context['http_status'] != multibirdErrorStatuses[object['error_code']]) errors.add('error_http_status');
    }
    return errors;
  }

  static bool recognizesMultibirdVersion(Map<String, dynamic> response) => map(map(response['data'])['multibird'])['contract_version'] == 'multibird-v1';

  static bool isCompletedNoBird(Map<String, dynamic> snapshot) =>
      snapshot['contract_version'] == 'multibird-v1' &&
      snapshot['detection_status'] == 'completed' &&
      snapshot['candidate_count'] == 0 &&
      snapshot['total_detected_count'] == 0 &&
      snapshot['primary_subject_id'] == null &&
      snapshot['truncated'] == false &&
      snapshot['subjects'] is List &&
      (snapshot['subjects'] as List).isEmpty;

  void _scope(Map<String, dynamic> object, Map<String, dynamic> context, List<String> errors) {
    for (final key in ['device_id', 'project_id', 'file_id']) {
      if (context.containsKey(key) && object[key] != context[key]) errors.add('scope_$key');
    }
  }

  void _counts(Map<String, dynamic> object, List<String> errors) {
    final count = object['candidate_count'] as int;
    final total = object['total_detected_count'];
    if (object['truncated'] == false) {
      if (total != count) errors.add('invalid_truncation');
    } else if (count == 0 || (total is int && total <= count)) {
      errors.add('invalid_truncation');
    }
    if (count == 0 && object['primary_subject_id'] != null) errors.add('primary_on_zero');
  }

  void _snapshot(Map<String, dynamic> object, Map<String, dynamic> context, List<String> errors) {
    _scope(object, context, errors);
    final subjects = maps(object['subjects']);
    final ids = subjects.map((s) => s['subject_id']).toSet();
    if (ids.length != subjects.length) errors.add('duplicate_subject_id');
    if (subjects.map((s) => s['display_ordinal']).toSet().length != subjects.length) errors.add('duplicate_ordinal');
    if (object['candidate_count'] != subjects.length) errors.add('candidate_count_mismatch');
    if (object['primary_subject_id'] != null && !ids.contains(object['primary_subject_id'])) errors.add('primary_not_member');
    _counts(object, errors);
    if (context['maximum_subjects'] is int && subjects.length > context['maximum_subjects']) errors.add('advertised_limit');
    if (object['detection_status'] != 'completed' && (subjects.isNotEmpty || object['candidate_count'] != 0 || object['photo_score'] != null)) errors.add('noncompleted_targets');
    for (final subject in subjects) {
      _subject(subject, errors);
    }
    if (object['photo_score'] != null) _score(map(object['photo_score']), object['primary_subject_id'], errors);
  }

  void _bbox(Map<String, dynamic> box, List<String> errors) {
    if (box['x'] + box['width'] > 1 + 1e-9 || box['y'] + box['height'] > 1 + 1e-9) errors.add('bbox_outside_image');
  }

  void _classification(Map<String, dynamic> object, List<String> errors) {
    final candidates = maps(object['species_topn']);
    final keys = candidates.map((c) => c['species_id'] ?? 'name:${c['name']}').toList();
    if (keys.toSet().length != keys.length) errors.add('duplicate_species_candidate');
    for (var i = 1; i < candidates.length; i++) {
      if (candidates[i]['confidence'] > candidates[i - 1]['confidence']) errors.add('candidate_order');
    }
  }

  void _speciesPair(Map<String, dynamic> object, List<String> errors) {
    if (object['user_species_id'] != null && object['user_species'] == null) errors.add('species_pair');
  }

  void _human(Map<String, dynamic> object, List<String> errors) {
    _speciesPair(object, errors);
    if (object['user_species'] != null && object['updated_at'] == null) errors.add('human_timestamp_missing');
    if (object['updated_at'] != null && !_validTimestamp(object['updated_at'])) errors.add('invalid_timestamp');
  }

  void _subject(Map<String, dynamic> object, List<String> errors) {
    _bbox(map(object['bbox']), errors);
    _classification(map(object['classification']), errors);
    _human(map(object['human_decision']), errors);
  }

  void _score(Map<String, dynamic> object, Object? primary, List<String> errors, {bool checkSubject = true}) {
    if (object['value'] > object['scale_max']) errors.add('score_above_scale');
    if (checkSubject && object['derived_from_subject_id'] != null && object['derived_from_subject_id'] != primary) errors.add('score_subject');
  }

  void _summary(Map<String, dynamic> object, List<String> errors) {
    if (object['availability'] == 'ready') {
      if (['photo_version', 'recognition_revision', 'snapshot_version', 'candidate_count', 'truncated'].any((k) => object[k] == null)) {
        errors.add('summary_ready_fields');
        return;
      }
      _counts(object, errors);
      if (object['candidate_count'] == 0 && object['primary_display_species'] != null) errors.add('summary_zero_species');
      if (object['primary_subject_id'] == null && object['primary_display_species'] != null) errors.add('summary_species_without_primary');
    } else {
      if (['recognition_revision', 'snapshot_version', 'candidate_count', 'total_detected_count', 'truncated', 'primary_subject_id', 'primary_display_species'].any((k) => object[k] != null)) errors.add('summary_unknown_count');
      if (object['availability'] == 'not_found') {
        if (object['photo_version'] != null) errors.add('summary_not_found_version');
      } else if (object['photo_version'] == null) {
        errors.add('summary_photo_version_missing');
      }
    }
  }

  void _summaryPage(Map<String, dynamic> object, Map<String, dynamic> context, List<String> errors) {
    _scope(object, context, errors);
    final items = maps(object['items']);
    final ids = items.map((i) => i['file_id']).toList();
    if (ids.toSet().length != ids.length) errors.add('summary_result_set');
    final query = map(context['query']);
    if (query.isNotEmpty) {
      final queryErrors = validate('SummaryQuery', query);
      if (queryErrors.isNotEmpty) {
        errors.addAll(queryErrors);
        return;
      }
      final requested = list(query['file_ids']).toSet();
      if (ids.length != requested.length || !ids.toSet().containsAll(requested)) errors.add('summary_result_set');
      if (query['expected_project_version'] != object['project_version']) errors.add('summary_project_version');
    }
    final versions = map(context['photo_versions']);
    for (final item in items) {
      _summary(item, errors);
      if (versions.containsKey(item['file_id']) && versions[item['file_id']] != item['photo_version']) errors.add('summary_photo_version');
    }
  }

  void _event(Map<String, dynamic> object, List<String> errors) {
    _human(map(object['before']), errors);
    _human(map(object['after']), errors);
    if (!_validTimestamp(object['occurred_at'])) errors.add('invalid_timestamp');
  }

  void _history(Map<String, dynamic> object, Map<String, dynamic> context, List<String> errors) {
    _scope(object, context, errors);
    final query = map(context['query']);
    if (query.isNotEmpty) {
      final queryErrors = validate('HistoryQuery', query);
      if (queryErrors.isNotEmpty) {
        errors.addAll(queryErrors);
        return;
      }
    }
    final items = maps(object['items']);
    final after = query['after_event_seq'] ?? 0;
    final through = object['through_event_seq'];
    if (after > through || (query.containsKey('through_event_seq') && query['through_event_seq'] != through)) errors.add('history_bound');
    if (items.length > (query['page_size'] ?? 50)) errors.add('history_page_size');
    var previous = after;
    final eventIds = <Object?>{};
    final operations = <Object?>{};
    for (final event in items) {
      if (event['event_seq'] <= previous || event['event_seq'] > through || !eventIds.add(event['event_id']) || !operations.add(event['operation_id'])) errors.add('history_order');
      if (event['file_id'] != object['file_id']) errors.add('history_file');
      previous = event['event_seq'];
      _event(event, errors);
    }
    if (object['next_event_seq'] != previous) errors.add('history_cursor');
    if (object['has_more'] == true && (items.isEmpty || object['next_event_seq'] >= through)) errors.add('history_empty_more');
  }

  /// Checks example state transitions; it does not execute an HTTP mutation.
  List<String> validateTransition(Map<String, dynamic> example) {
    final before = map(example['before']);
    final request = map(example['request']);
    final receipt = map(example['receipt']);
    final errors = <String>[
      ...validate('Snapshot', before),
      ...validate('SubjectDecisionRequest', request),
      ...validate('DecisionReceipt', receipt),
    ];
    if (errors.isNotEmpty) return errors;
    final targetId = example['subject_id'];
    final oldSubjects = maps(before['subjects']);
    final targets = oldSubjects.where((s) => s['subject_id'] == targetId).toList();
    if (targets.length != 1) return ['target_missing'];
    final target = targets.single;
    if (map(target['classification'])['status'] != 'classified') return ['subject_read_only'];
    if (request['expected_recognition_revision'] != before['recognition_revision'] || request['expected_subject_version'] != target['subject_version'] || request['expected_photo_version'] != before['photo_version']) {
      return ['precondition_mismatch'];
    }
    final after = map(receipt['snapshot']);
    final afterSubjects = maps(after['subjects']);
    final afterTargets = afterSubjects.where((s) => s['subject_id'] == targetId).toList();
    if (afterTargets.length != 1) return ['target_missing'];
    final updated = afterTargets.single;
    final decision = map(updated['human_decision']);
    if (decision['user_species_id'] != request['user_species_id'] || decision['user_species'] != request['user_species'] || decision['updated_at'] == null) errors.add('saved_decision_mismatch');
    if (updated['subject_version'] != target['subject_version'] + 1) errors.add('version_increment');
    for (final key in ['snapshot_version', 'photo_version', 'project_version']) {
      if (after[key] != before[key] + 1) errors.add('version_increment');
    }
    final oldRoot = Map<String, dynamic>.from(before)..remove('subjects');
    final newRoot = Map<String, dynamic>.from(after)..remove('subjects');
    for (final key in ['snapshot_version', 'photo_version', 'project_version']) {
      oldRoot.remove(key);
      newRoot.remove(key);
    }
    if (!jsonEqual(oldRoot, newRoot)) errors.add('ai_or_photo_changed');
    final oldById = {for (final s in oldSubjects) s['subject_id']: s};
    if (!jsonEqual(oldSubjects.map((s) => s['subject_id']).toList(), afterSubjects.map((s) => s['subject_id']).toList())) errors.add('ai_or_photo_changed');
    for (final subject in afterSubjects) {
      final old = oldById[subject['subject_id']];
      if (old == null) {
        errors.add('ai_or_photo_changed');
      } else if (subject['subject_id'] != targetId) {
        if (!jsonEqual(old, subject)) errors.add('non_target_changed');
      } else {
        final previousAi = Map<String, dynamic>.from(old)
          ..remove('subject_version')
          ..remove('human_decision');
        final nextAi = Map<String, dynamic>.from(subject)
          ..remove('subject_version')
          ..remove('human_decision');
        if (!jsonEqual(previousAi, nextAi)) errors.add('ai_or_photo_changed');
      }
    }
    return errors;
  }

  /// Verifies the consistency of a written replay example, without running a server.
  List<String> validateReplay(Map<String, dynamic> example) {
    final original = map(example['original_request']);
    final submitted = map(example['submitted_request']);
    final response = map(example['response']);
    final status = response['http_status'];
    final body = map(response['body']);
    final errors = validate('DecisionReceipt', example['original_receipt']);
    if (errors.isNotEmpty) return errors;
    final scope = map(original['scope']);
    if (original['method'] != 'POST' ||
        ['file_id', 'subject_id', 'key'].any((k) => original[k] is! String || (original[k] as String).trim().isEmpty) ||
        ['device_id', 'principal_id', 'client_id', 'namespace'].any((k) => scope[k] is! String || (scope[k] as String).trim().isEmpty)) {
      return ['replay_intent_identity'];
    }
    errors.addAll(validate('SubjectDecisionRequest', original['body']));
    if (errors.isNotEmpty) return errors;
    final committed = map(map(example['original_receipt'])['snapshot']);
    final targets = maps(committed['subjects']).where((s) => s['subject_id'] == original['subject_id']).toList();
    if (committed['file_id'] != original['file_id'] || committed['device_id'] != scope['device_id'] || targets.length != 1) return ['replay_receipt_scope'];
    final human = map(targets.single['human_decision']);
    final intent = map(original['body']);
    if (human['user_species_id'] != intent['user_species_id'] || human['user_species'] != intent['user_species']) return ['replay_receipt_intent'];
    if (example['authorized'] != true) {
      if (!{401, 403}.contains(status) || body.containsKey('data')) return ['replay_permission_required'];
      return validate('Error', body, context: {'http_status': status});
    }
    if (!jsonEqual(original['scope'], submitted['scope']) || original['key'] != submitted['key']) return ['replay_scope_or_key_mismatch'];
    final same = ['method', 'file_id', 'subject_id', 'body'].every((key) => jsonEqual(original[key], submitted[key]));
    if (!same) {
      if (status != 409 || body['error_code'] != 'IDEMPOTENCY_KEY_REUSED') return ['replay_key_reuse_conflict_required'];
      return validate('Error', body, context: {'http_status': status});
    }
    // Current revision is deliberately irrelevant for an already committed intent.
    if (status != 200) return ['replay_original_receipt_required'];
    if (!jsonEqual(body, {'data': example['original_receipt']})) return ['replay_receipt_changed'];
    return validate('DecisionReceiptResponse', body);
  }
}

bool _validTimestamp(dynamic value) {
  if (value is! String) return false;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,9})?(Z|[+-](\d{2}):(\d{2}))$').firstMatch(value);
  if (match == null) return false;
  final values = [for (var i = 1; i <= 6; i++) int.parse(match.group(i)!)];
  final date = DateTime.utc(values[0], values[1], values[2]);
  return date.year == values[0] &&
      date.month == values[1] &&
      date.day == values[2] &&
      values[3] <= 23 &&
      values[4] <= 59 &&
      values[5] <= 59 &&
      (match.group(7) == 'Z' || (int.parse(match.group(8)!) <= 23 && int.parse(match.group(9)!) <= 59));
}

Map<String, dynamic> map(dynamic value) => value is Map ? Map<String, dynamic>.from(value) : {};
List<dynamic> list(dynamic value) => value is List ? value : [];
List<Map<String, dynamic>> maps(dynamic value) => list(value).whereType<Map>().map(Map<String, dynamic>.from).toList();
bool jsonEqual(Object? left, Object? right) {
  if (left is Map && right is Map) return left.length == right.length && left.keys.every((k) => right.containsKey(k) && jsonEqual(left[k], right[k]));
  if (left is List && right is List) return left.length == right.length && List.generate(left.length, (i) => i).every((i) => jsonEqual(left[i], right[i]));
  return left == right;
}

class Mb1ValidationResult {
  Mb1ValidationResult(this.errors, this.jointPending, this.counts);
  final List<String> errors;
  final List<String> jointPending;
  final Map<String, int> counts;
  bool get localValid => errors.isEmpty;
  bool get jointInputsReady => localValid && jointPending.isEmpty;
  Map<String, dynamic> toJson() => {
    'batch': 'MB1',
    'contract_version': multibirdDraftVersion,
    'local_valid': localValid,
    'joint_inputs_ready': jointInputsReady,
    'contract_status': 'app_draft_pending_backend',
    'joint_frozen': false,
    'backend_http_verified': false,
    'deployment_verified': false,
    ...counts,
    'errors': errors,
    'joint_pending': jointPending,
  };
}

Map<String, dynamic> readContractJson(Directory root, String path, List<String> errors) {
  try {
    final file = File(path).isAbsolute ? File(path) : File('${root.path}/$path');
    final value = jsonDecode(file.readAsStringSync());
    if (value is Map<String, dynamic>) return value;
  } on Object {
    // File contents (including any credentials in a supplied handoff) are omitted.
  }
  errors.add('cannot_read_json_object: $path');
  return {};
}

Future<Mb1ValidationResult> validateMultiBirdContracts({required Directory root, String? signoffPath}) async {
  final errors = <String>[];
  final joint = <String>[];
  final old = await validateBirdBoxContracts(repositoryRoot: root);
  errors.addAll(old.errors);
  const mb0Path = 'docs/contracts/proposals/multibird-v1';
  final baseline = readContractJson(root, '$mb0Path/mb0-baseline.json', errors);
  final mb0Matrix = readContractJson(root, '$mb0Path/mb0-state-matrix.json', errors);
  final design = readContractJson(root, '$mb0Path/mb0-design-manifest.json', errors);
  final signoff = readContractJson(root, signoffPath ?? '$multibirdDirectory/mb1-signoff.template.json', joint);
  final handoffPath = signoff['backend_handoff_file'];
  final handoff = readContractJson(root, handoffPath is String ? handoffPath : '$mb0Path/mb0-backend-handoff.template.json', joint);
  final mb0 = Mb0ReadinessValidator.validate(baseline: baseline, matrix: mb0Matrix, design: design, handoff: handoff, repoRoot: root);
  errors.addAll(mb0.localFailures.map((e) => 'MB0: $e'));
  joint.addAll(mb0.externalPending.map((e) => 'MB0: $e'));
  final schema = readContractJson(root, '$multibirdDirectory/multibird-v1.schema.json', errors);
  final api = readContractJson(root, '$multibirdDirectory/multibird-v1.openapi.json', errors);
  final manifest = readContractJson(root, '$multibirdFixtureDirectory/fixture-manifest.json', errors);
  final fixtures = readContractJson(root, '$multibirdFixtureDirectory/fixtures.json', errors);
  final artifactManifest = readContractJson(root, '$multibirdDirectory/mb1-artifacts.json', errors);
  final compatibility = readContractJson(root, '$multibirdDirectory/compatibility-matrix.json', errors);
  void require(bool condition, String message) {
    if (!condition) errors.add(message);
  }

  require(api['openapi'] == '3.1.0' && map(api['info'])['version'] == multibirdDraftVersion, 'OpenAPI dialect/version mismatch');
  require(api['x-contract-status'] == 'app_draft_pending_backend' && api['x-joint-frozen'] == false, 'App draft must not claim joint freeze');
  require(artifactManifest['contract_version'] == multibirdDraftVersion && artifactManifest['joint_frozen'] == false, 'artifact manifest must identify the unfrozen App draft');
  _auditSchemas(schema, errors);
  _auditReferences(api, root, File('${root.path}/$multibirdDirectory/multibird-v1.openapi.json'), errors);
  _auditReferences(schema, root, File('${root.path}/$multibirdDirectory/multibird-v1.schema.json'), errors);
  final paths = map(api['paths']);
  const expectedOperations = {
    'GET /api/v1/recognition-capabilities': 'R0',
    'GET /api/v1/files/{fileId}/bird-recognition': 'N1',
    'POST /api/v1/files/{fileId}/bird-recognition/subjects/{subjectId}/decision': 'N2',
    'POST /api/v1/projects/{projectId}/bird-recognition-summaries/query': 'N3',
    'GET /api/v1/files/{fileId}/bird-recognition/history': 'N4',
  };
  final operations = <String>{};
  for (final entry in paths.entries) {
    for (final method in ['get', 'post', 'put', 'delete', 'patch']) {
      if (map(entry.value)[method] is! Map) continue;
      final key = '${method.toUpperCase()} ${entry.key}';
      operations.add(key);
      final operation = map(map(entry.value)[method]);
      require(operation['x-interface-id'] == expectedOperations[key], 'unexpected interface mapping: $key');
      require(operation['x-read-only'] == (operation['x-interface-id'] != 'N2'), 'read/write scope mismatch: $key');
      final parameters = maps(operation['parameters']);
      require(parameters.any((p) => p['name'] == 'X-Api-Version' && p['in'] == 'header' && p['required'] == true), 'missing API header: $key');
      for (final match in RegExp(r'\{([^}]+)\}').allMatches(entry.key)) {
        require(parameters.any((p) => p['name'] == match.group(1) && p['in'] == 'path' && p['required'] == true), 'missing path parameter: $key');
      }
      if (operation['x-interface-id'] == 'N2') require(parameters.any((p) => p['name'] == 'X-Idempotency-Key' && p['required'] == true), 'N2 idempotency header missing');
      require(map(operation['responses']).containsKey('200'), 'missing success response: $key');
      final id = operation['x-interface-id'];
      const outputs = {'R0': 'CapabilitiesResponse', 'N1': 'SnapshotResponse', 'N2': 'DecisionReceiptResponse', 'N3': 'SummaryPageResponse', 'N4': 'HistoryPageResponse'};
      final successSchema = map(map(map(map(map(operation['responses'])['200'])['content'])['application/json'])['schema']);
      require(successSchema[r'$ref'] == 'multibird-v1.schema.json#/\$defs/${outputs[id]}', 'response schema mismatch: $key');
      if (id == 'N2' || id == 'N3') {
        final bodySchema = map(map(map(map(operation['requestBody'])['content'])['application/json'])['schema']);
        require(bodySchema[r'$ref'] == 'multibird-v1.schema.json#/\$defs/${id == 'N2' ? 'SubjectDecisionRequest' : 'SummaryQuery'}', 'request schema mismatch: $key');
      }
    }
  }
  require(operations.length == expectedOperations.length && operations.containsAll(expectedOperations.keys), 'exactly R0 and N1–N4 must be declared');
  require(map(map(api['components'])['securitySchemes']).containsKey('bearerAuth') && list(api['security']).isNotEmpty, 'Bearer security missing');
  require(manifest['contract_version'] == multibirdDraftVersion && fixtures['contract_version'] == multibirdDraftVersion, 'fixture version mismatch');
  require(fixtures['data_origin'] == 'illustrative_contract_test_data_not_real_model_output', 'fixtures must be marked illustrative');
  require(jsonEqual(manifest['error_http_status'], multibirdErrorStatuses), 'error status catalog mismatch');
  final cases = maps(fixtures['cases']);
  final transitions = maps(fixtures['transitions']);
  final replays = maps(fixtures['receipt_replays']);
  _checkCatalog(cases, list(manifest['required_cases']), 'cases', errors);
  _checkCatalog(transitions, list(manifest['required_transitions']), 'transitions', errors);
  _checkCatalog(replays, list(manifest['required_receipt_replays']), 'receipt_replays', errors);
  final validator = MultiBirdContractValidator(root);
  if (errors.isEmpty) {
    for (final example in cases) {
      final failures = validator.validate(example['schema'] as String, example['value'], context: map(example['context']));
      _checkExpected(example, failures, errors);
    }
    for (final example in transitions) {
      _checkExpected(example, validator.validateTransition(example), errors);
    }
    for (final example in replays) {
      _checkExpected(example, validator.validateReplay(example), errors);
    }
  }
  final coverage = map(manifest['state_coverage']);
  require(coverage.length == mb0StateIds.length && coverage.keys.toSet().containsAll(mb0StateIds), 'all ten MB0 states must be covered');
  for (final state in mb0StateIds) {
    final ids = list(coverage[state]);
    require(ids.isNotEmpty && ids.every((id) => cases.any((c) => c['id'] == id && c['valid'] == true && list(c['tags']).contains(state))), 'missing positive state fixture: $state');
  }
  for (final code in multibirdErrorStatuses.keys) {
    require(cases.any((c) => c['schema'] == 'Error' && c['valid'] == true && map(c['value'])['error_code'] == code && map(c['context'])['http_status'] == multibirdErrorStatuses[code]), 'missing error fixture: $code');
  }
  for (final id in ['legacy_box', 'future_version', 'auth_or_transport', 'inconsistent_capability', 'legacy_single_result', 'new_single_subject', 'legacy_species_write', 'offline_downgrade', 'query_copy', 'receipt_after_reanalysis']) {
    require(maps(compatibility['rules']).where((r) => r['id'] == id).length == 1, 'missing compatibility rule: $id');
  }
  final artifacts = maps(artifactManifest['artifacts']);
  require(artifacts.isNotEmpty, 'artifact digest inventory missing');
  for (final artifact in artifacts) {
    _verifyHash(root, artifact, errors, 'artifact');
  }
  for (final path in [
    '$multibirdDirectory/multibird-v1.schema.json',
    '$multibirdDirectory/multibird-v1.openapi.json',
    '$multibirdFixtureDirectory/fixtures.json',
    '$multibirdFixtureDirectory/fixture-manifest.json',
    '$multibirdDirectory/PROTOCOL.md',
    '$multibirdDirectory/compatibility-matrix.json',
  ]) {
    require(artifacts.any((a) => a['path'] == path), 'artifact not locked for review: $path');
  }
  if (signoff['status'] != 'accepted_joint_inputs' || signoff['joint_frozen'] != true) joint.add('MB1 joint sign-off pending');
  final inventoryFile = File('${root.path}/$multibirdDirectory/mb1-artifacts.json');
  if (!inventoryFile.existsSync() || signoff['reviewed_artifact_manifest_sha256'] != sha256.convert(inventoryFile.readAsBytesSync()).toString()) joint.add('MB1 sign-off does not bind the current artifact inventory');
  _verifyHash(root, map(signoff['review_record']), joint, 'MB1 review record');
  for (final role in ['protocol', 'flutter_core', 'box_api', 'qa_release']) {
    final approval = map(map(signoff['approvals'])[role]);
    if (approval['accepted'] != true || approval['contact'] is! String || (approval['contact'] as String).trim().isEmpty || approval['contact'] != map(map(handoff['owners'])[role])['contact']) {
      joint.add('MB1 approval missing or inconsistent: $role');
    }
  }
  for (final decision in maps(baseline['decisions'])) {
    if (!list(signoff['accepted_decisions']).contains(decision['id'])) joint.add('MB1 decision not accepted: ${decision['id']}');
  }
  for (final topic in ['identity_revision', 'coordinates', 'score_mapping', 'transaction_idempotency', 'legacy_projection', 'history_cursor', 'limits_truncation', 'capabilities_errors']) {
    if (map(signoff['review_topics'])[topic] != true) joint.add('MB1 topic pending: $topic');
  }
  return Mb1ValidationResult(errors, joint, {
    'operations': operations.length,
    'schemas': map(schema[r'$defs']).length,
    'cases': cases.length,
    'positive_cases': cases.where((c) => c['valid'] == true).length,
    'negative_cases': cases.where((c) => c['valid'] == false).length,
    'transitions': transitions.length,
    'receipt_replays': replays.length,
    'states': coverage.length,
  });
}

void _checkCatalog(List<Map<String, dynamic>> entries, List<dynamic> required, String label, List<String> errors) {
  final ids = entries.map((c) => c['id']).toSet();
  if (entries.isEmpty || ids.length != entries.length || required.toSet().length != required.length || ids.length != required.length || !ids.containsAll(required)) errors.add('$label catalog missing/duplicated');
  if (entries.any((e) => e['valid'] is! bool)) errors.add('$label valid flag missing');
}

void _checkExpected(Map<String, dynamic> example, List<String> failures, List<String> errors) {
  if (example['valid'] == true) {
    errors.addAll(failures.map((e) => '${example['id']}: $e'));
  } else if (failures.isEmpty || example['expected_error'] is! String || !failures.any((e) => e.startsWith(example['expected_error'] as String))) {
    errors.add('${example['id']}: expected rejection ${example['expected_error']}; got ${failures.join(', ')}');
  }
}

void _verifyHash(Directory root, Map<String, dynamic> reference, List<String> errors, String label) {
  final path = reference['path'];
  final expected = reference['sha256'];
  if (path is! String || expected is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(expected)) {
    errors.add('$label needs path and SHA256');
    return;
  }
  try {
    final file = File(path).isAbsolute ? File(path) : File('${root.path}/$path');
    if (sha256.convert(file.readAsBytesSync()).toString() != expected) errors.add('$label fingerprint mismatch: $path');
  } on FileSystemException {
    errors.add('$label file unreadable: $path');
  }
}

List<String> auditMultibirdSchemaBundle(Map<String, dynamic> bundle) {
  final errors = <String>[];
  _auditSchemas(bundle, errors);
  return errors;
}

void _auditSchemas(Map<String, dynamic> bundle, List<String> errors) {
  const supported = {
    r'$schema',
    r'$id',
    r'$defs',
    r'$ref',
    'title',
    'description',
    'default',
    'type',
    'properties',
    'required',
    'additionalProperties',
    'minimum',
    'maximum',
    'exclusiveMinimum',
    'exclusiveMaximum',
    'enum',
    'const',
    'items',
    'minItems',
    'maxItems',
    'uniqueItems',
    'minLength',
    'maxLength',
    'pattern',
    'format',
    'allOf',
    'oneOf',
    'anyOf',
    'if',
    'then',
    'else',
  };
  void visit(Map<String, dynamic> schema, String path) {
    for (final key in schema.keys) {
      if (!supported.contains(key)) errors.add('unsupported schema keyword at $path: $key');
    }
    for (final collection in ['properties', r'$defs']) {
      for (final e in map(schema[collection]).entries) {
        if (e.value is Map) visit(map(e.value), '$path/$collection/${e.key}');
      }
    }
    for (final key in ['items', 'additionalProperties', 'if', 'then', 'else']) {
      if (schema[key] is Map) visit(map(schema[key]), '$path/$key');
    }
    for (final key in ['allOf', 'oneOf', 'anyOf']) {
      for (final value in maps(schema[key])) {
        visit(value, '$path/$key');
      }
    }
    if (schema.containsKey(r'$ref') && schema.keys.any((k) => !{r'$ref', 'description', 'title'}.contains(k))) errors.add('unsupported ref sibling at $path');
    if (schema['format'] != null && !{'date-time', 'uri'}.contains(schema['format'])) errors.add('unsupported format at $path');
  }

  if (bundle[r'$schema'] != 'https://json-schema.org/draft/2020-12/schema' || map(bundle[r'$defs']).isEmpty) errors.add('schema dialect/definitions missing');
  visit(bundle, '#');
}

void _auditReferences(Object? value, Directory root, File document, List<String> errors) {
  if (value is Map) {
    final reference = value[r'$ref'];
    if (reference is String) {
      final parts = reference.split('#');
      if (parts.length != 2 || (parts.first.isNotEmpty && parts.first != 'multibird-v1.schema.json') || !parts.last.startsWith('/\$defs/')) {
        errors.add('unsupported reference: $reference');
      } else {
        final file = parts.first.isEmpty ? document : File('${document.parent.path}/${parts.first}');
        final decoded = readContractJson(root, file.path, errors);
        if (!map(decoded[r'$defs']).containsKey(parts.last.substring('/\$defs/'.length))) errors.add('unresolved reference: $reference');
      }
    }
    for (final child in value.values) {
      _auditReferences(child, root, document, errors);
    }
  } else if (value is List) {
    for (final child in value) {
      _auditReferences(child, root, document, errors);
    }
  }
}
