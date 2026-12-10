import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'contract_validator.dart' show JsonSchemaSubsetValidator;
import 'multibird_contract_validator.dart' show MultiBirdContractValidator, validateMultiBirdContracts;

const galleryContractDirectory = 'docs/contracts/proposals/multibird-gallery-v1/supplement-1';
const galleryFixtureDirectory = 'test/contracts/multibird-gallery-v1';
const galleryContractVersion = 'multibird-gallery-v1';
const galleryClassificationRule = 'completed-detection-min2-v1';
const galleryContractHeader = 'X-BirdBox-Multibird-Gallery';
const galleryErrorStatuses = {
  'INVALID_REQUEST': 400,
  'INVALID_CURSOR': 400,
  'CURSOR_QUERY_MISMATCH': 400,
  'CONTRACT_HEADER_REQUIRED': 400,
  'AUTH_REQUIRED': 401,
  'SESSION_EXPIRED': 401,
  'FORBIDDEN': 403,
  'PROJECT_NOT_FOUND': 404,
  'MULTIBIRD_GALLERY_UNSUPPORTED': 404,
  'PROJECT_SNAPSHOT_CHANGED': 409,
  'GALLERY_CURSOR_EXPIRED': 410,
  'GALLERY_FILTER_UNSUPPORTED': 422,
  'RATE_LIMITED': 429,
  'INTERNAL_ERROR': 500,
  'GALLERY_INDEX_NOT_READY': 503,
  'DEVICE_BUSY': 503,
};
const _filterDefaults = <String, dynamic>{
  'bird_count_min': null,
  'species': null,
  'search': null,
  'min_score': null,
  'min_confidence': null,
  'tags': <String>[],
  'keep_state': null,
  'analysis_state': null,
  'clarity_state': null,
  'recognition_state': null,
  'recommended_only': false,
  'group_id': null,
  'scene_id': null,
};
Map<String, dynamic> _map(Object? raw) => raw is Map ? Map<String, dynamic>.from(raw) : {};
List<Map<String, dynamic>> _maps(Object? raw) => raw is List ? raw.map(_map).toList() : [];
List<dynamic> _list(Object? raw) => raw is List ? raw : [];
String _norm(Object? value) => value?.toString().trim().toLowerCase() ?? '';
Object? _canonical(Object? value) => value is Map
    ? {for (final key in value.keys.map((k) => k.toString()).toList()..sort()) key: _canonical(value[key])}
    : value is List
    ? value.map(_canonical).toList()
    : value;
bool _equal(Object? a, Object? b) => jsonEncode(_canonical(a)) == jsonEncode(_canonical(b));

/// Reference contract checks only. This does not wire HTTP, DTOs or UI into App.
class MultiBirdGalleryContractValidator {
  MultiBirdGalleryContractValidator(this.root) : subset = JsonSchemaSubsetValidator(root), multibird = MultiBirdContractValidator(root), schemaFile = File('${root.path}/$galleryContractDirectory/multibird-gallery-v1.schema.json');
  final Directory root;
  final JsonSchemaSubsetValidator subset;
  final MultiBirdContractValidator multibird;
  final File schemaFile;
  List<String> shape(String name, Object? value) => subset.validate(value, {r'$ref': '#/\$defs/$name'}, schemaFile).map((e) => 'schema: $e').toList();
  Map<String, dynamic> _extension(Map<String, dynamic> caps) => _map(_map(caps['data'])['multibird_gallery']);
  bool recognizesGallery(Map<String, dynamic> caps) => _extension(caps)['contract_version'] == galleryContractVersion;
  bool _n3(Map<String, dynamic> caps) {
    final value = _map(_map(caps['data'])['multibird']);
    return value['contract_version'] == 'multibird-v1' && value['summaries'] == true;
  }

