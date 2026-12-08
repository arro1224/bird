import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

const _directory = 'docs/contracts/proposals/multibird-v1';

const mb0DecisionPolicies = <String, String>{
  'edit_scope': 'subject_species_only',
  'filtered_subjects': 'read_only',
  'primary_subject': 'fixed_per_revision',
  'selection': 'ui_only',
  'identity': 'subject_id_and_revision',
  'human_override': 'separate_from_ai',
  'photo_operations': 'photo_scoped',
  'score': 'explicit_source_and_scale',
  'query_and_counts': 'legacy_photo_semantics',
  'empty_and_legacy': 'capability_aware',
  'coordinates': 'upright_normalized_contain',
  'write_consistency': 'atomic_receipt_and_projection',
  'offline': 'separate_journal_shared_lock',
  'contract': 'additive_draft',
};

const mb0StateIds = {'GALLERY', 'A1', 'A2', 'A3', 'A4', 'A5', 'A6', 'C1', 'C2', 'C3'};
const mb0RequiredFindings = {
  'four_targets',
  'stable_subject_identity',
  'revision_scope',
  'upright_bbox_mapping',
  'primary_membership',
  'per_subject_filter_reason',
  'score_source_scale',
};

/// Checks recorded inputs, not server availability, deployment, or release readiness.
class Mb0ReadinessResult {
  const Mb0ReadinessResult(this.localFailures, this.externalPending);

  final List<String> localFailures;
  final List<String> externalPending;
  bool get localReady => localFailures.isEmpty;
  bool get jointInputsReady => localReady && externalPending.isEmpty;

  Map<String, dynamic> toJson() => {
    'batch': 'MB0',
    'local_ready': localReady,
    'joint_inputs_ready': jointInputsReady,
    'can_prepare_mb1_draft': localReady,
    'backend_http_verified': false,
    'deployment_verified': false,
    'release_ready': false,
    'status': !localReady
        ? 'local_invalid'
        : jointInputsReady
        ? 'recorded_joint_inputs_complete_review_required'
        : 'local_ready_backend_pending',
    'local_failures': localFailures,
    'external_pending': externalPending,
  };
}

class Mb0ReadinessValidator {
  const Mb0ReadinessValidator._();