  List<String> validate(String name, Object? value, {Map<String, dynamic> context = const {}}) {
    final errors = shape(name, value);
    if (errors.isNotEmpty) return errors;
    final raw = _map(value);
    switch (name) {
      case 'CapabilitiesResponse':
        _capabilities(raw, errors);
      case 'ListRequest':
        _request(raw, context, errors);
      case 'GalleryPageResponse':
        _page(raw, context, errors);
      case 'MembershipCase':
        final summary = _map(raw['summary']);
        final invalid = multibird.validate('Summary', summary);
        if (invalid.isNotEmpty) {
          errors.addAll(invalid.map((e) => 'summary: $e'));
        } else if (_category(summary) != raw['expected_category']) {
          errors.add('membership: category must follow completed detection count');
        }
      case 'Dataset':
        _dataset(raw, errors);
      case 'AvailabilityCase':
        final caps = _map(raw['capabilities']);
        if (caps.isNotEmpty) _capabilities(caps, errors);
        if (errors.isEmpty && availability(raw) != raw['expected_mode']) errors.add('availability: wrong mode');
      case 'CountPresentation':
        _presentation(raw, context, errors);
      case 'CopySelectionProof':
        _copy(raw, context, errors);
      case 'Error':
        if (context.containsKey('http_status') && context['http_status'] != galleryErrorStatuses[raw['error_code']]) errors.add('error: wrong HTTP status');
        if (raw['error_code'] == 'PROJECT_SNAPSHOT_CHANGED') {
          final version = _map(raw['details'])['current_project_version'];
          if (version is! int || version < 0 || version > 9007199254740991) errors.add('error: missing current project version');
        }
      case 'Transition':
        _transition(raw, errors);
    }
    return errors;
  }

  void _capabilities(Map<String, dynamic> raw, List<String> errors) {
    errors.addAll(multibird.validate('CapabilitiesResponse', raw).map((e) => 'capability: $e'));
    if (!recognizesGallery(raw)) return;
    final gallery = _extension(raw);
    errors.addAll(shape('CapabilitiesExtension', gallery).map((e) => 'capability: $e'));
    if ((gallery['list_filter'] == true || gallery['project_counts'] == true) && !_n3(raw)) errors.add('capability: gallery filtering/counts require recognized N3 summaries');
  }

  Map<String, dynamic> normalizeFilter(Map<String, dynamic> query) {
    final normalized = {for (final entry in _filterDefaults.entries) entry.key: query.containsKey(entry.key) ? query[entry.key] : entry.value};
    for (final key in ['species', 'search']) {
      if (normalized[key] is String) normalized[key] = _norm(normalized[key]);
    }
    normalized['tags'] = _list(normalized['tags']).map(_norm).toSet().toList()..sort(_codePointCompare);
    return normalized;
  }

  void _request(Map<String, dynamic> request, Map<String, dynamic> context, List<String> errors) {
    final query = _map(request['query']), caps = _map(context['capabilities']);
    if (query.containsKey('cursor') && !query.containsKey('expected_project_version')) errors.add('cursor: continuation requires project version');
    if (caps.isNotEmpty) {
      _capabilities(caps, errors);
      if (!recognizesGallery(caps)) {
        errors.add('capability: opt-in request requires a recognized extension');
        return;
      }
      const extended = {'bird_count_min', 'species', 'search', 'min_score', 'min_confidence', 'tags', 'clarity_state', 'recognition_state', 'recommended_only'};
      if (_extension(caps)['list_filter'] != true && query.keys.any(extended.contains)) errors.add('capability: list filtering was not advertised');
    }
  }

  String classify(Map<String, dynamic> summary) {
    final errors = multibird.validate('Summary', summary);
    if (errors.isNotEmpty) throw FormatException(errors.join('; '));
    return _category(summary);
  }

  String _category(Map<String, dynamic> s) {
    if (s['availability'] != 'ready') return 'unknown';
    return (s['candidate_count'] as int) >= 2 || s['truncated'] == true
        ? 'multi'
        : s['candidate_count'] == 0
        ? 'no_bird'
        : 'single';
  }

  void _dataset(Map<String, dynamic> data, List<String> errors) {
    final ids = <String>{};
    for (final row in _maps(data['rows'])) {
      final p = _map(row['photo']), s = _map(row['summary']);
      final invalid = multibird.validate('Summary', s);
      if (invalid.isNotEmpty) {
        errors.addAll(invalid.map((e) => 'dataset: $e'));
        continue;
      }
      if (!ids.add(p['file_id'] as String) || p['file_id'] != s['file_id'] || p['version'] != s['photo_version'] || s['availability'] == 'not_found') errors.add('dataset: inconsistent photo identity/version');
    }
  }

  Map<String, dynamic> projectCounts(Map<String, dynamic> dataset) {
    final categories = _maps(dataset['rows']).map((r) => _category(_map(r['summary']))).toList();
    return {
      'scope': 'project_snapshot',
      'project_photo_count': categories.length,
      'no_bird_photo_count': categories.where((c) => c == 'no_bird').length,
      'single_bird_photo_count': categories.where((c) => c == 'single').length,
      'multibird_photo_count': categories.where((c) => c == 'multi').length,
      'unknown_photo_count': categories.where((c) => c == 'unknown').length,
    };
  }

  List<Map<String, dynamic>> matchingRows(Map<String, dynamic> dataset, Map<String, dynamic> query) {
    final rows = _maps(dataset['rows']).where((r) => _matches(_map(r['photo']), _map(r['summary']), query)).toList();
    final sort = query['sort']?.toString() ?? 'captured_at_desc';
    rows.sort((a, b) => _compare(_map(a['photo']), _map(b['photo']), sort));
    return rows;
  }

  Iterable<String> _speciesValues(Map<String, dynamic> p) sync* {
    if (p['user_species'] is String) yield p['user_species'] as String;
    for (final c in _maps(_map(p['recognition'])['species_topn'])) {
      for (final key in ['name', 'species_id', 'english_name', 'latin_name']) {
        if (c[key] is String && (c[key] as String).isNotEmpty) yield c[key] as String;
      }
    }
  }

  bool _matches(Map<String, dynamic> p, Map<String, dynamic> s, Map<String, dynamic> q) {
    if (q['bird_count_min'] != null && _category(s) != 'multi') return false;
    final candidates = _maps(_map(p['recognition'])['species_topn']), recognition = _map(p['recognition']);
    final species = _speciesValues(p).map(_norm).toList();
    if (_norm(q['species']).isNotEmpty && !species.any((v) => v.contains(_norm(q['species'])))) return false;
    final searchable = [_norm(p['filename']), ..._list(p['user_tags']).map(_norm), ...species];
    if (_norm(q['search']).isNotEmpty && !searchable.any((v) => v.contains(_norm(q['search'])))) return false;
    if (q['min_score'] != null && _score(p) < (q['min_score'] as num)) return false;
    if (q['min_confidence'] != null && _confidence(p) < (q['min_confidence'] as num)) return false;
    final tags = _list(p['user_tags']).map(_norm).toSet();
    if (!_list(q['tags']).map(_norm).every(tags.contains)) return false;
    if (q['keep_state'] != null && (q['keep_state'] == 'keep' ? !['keep', 'featured'].contains(p['keep_state']) : p['keep_state'] != q['keep_state'])) return false;
    for (final key in ['analysis_state', 'clarity_state', 'group_id', 'scene_id']) {
      if (q[key] != null && p[key] != q[key]) return false;
    }
    if (q['recommended_only'] == true && p['is_recommended'] != true) return false;
    final completed = ['completed', 'low_confidence'].contains(p['analysis_state']) && recognition['_app_original_verified'] != false;
    final verdict = recognition['verdict'];
    final high = completed && (verdict != null ? verdict == 'high' && _norm(recognition['top1_class']).isNotEmpty : candidates.isNotEmpty && recognition['low_confidence'] != true);
    final review = completed && (verdict != null ? ['medium', 'unknown'].contains(verdict) : recognition.isEmpty || recognition['low_confidence'] == true || candidates.isEmpty);
    if (q['recognition_state'] == 'recognized' && !high) return false;
    if (q['recognition_state'] == 'needs_review' && !review) return false;
    if (q['recognition_state'] == 'unknown' && (!review || (verdict != null ? verdict != 'unknown' : candidates.isNotEmpty))) return false;
    return true;
  }