  static Mb0ReadinessResult validate({
    required Map<String, dynamic> baseline,
    required Map<String, dynamic> matrix,
    required Map<String, dynamic> design,
    required Map<String, dynamic> handoff,
    required Directory repoRoot,
    bool verifyDesign = false,
    Iterable<String> initialLocalFailures = const [],
    Iterable<String> initialExternalPending = const [],
  }) {
    final local = [...initialLocalFailures];
    final external = [...initialExternalPending];
    void requireLocal(bool condition, String message) {
      if (!condition) local.add(message);
    }

    requireLocal(baseline['schema_version'] == 1 && baseline['batch'] == 'MB0', 'baseline must identify MB0 schema 1');
    final decisions = _maps(baseline['decisions']);
    for (final entry in mb0DecisionPolicies.entries) {
      final matches = decisions.where((d) => d['topic'] == entry.key).toList();
      requireLocal(matches.length == 1, 'decision must appear once: ${entry.key}');
      if (matches.length != 1) continue;
      final decision = matches.single;
      requireLocal(decision['policy'] == entry.value, 'decision policy mismatch: ${entry.key}');
      requireLocal(decision['status'] == 'accepted_app_baseline', 'decision is not accepted for App: ${entry.key}');
      requireLocal(_usable(decision['reason']) && _usable(decision['decision']), 'decision/reason missing: ${entry.key}');
    }

    for (final section in ['protected_artifacts', 'source_evidence', 'mb0_artifacts']) {
      final entries = _maps(baseline[section]);
      requireLocal(entries.isNotEmpty, 'baseline.$section must not be empty');
      for (final item in entries) {
        _verifyFile(item, repoRoot, local, section);
      }
    }
    final protectedPaths = _maps(baseline['protected_artifacts']).map((v) => v['path']).toSet();
    for (final path in [
      'docs/contracts/birdbox-v1-freeze.json',
      'docs/contracts/birdbox-v1.openapi.yaml',
      'docs/contracts/schemas/photo.schema.json',
      'docs/contracts/schemas/user-decision-patch.schema.json',
      'test/contracts/fixtures/photo.response.json',
    ]) {
      requireLocal(protectedPaths.contains(path), 'required frozen evidence is missing: $path');
    }

    final states = _maps(matrix['states']);
    final designFiles = _maps(design['files']);
    requireLocal(states.length == mb0StateIds.length, 'matrix must contain exactly ten states');
    for (final id in mb0StateIds) {
      final matches = states.where((s) => s['id'] == id).toList();
      requireLocal(matches.length == 1, 'state must appear once: $id');
      if (matches.length != 1) continue;
      final state = matches.single;
      requireLocal(designFiles.where((f) => f['path'] == state['design_path']).length == 1, 'state design source missing/duplicated: $id');
      requireLocal(_list(state['required_facts']).isNotEmpty && _list(state['interfaces']).isNotEmpty, 'state facts/interfaces missing: $id');
      requireLocal(_list(state['acceptance_cases']).isNotEmpty && _usable(state['behavior']), 'state acceptance conditions missing: $id');
      if (id == 'C1') requireLocal(state['write_scope'] == 'subject_species_only', 'C1 must not combine photo tags with subject save');
      if (id == 'A5' || id == 'A6') requireLocal(state['write_scope'] == 'none', 'filtered state must remain read-only: $id');
    }
    if (verifyDesign) {
      requireLocal(_usable(design['source_root']), 'design source_root missing');
      final designRoot = Directory(_text(design['source_root']));
      requireLocal(designFiles.isNotEmpty, 'design manifest is empty');
      for (final file in designFiles) {
        _verifyFile(file, designRoot, local, 'original_design');
      }
    }

    void requireExternal(bool condition, String message) {
      if (!condition) external.add(message);
    }

    void fields(Map<String, dynamic> object, String prefix, List<String> names) {
      for (final name in names) {
        requireExternal(_usable(object[name]), '$prefix.$name is required');
      }
    }

    requireExternal(handoff['schema_version'] == 1 && handoff['batch'] == 'MB0', 'handoff must identify MB0 schema 1');
    final backend = _map(handoff['backend']);
    fields(backend, 'backend', ['repository', 'branch']);
    requireExternal(_hex(backend['commit'], 40), 'backend.commit must be the full current source SHA');
    requireExternal(backend['verification'] == 'current_source_reviewed', 'backend source has not been independently reviewed; historical reports are insufficient');
    _verifyFile(_map(backend['source_review']), repoRoot, external, 'backend.source_review');
    fields(_map(handoff['database']), 'database', ['schema_version', 'migration_plan', 'rollback_plan']);
    final algorithm = _map(handoff['algorithm']);
    fields(algorithm, 'algorithm', ['model_version', 'subject_identity_policy', 'coordinate_policy', 'primary_selection_policy', 'filter_and_threshold_policy', 'truncation_policy']);
    requireExternal(_hex(algorithm['model_sha256'], 64), 'algorithm.model_sha256 is required');
    requireExternal(algorithm['max_subjects'] is int && (algorithm['max_subjects'] as int) > 0, 'algorithm.max_subjects must be a positive confirmed limit');
    final score = _map(algorithm['score_mapping']);
    fields(score, 'algorithm.score_mapping', ['legacy_interpretation', 'display_policy']);
    requireExternal({'confirmed', 'unavailable_by_design'}.contains(score['status']), 'algorithm.score_mapping.status must be confirmed or unavailable_by_design');
    if (score['status'] == 'confirmed') {
      fields(score, 'algorithm.score_mapping', ['source']);
      requireExternal(score['scale_max'] is num && (score['scale_max'] as num).isFinite && (score['scale_max'] as num) > 0, 'confirmed score scale_max must be positive and finite');
    }
    fields(_map(handoff['compatibility']), 'compatibility', ['legacy_primary_projection', 'reanalysis_human_decision_policy', 'transaction_and_idempotency']);
    final owners = _map(handoff['owners']);
    for (final role in ['protocol', 'flutter_core', 'box_api', 'qa_release']) {
      final owner = _map(owners[role]);
      requireExternal(_usable(owner['contact']) && owner['reviewed'] == true, 'owners.$role needs an actual contact and review');
    }
    final review = _map(handoff['review']);
    requireExternal(review['status'] == 'accepted_joint_inputs', 'joint input review has not been accepted');
    _verifyFile(_map(review['record']), repoRoot, external, 'review.record');
    final output = _map(handoff['real_output']);
    requireExternal(output['origin'] == 'real_model_output', 'real_output must be actual model output, not design/mock/fixture');
    requireExternal(_usable(output['model_version']) && output['model_version'] == algorithm['model_version'], 'real_output.model_version must match the reviewed model');
    for (final name in ['original_image', 'raw_output', 'mapping_review']) {
      _verifyFile(_map(output[name]), repoRoot, external, 'real_output.$name');
    }
    for (final finding in mb0RequiredFindings) {
      requireExternal(_list(output['verified_findings']).contains(finding), 'real_output mapping review missing: $finding');
    }
    // Deployment and an HTTP URL intentionally belong to MB2, not this input gate.
    return Mb0ReadinessResult(local, external);
  }
}