  num _metric(Object? raw) => raw is num && raw.isFinite ? raw : -1;
  num _score(Map<String, dynamic> p) => _metric(_map(p['rating'])['total_score']);
  num _confidence(Map<String, dynamic> p) {
    final candidates = _maps(_map(p['recognition'])['species_topn']);
    return candidates.isEmpty ? -1 : _metric(candidates.first['confidence']);
  }

  int _time(Map<String, dynamic> p) => DateTime.tryParse(p['captured_at']?.toString() ?? '')?.millisecondsSinceEpoch ?? 0;
  int _compare(Map<String, dynamic> a, Map<String, dynamic> b, String sort) {
    final result = switch (sort) {
      'score_desc' => _score(b).compareTo(_score(a)),
      'score_asc' => _score(a).compareTo(_score(b)),
      'confidence_desc' => _confidence(b).compareTo(_confidence(a)),
      'confidence_asc' => _confidence(a).compareTo(_confidence(b)),
      'filename_asc' => _codePointCompare(_norm(a['filename']), _norm(b['filename'])),
      'filename_desc' => _codePointCompare(_norm(b['filename']), _norm(a['filename'])),
      'captured_at_asc' => _time(a).compareTo(_time(b)),
      'recommended_desc' =>
        a['is_recommended'] == b['is_recommended']
            ? _score(b).compareTo(_score(a))
            : a['is_recommended'] == true
            ? -1
            : 1,
      _ => _time(b).compareTo(_time(a)),
    };
    return result == 0 ? _codePointCompare(a['file_id'] as String, b['file_id'] as String) : result;
  }

  void _page(Map<String, dynamic> raw, Map<String, dynamic> context, List<String> errors) {
    final data = _map(raw['data']), meta = _map(data['multibird_gallery']), request = _map(context['request']);
    errors.addAll(validate('ListRequest', request, context: context));
    if (errors.isNotEmpty) return;
    final query = _map(request['query']), caps = _map(context['capabilities']), dataset = _map(context['dataset']);
    final items = _maps(data['items']), seen = _list(context['seen_file_ids']).cast<String>(), ids = items.map((p) => p['file_id'] as String).toList();
    if (ids.toSet().length != ids.length || seen.toSet().length != seen.length || ids.any(seen.contains)) errors.add('page: duplicate or already returned photo');
    if (meta['project_id'] != request['project_id'] || data['version'] != meta['project_version'] || query['expected_project_version'] != null && query['expected_project_version'] != data['version']) {
      errors.add('page: project scope/version mismatch');
    }
    if (!_equal(meta['applied_filter'], normalizeFilter(query)) || meta['sort'] != (query['sort'] ?? 'captured_at_desc') || meta['page_size'] != (query['page_size'] ?? 60)) errors.add('page: query echo mismatch');
    if (items.length > (query['page_size'] as int? ?? 60) || data['has_more'] == true && (items.isEmpty || data['next_cursor'] == null || data['next_cursor'] == query['cursor']) || data['has_more'] == false && data['next_cursor'] != null) {
      errors.add('page: pagination does not progress');
    }
    if (query['cursor'] != null) {
      final origin = _map(context['cursor_origin']);
      if (origin.isEmpty ||
          origin['device_id'] != meta['device_id'] ||
          origin['project_id'] != meta['project_id'] ||
          origin['project_version'] != meta['project_version'] ||
          !_equal(origin['applied_filter'], meta['applied_filter']) ||
          origin['sort'] != meta['sort'] ||
          origin['page_size'] != meta['page_size']) {
        errors.add('cursor: scope/filter/version mismatch');
      }
    } else if (seen.isNotEmpty) {
      errors.add('page: first page cannot contain prior progress');
    }
    final stats = _map(meta['project_counts']), matched = meta['matched_photo_count'];
    if (caps.isNotEmpty) {
      final countsSupported = _extension(caps)['project_counts'] == true;
      if (countsSupported ? (meta['project_counts'] == null || matched == null) : (meta['project_counts'] != null || matched != null)) errors.add('page: count fields disagree with capability');
    }
    if (stats.isNotEmpty) {
      final total = stats['project_photo_count'] as int, multi = stats['multibird_photo_count'] as int;
      final sum = ['no_bird_photo_count', 'single_bird_photo_count', 'multibird_photo_count', 'unknown_photo_count'].fold<int>(0, (n, k) => n + (stats[k] as int));
      if (total != sum || matched != null && (matched as int) > total || query['bird_count_min'] != null && matched != null && (matched as int) > multi) errors.add('page: invalid project photo counts');
      if (matched != null) {
        final matchedCount = matched as int;
        final observed = seen.length + items.length;
        if (observed > matchedCount || data['has_more'] == true && observed >= matchedCount || data['has_more'] == false && observed != matchedCount) errors.add('page: count contradicts pagination completion');
      }
    }
    if (dataset.isNotEmpty) {
      final invalid = validate('Dataset', dataset);
      if (invalid.isNotEmpty) {
        errors.addAll(invalid.map((e) => 'page: $e'));
        return;
      }
      if (meta['device_id'] != dataset['device_id'] || meta['project_id'] != dataset['project_id'] || meta['project_version'] != dataset['project_version']) errors.add('page: snapshot dataset scope mismatch');
      final source = {for (final r in _maps(dataset['rows'])) _map(r['photo'])['file_id']: _map(r['photo'])};
      for (final item in items) {
        if (source[item['file_id']] == null || item['version'] != source[item['file_id']]!['version']) errors.add('page: photo version mismatch');
      }
      final all = matchingRows(dataset, query), expectedIds = all.skip(seen.length).take(query['page_size'] as int? ?? 60).map((r) => _map(r['photo'])['file_id']).toList();
      if (!_equal(ids, expectedIds) || !_equal(seen, all.take(seen.length).map((r) => _map(r['photo'])['file_id']).toList())) errors.add('page: filtered results or stable order mismatch');
      if (stats.isNotEmpty && (!_equal(stats, projectCounts(dataset)) || matched != all.length)) errors.add('page: counts must cover the complete project snapshot');
    }
  }

  String availability(Map<String, dynamic> raw) {
    final status = raw['error_status'];
    if (status == 401 || status == 403) return 'reauth';
    if (status == 404) return 'unsupported';
    if (raw['connected'] != true || status != null) return raw['verified_cache'] == true ? 'cache' : 'unavailable';
    final caps = _map(raw['capabilities']);
    if (caps.isEmpty) return 'unavailable';
    if (recognizesGallery(caps) && _extension(caps)['list_filter'] == true && _n3(caps)) return 'server';
    return _n3(caps) ? 'scan' : 'unsupported';
  }

  void _presentation(Map<String, dynamic> raw, Map<String, dynamic> context, List<String> errors) {
    final source = raw['source'], coverage = raw['coverage'], global = raw['project_multibird_photo_count'], filtered = raw['filtered_photo_count'], observed = raw['observed_matching_photo_count'] as int;
    final complete = coverage == 'complete_project_snapshot';
    if (!complete && (global != null || filtered != null || raw['show_project_count'] == true || raw['confirmed_empty'] == true)) errors.add('presentation: partial or unavailable data cannot claim project totals/empty');
    if (source == 'cache' && coverage != 'partial_cache' ||
        source == 'scan' && !['partial_scan', 'complete_project_snapshot'].contains(coverage) ||
        ['unsupported', 'unavailable'].contains(source) && (coverage != 'none' || observed != 0) ||
        source == 'server' && !complete) {
      errors.add('presentation: source/coverage mismatch');
    }
    if (!['unsupported', 'unavailable'].contains(source) && raw['project_version'] == null) errors.add('presentation: missing versioned scope');
    if (raw['show_project_count'] == true && global == null || filtered != null && global != null && (filtered as int) > (global as int)) errors.add('presentation: unverified totals');
    if (source == 'scan' && complete && (context['scan_complete'] != true || context['snapshot_version_consistent'] != true || filtered != observed)) errors.add('presentation: complete scan needs full enumeration at one version');
    if (raw['confirmed_empty'] == true && (filtered != 0 || observed != 0 || source == 'server' && (context['page_is_initial'] != true || context['has_more'] != false || context['matched_photo_count'] != 0))) {
      errors.add('presentation: no authoritative empty-set proof');
    }
  }