void _verifyFile(Map<String, dynamic> reference, Directory root, List<String> failures, String label) {
  if (!_usable(reference['path']) || !_hex(reference['sha256'], 64)) {
    failures.add('$label requires a file path and SHA256');
    return;
  }
  try {
    final file = _resolve(root, _text(reference['path']));
    if (!file.existsSync()) {
      failures.add('$label file missing: ${reference['path']}');
    } else if (sha256.convert(file.readAsBytesSync()).toString() != _text(reference['sha256']).toLowerCase()) {
      failures.add('$label fingerprint mismatch: ${reference['path']}');
    }
  } on FileSystemException {
    failures.add('$label file cannot be read');
  }
}

File _resolve(Directory root, String path) => File(path).isAbsolute ? File(path) : File('${root.path}/$path');
Map<String, dynamic> _map(dynamic value) => value is Map ? Map<String, dynamic>.from(value) : {};
List<dynamic> _list(dynamic value) => value is List ? value : [];
List<Map<String, dynamic>> _maps(dynamic value) => _list(value).whereType<Map>().map(Map<String, dynamic>.from).toList();
String _text(dynamic value) => value is String ? value.trim() : '';
bool _usable(dynamic value) => _text(value).isNotEmpty && !{'pending', 'unknown', 'todo', 'tbd', 'n/a', '待补', '待确认'}.contains(_text(value).toLowerCase());
bool _hex(dynamic value, int length) => RegExp('^[0-9a-fA-F]{$length}\$').hasMatch(_text(value));

void main(List<String> arguments) {
  var handoffPath = '$_directory/mb0-backend-handoff.template.json';
  String? reportPath;
  var joint = false;
  var verifyDesign = false;
  for (var i = 0; i < arguments.length; i++) {
    switch (arguments[i]) {
      case '--joint':
        joint = true;
      case '--verify-design':
        verifyDesign = true;
      case '--handoff' || '--report':
        final option = arguments[i];
        if (i + 1 >= arguments.length || arguments[i + 1].startsWith('--')) {
          stderr.writeln('$option requires a path');
          exitCode = 64;
          return;
        }
        final value = arguments[++i];
        if (option == '--handoff') {
          handoffPath = value;
        } else {
          reportPath = value;
        }
      default:
        stderr.writeln('Unknown option: ${arguments[i]}');
        exitCode = 64;
        return;
    }
  }
  final local = <String>[];
  final external = <String>[];
  Map<String, dynamic> read(String path, List<String> failures) {
    try {
      final value = jsonDecode(File(path).readAsStringSync());
      if (value is Map<String, dynamic>) return value;
    } on Object {
      // Diagnostics deliberately omit file contents and any supplied credentials.
    }
    failures.add('Cannot read a JSON object: $path');
    return {};
  }

  final baseline = read('$_directory/mb0-baseline.json', local);
  final matrix = read('$_directory/mb0-state-matrix.json', local);
  final design = read('$_directory/mb0-design-manifest.json', local);
  final handoff = read(handoffPath, external);
  final result = Mb0ReadinessValidator.validate(
    baseline: baseline,
    matrix: matrix,
    design: design,
    handoff: handoff,
    repoRoot: Directory.current,
    verifyDesign: verifyDesign,
    initialLocalFailures: local,
    initialExternalPending: external,
  );
  final report = {
    ...result.toJson(),
    'checked_at': DateTime.now().toUtc().toIso8601String(),
    'mode': joint ? 'joint_inputs' : 'local',
    'design_source_files_verified': verifyDesign && result.localReady,
    'handoff_file': handoffPath,
    'decision_count': _list(baseline['decisions']).length,
    'state_count': _list(matrix['states']).length,
    'design_file_count': _list(design['files']).length,
    'protected_file_count': _list(baseline['protected_artifacts']).length,
  };
  final encoded = '${const JsonEncoder.withIndent('  ').convert(report)}\n';
  if (reportPath != null) {
    try {
      File(reportPath).writeAsStringSync(encoded);
    } on FileSystemException {
      stderr.writeln('Cannot write readiness report');
      exitCode = 74;
      return;
    }
  }
  stdout.write(encoded);
  if (!(joint ? result.jointInputsReady : result.localReady)) exitCode = 2;
}