  void _copy(Map<String, dynamic> raw, Map<String, dynamic> context, List<String> errors) {
    final dataset = _map(context['dataset']), filter = _map(raw['applied_filter']), photos = _maps(raw['source_photos']);
    if (filter['bird_count_min'] != 2) errors.add('copy: multibird condition was dropped');
    if (raw['selection_mode'] == 'all_filtered_photos' && raw['coverage'] != 'complete_project_snapshot') errors.add('copy: full filtered copy requires complete enumeration');
    final ids = photos.map((p) => p['file_id']).toList(), assets = photos.map((p) => p['asset_id']).toSet(), bodyAssets = _list(raw['asset_ids']).toSet();
    if (ids.toSet().length != ids.length || raw['selected_photo_count'] != ids.length || raw['expected_unique_count'] != assets.length || !_equal(assets.toList()..sort(), bodyAssets.toList()..sort())) {
      errors.add('copy: photo/unique asset counts or identities disagree');
    }
    if (dataset.isNotEmpty) {
      final invalid = validate('Dataset', dataset);
      if (invalid.isNotEmpty) {
        errors.addAll(invalid.map((e) => 'copy: $e'));
        return;
      }
      if (raw['device_id'] != dataset['device_id'] || raw['project_id'] != dataset['project_id'] || raw['project_version'] != dataset['project_version']) errors.add('copy: wrong source snapshot');
      final wanted = {for (final row in matchingRows(dataset, filter)) _map(row['photo'])['file_id']: _map(row['photo'])};
      final manifest = _map(context['manifest_assets']);
      for (final photo in photos) {
        final source = wanted[photo['file_id']];
        if (source == null || source['version'] != photo['photo_version'] || manifest[photo['file_id']] != photo['asset_id']) errors.add('copy: wrong photo membership/version/manifest asset');
      }
      if (raw['selection_mode'] == 'all_filtered_photos' && !_equal(ids.toList()..sort(), wanted.keys.toList()..sort())) errors.add('copy: visible page is not the full filtered set');
    }
  }

  void _transition(Map<String, dynamic> raw, List<String> errors) {
    final before = _map(raw['before']), after = _map(raw['after']), query = _map(raw['query']);
    for (final data in [before, after]) {
      final invalid = validate('Dataset', data);
      if (invalid.isNotEmpty) errors.addAll(invalid.map((e) => 'transition: $e'));
    }
    if (errors.isNotEmpty) return;
    if (before['device_id'] != after['device_id'] || before['project_id'] != after['project_id'] || (after['project_version'] as int) <= (before['project_version'] as int)) errors.add('transition: scope/version did not advance');
    for (final entry in [('before', before), ('after', after)]) {
      final ids = matchingRows(entry.$2, query).map((r) => _map(r['photo'])['file_id']).toList();
      if (!_equal(ids, raw['expected_${entry.$1}_ids']) || !_equal(projectCounts(entry.$2), raw['expected_${entry.$1}_counts'])) errors.add('transition: stale membership/counts');
    }
    final old = _maps(before['rows']).where((r) => _map(r['photo'])['file_id'] == raw['file_id']).firstOrNull;
    final next = _maps(after['rows']).where((r) => _map(r['photo'])['file_id'] == raw['file_id']).firstOrNull;
    if (old == null || next == null) {
      errors.add('transition: changed file not found');
      return;
    }
    final p = _map(old['photo']), n = _map(next['photo']), s = _map(old['summary']), t = _map(next['summary']);
    if ((n['version'] as int) <= (p['version'] as int)) errors.add('transition: photo version did not advance');
    if (raw['kind'] == 'reanalysis' && s['recognition_revision'] != null && t['recognition_revision'] != null && s['recognition_revision'] == t['recognition_revision']) errors.add('transition: reanalysis reused recognition revision');
    if (raw['kind'] == 'subject_decision') {
      if (s['recognition_revision'] != t['recognition_revision'] ||
          s['candidate_count'] != t['candidate_count'] ||
          s['total_detected_count'] != t['total_detected_count'] ||
          s['truncated'] != t['truncated'] ||
          s['primary_subject_id'] != t['primary_subject_id']) {
        errors.add('transition: subject edit changed detection membership/primary identity');
      }
      if (raw['target_scope'] == 'non_primary' && s['primary_display_species'] != t['primary_display_species']) errors.add('transition: non-primary edit replaced primary species');
      if ((t['snapshot_version'] as int) != (s['snapshot_version'] as int) + 1 || n['version'] != (p['version'] as int) + 1) errors.add('transition: subject transaction versions invalid');
    }
  }
}

int _codePointCompare(String a, String b) {
  final left = a.runes.iterator, right = b.runes.iterator;
  while (true) {
    final l = left.moveNext(), r = right.moveNext();
    if (!l || !r) {
      return l
          ? 1
          : r
          ? -1
          : 0;
    }
    final d = left.current.compareTo(right.current);
    if (d != 0) return d;
  }
}

Future<Map<String, dynamic>> validateMultiBirdGalleryContracts({required Directory root, bool checkRuntimeBaseline = false}) async {
  final errors = <String>[];
  Map<String, dynamic> read(String path) {
    try {
      return _map(jsonDecode(File('${root.path}/$path').readAsStringSync()));
    } catch (e) {
      errors.add('missing or invalid artifact $path: $e');
      return {};
    }
  }

  final fixture = read('$galleryFixtureDirectory/fixtures.json'),
      manifest = read('$galleryFixtureDirectory/fixture-manifest.json'),
      inventory = read('$galleryContractDirectory/artifact-manifest.json'),
      profile = read('$galleryContractDirectory/implementation-profile.json'),
      api = read('$galleryContractDirectory/multibird-gallery-v1.openapi.json');
  final validator = MultiBirdGalleryContractValidator(root);
  final cases = _maps(fixture['cases']), transitions = _maps(fixture['transitions']);
  void require(bool value, String message) {
    if (!value) errors.add(message);
  }

  require(fixture['data_origin'] == 'illustrative_contract_test_data_not_real_model_output', 'fixtures must be identified as illustrative');
  require(profile['wire_contract_version'] == galleryContractVersion && profile['classification_rule'] == galleryClassificationRule, 'profile mismatch');
  require(profile['app_runtime_changed'] == false && profile['backend_http_verified'] == false && profile['home_category_button_implemented'] == false, 'S1 scope/evidence claims are invalid');
  for (final group in [(cases, manifest['required_cases']), (transitions, manifest['required_transitions'])]) {
    final ids = group.$1.map((c) => c['id']).toList();
    require(ids.length == ids.toSet().length && _equal(ids, group.$2), 'fixture catalog mismatch');
  }
  require(_equal(manifest['error_http_status'], galleryErrorStatuses), 'error status catalog mismatch');
  for (final example in [...cases, ...transitions]) {
    final failures = validator.validate(example['schema'] as String, example['value'], context: _map(example['context']));
    if (example['valid'] == true) {
      require(failures.isEmpty, '${example['id']}: ${failures.join('; ')}');
    } else {
      require(failures.isNotEmpty && failures.any((e) => e.startsWith(example['expected_error'] as String)), '${example['id']}: expected ${example['expected_error']}, received $failures');
    }
  }
  final operations = <String>[];
  for (final entry in _map(api['paths']).entries) {
    for (final method in _map(entry.value).keys.where((m) => ['get', 'post', 'put', 'patch', 'delete'].contains(m))) {
      operations.add('${method.toUpperCase()} ${entry.key}');
    }
  }
  require(_equal(operations, ['GET /api/v1/recognition-capabilities', 'GET /api/v1/projects/{projectId}/files']), 'only R0 and opt-in existing GET list belong to this supplement');
  final listOperation = _map(_map(_map(api['paths'])['/api/v1/projects/{projectId}/files'])['get']);
  require(!listOperation.containsKey('requestBody'), 'GET must not have a JSON request body');
  final parameters = _maps(listOperation['parameters']);
  require(parameters.any((p) => p['in'] == 'header' && p['name'] == galleryContractHeader && p['required'] == true), 'explicit opt-in header missing');
  final queryKeys = parameters.where((p) => p['in'] == 'query').map((p) => p['name']).toSet();
  final schema = read('$galleryContractDirectory/multibird-gallery-v1.schema.json');
  require(_equal(queryKeys.toList()..sort(), _map(_map(_map(schema[r'$defs'])['ListQuery'])['properties']).keys.toList()..sort()), 'OpenAPI query and schema disagree');
  require(_map(_map(api['components'])['securitySchemes']).containsKey('bearerAuth') && _list(api['security']).isNotEmpty, 'existing bearer authentication must be retained');
  for (final code in galleryErrorStatuses.keys) {
    require(cases.any((c) => c['schema'] == 'Error' && c['valid'] == true && _map(c['value'])['error_code'] == code), 'missing error fixture $code');
  }
  void hashRows(Object? rows) {
    for (final item in _maps(rows)) {
      final file = File('${root.path}/${item['path']}');
      require(file.existsSync() && sha256.convert(file.readAsBytesSync()).toString() == item['sha256'], 'artifact digest mismatch: ${item['path']}');
    }
  }

  require(_maps(inventory['artifacts']).isNotEmpty, 'artifact inventory missing');
  hashRows(inventory['artifacts']);
  hashRows(inventory['immutable_dependencies']);
  bool? unchanged;
  if (checkRuntimeBaseline) {
    final baseline = read('$galleryContractDirectory/runtime-baseline.json');
    final files = _maps(baseline['files']);
    final before = errors.length;
    hashRows(files);
    final actual = Directory('${root.path}/lib/bird_companion').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).map((f) => f.path.substring(root.path.length + 1).replaceAll('\\', '/')).toList()..sort();
    require(_equal(actual, files.map((f) => f['path']).toList()..sort()), 'App source file set changed');
    unchanged = errors.length == before;
  }
  final old = await validateMultiBirdContracts(root: root);
  require(old.localValid, 'old v1 / MB0 / MB1 local integrity failed: ${old.errors.join('; ')}');
  return {
    'schema_version': 1,
    'batch': '多鸟分类补充1',
    'implementation_profile': profile['profile'],
    'local_valid': errors.isEmpty,
    'app_contract_selected': true,
    'backend_joint_approval_required_to_develop_app': false,
    'app_runtime_wired': false,
    'home_category_button_implemented': false,
    'backend_http_verified': false,
    'device_deployment_verified': false,
    'old_v1_mb0_mb1_intact': old.localValid,
    'runtime_baseline_checked': checkRuntimeBaseline,
    'runtime_unchanged': unchanged,
    'cases': cases.length,
    'positive_cases': cases.where((c) => c['valid'] == true).length,
    'negative_cases': cases.where((c) => c['valid'] == false).length,
    'transitions': transitions.length,
    'errors': errors,
    'remaining': ['补充2：首页分类、分页、缓存与复制联动', '补充3：演示/真实数据联调和验收'],
  };
}
