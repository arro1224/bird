part of 'mock_box_server.dart';

final _multiBirdSummaryRoute = RegExp(r'^/api/v1/projects/([^/]+)/bird-recognition-summaries/query$');
final _multiBirdFileRoute = RegExp(r'^/api/v1/files/([^/]+)/bird-recognition(?:/subjects/([^/]+)/decision|(/history))?$');
const _mockBirdPolicy = 'synthetic-demo-v1';
const _mockMultiBirdAsset = 'multibird-scene.png';
const _mockMultiBirdWidth = 1536;
const _mockMultiBirdHeight = 1024;
const _mockPondHeron = {'species_id': 'chinese-pond-heron', 'name': '池鹭', 'latin_name': 'Ardeola bacchus', 'confidence': .78};

bool _isMockMultiBirdPhoto(int number) => number % 8 == 2;

const _mockBirdCapabilities = {
  'contract_version': 'multibird-v1',
  'snapshot': true,
  'subject_decision': true,
  'summaries': true,
  'history': true,
  'maximum_subjects_per_photo': 2,
  'classification_policy_version': _mockBirdPolicy,
  'legacy_photo_species_mode': 'read_only',
};

extension _MockBoxMultiBird on MockBoxServer {
  String get _multiBirdProjectId => _currentCreatedProjectId ?? 'mock-batch-current';

  Future<bool> _handleMultiBirdFile(HttpRequest request, String method, String path) async {
    final route = _multiBirdFileRoute.firstMatch(path);
    if (route == null || method != (route.group(2) == null ? 'GET' : 'POST')) return false;
    final fileId = route.group(1)!;
    final photo = _photosById[fileId];
    if (photo == null) {
      await _mockBirdError(request, 404, 'FILE_NOT_FOUND', '找不到示例照片。');
    } else if (route.group(2) case final String subjectId) {
      await _saveMockBirdDecision(request, photo, subjectId);
    } else if (route.group(3) != null) {
      await _serveMockBirdHistory(request, fileId);
    } else {
      await _json(request, 200, _mockBirdSnapshot(photo));
    }
    return true;
  }

  Future<void> _serveMultiBirdSummaries(HttpRequest request, String projectId) async {
    if (!_isKnownBatch(projectId)) return _notFound(request, 'Unknown project: $projectId');
    final body = await _requestJson(request);
    final ids = body['file_ids'];
    final expected = body['expected_project_version'];
    if (body.length != 2 || expected is! int || expected < 0 || ids is! List || ids.isEmpty || ids.length > 60 || ids.any((id) => id is! String || id.trim().isEmpty) || ids.toSet().length != ids.length) {
      return _mockBirdError(request, 400, 'INVALID_REQUEST', '请提供项目版本及 1 至 60 个不同的照片 ID。');
    }
    final version = _projectVersions[projectId] ?? 0;
    if (expected != version) {
      return _mockBirdError(request, 409, 'PROJECT_SNAPSHOT_CHANGED', '项目已更新，请刷新。', details: {'current_project_version': version});
    }
    await _json(request, 200, {
      'device_id': deviceId,
      'project_id': projectId,
      'project_version': version,
      'items': [for (final id in ids.cast<String>()) _mockBirdSummary(id, projectId)],
    });
  }

  Map<String, dynamic> _mockBirdSummary(String fileId, String projectId) {
    final photo = _photosById[fileId];
    final active = projectId == _multiBirdProjectId;
    final status = photo == null
        ? 'not_found'
        : active
        ? _mockBirdDetectionStatus(photo)
        : 'legacy';
    final ready = status == 'completed';
    final subjects = ready ? _mockBirdSubjects(photo!) : const <Map<String, dynamic>>[];
    final primary = subjects.firstOrNull;
    final candidates = primary?['classification']['species_topn'] as List?;
    final primaryName = primary?['human_decision']['user_species'] ?? (candidates?.firstOrNull as Map?)?['name'];
    return {
      'file_id': fileId,
      'photo_version': photo?['version'],
      'recognition_revision': ready ? _mockBirdRevision(fileId) : null,
      'snapshot_version': ready ? photo!['version'] : null,
      'availability': ready ? 'ready' : status,
      'candidate_count': ready ? subjects.length : null,
      'total_detected_count': ready ? subjects.length : null,
      'truncated': ready ? false : null,
      'primary_subject_id': primary?['subject_id'],
      'primary_display_species': primaryName,
    };
  }

  Map<String, dynamic> _mockBirdSnapshot(Map<String, dynamic> photo) {
    final fileId = photo['file_id'] as String;
    final projectId = _multiBirdProjectId;
    final subjects = _mockBirdSubjects(photo);
    final status = _mockBirdDetectionStatus(photo);
    final (width, height) = switch (_photoAssetNames[fileId]) {
      _mockMultiBirdAsset => (_mockMultiBirdWidth, _mockMultiBirdHeight),
      'sandpiper.png' => (864, 1821),
      _ => (1024, 1536),
    };
    return {
      'contract_version': 'multibird-v1',
      'device_id': deviceId,
      'project_id': projectId,
      'file_id': fileId,
      'recognition_revision': _mockBirdRevision(fileId),
      'snapshot_version': photo['version'],
      'photo_version': photo['version'],
      'project_version': _projectVersions[projectId] ?? 0,
      'classification_policy_version': _mockBirdPolicy,
      'detection_status': status,
      'source_image': {
        'width': width,
        'height': height,
        'orientation_applied': true,
        'coordinate_space': 'upright_original_normalized',
      },
      'primary_subject_id': subjects.firstOrNull?['subject_id'],
      'candidate_count': subjects.length,
      'total_detected_count': subjects.length,
      'truncated': false,
      'subjects': subjects,
      'photo_score': status != 'completed'
          ? null
          : {
              'value': (photo['rating'] as Map)['total_score'],
              'scale_max': 5,
              'source': 'synthetic_demo',
              'policy_version': _mockBirdPolicy,
              'derived_from_subject_id': null,
            },
    };
  }

  String _mockBirdRevision(String fileId) => 'demo-${_multiBirdRevisions[fileId] ?? 1}';

  String _mockBirdDetectionStatus(Map<String, dynamic> photo) => switch (photo['analysis_state']) {
    'pending' => 'pending',
    'processing' => 'processing',
    'failed' => 'failed',
    _ => 'completed',
  };

  List<Map<String, dynamic>> _mockBirdSubjects(Map<String, dynamic> photo) {
    final recognition = photo['recognition'] as Map;
    final candidates = recognition['species_topn'] as List;
    if (_mockBirdDetectionStatus(photo) != 'completed' || candidates.isEmpty) return const [];
    final fileId = photo['file_id'] as String;
    final number = int.parse(fileId.substring('photo-'.length));
    final revision = _mockBirdRevision(fileId);
    final multi = _isMockMultiBirdPhoto(number);
    return [
      for (var ordinal = 1; ordinal <= (multi ? 2 : 1); ordinal++)
        _mockBirdSubject(fileId, revision, ordinal, candidates, recognition['low_confidence'] == true, multi: multi, skipped: ordinal == 2 && number % 16 == 10),
    ];
  }

  Map<String, dynamic> _mockBirdSubject(String fileId, String revision, int ordinal, List candidates, bool lowConfidence, {required bool multi, required bool skipped}) {
    final id = '$revision-bird-$ordinal';
    final lastEdit = _multiBirdHistory[fileId]?.reversed.where((event) => event['subject_id'] == id).firstOrNull;
    final (x, y, width, height) = switch ((multi, ordinal, skipped)) {
      (false, _, _) => (.17, .22, .49, .50),
      (true, 1, _) => (.11, .15, .30, .56),
      (true, _, true) => (.85, .25, .06, .07),
      _ => (.55, .33, .24, .37),
    };
    return {
      'subject_id': id,
      'display_ordinal': ordinal,
      'subject_version': lastEdit?['subject_version'] ?? 1,
      'bbox': {'x': x, 'y': y, 'width': width, 'height': height},
      'detection_confidence': ordinal == 1 ? .95 : .84,
      'classification': {
        'status': skipped ? 'skipped' : 'classified',
        'skip_reason': skipped ? 'too_small' : null,
        'verdict': skipped
            ? null
            : ordinal == 2
            ? 'medium'
            : lowConfidence
            ? 'unknown'
            : 'high',
        'model_version': skipped ? null : _mockBirdPolicy,
        'species_topn': [
          if (!skipped && ordinal == 2) _mockPondHeron,
          if (!skipped && ordinal == 1)
            for (final candidate in candidates.cast<Map>()) {'species_id': candidate['species_id'], 'name': candidate['name'], 'latin_name': null, 'confidence': candidate['confidence']},
        ],
      },
      'human_decision': lastEdit?['after'] ?? {'user_species_id': null, 'user_species': null, 'updated_at': null},
    };
  }

  Future<void> _saveMockBirdDecision(HttpRequest request, Map<String, dynamic> photo, String subjectId) async {
    final body = await _requestJson(request);
    final fileId = photo['file_id'] as String;
    final revision = _mockBirdRevision(fileId);
    final species = body['user_species'];
    final speciesId = body['user_species_id'];
    const fields = {'expected_recognition_revision', 'expected_subject_version', 'expected_photo_version', 'user_species', 'user_species_id'};
    if (body.length != fields.length ||
        !fields.every(body.containsKey) ||
        body['expected_recognition_revision'] is! String ||
        body['expected_subject_version'] is! int ||
        body['expected_photo_version'] is! int ||
        species != null && (species is! String || species.isEmpty || species.trim() != species || species.runes.length > 256) ||
        speciesId != null && (species == null || !_speciesSearch(null).any((item) => item['species_id'] == speciesId && item['name'] == species))) {
      return _mockBirdError(request, 422, 'INVALID_SUBJECT_DECISION', '请输入有效鸟种，或选择恢复 AI 结果。');
    }
    if (body['expected_recognition_revision'] != revision) {
      return _mockBirdError(request, 409, 'REVISION_CHANGED', '照片已重新识别，请重新选择目标。');
    }
    final subject = _mockBirdSubjects(photo).where((row) => row['subject_id'] == subjectId).firstOrNull;
    if (subject == null) return _mockBirdError(request, 404, 'SUBJECT_NOT_FOUND', '找不到当前目标。');
    if (body['expected_subject_version'] != subject['subject_version'] || body['expected_photo_version'] != photo['version']) {
      return _mockBirdError(request, 409, 'VERSION_CONFLICT', '照片或目标已更新，请刷新。');
    }
    if (subject['classification']['status'] != 'classified') {
      return _mockBirdError(request, 422, 'SUBJECT_READ_ONLY', '当前目标不可编辑。');
    }
    final projectId = _multiBirdProjectId;
    final history = _multiBirdHistory.putIfAbsent(fileId, () => []);
    final next = history.length + 1;
    final operation = 'demo-$fileId-$next';
    final now = _clock().toUtc().toIso8601String();
    final version = (photo['version'] as int) + 1;
    photo['version'] = version;
    _advanceProjectVersion(projectId);
    final projectVersion = _projectVersions[projectId]!;
    history.add({
      'event_seq': next,
      'event_id': operation,
      'file_id': fileId,
      'scope': 'subject',
      'subject_id': subjectId,
      'display_ordinal_at_change': subject['display_ordinal'],
      'recognition_revision': revision,
      'subject_version': (subject['subject_version'] as int) + 1,
      'snapshot_version': version,
      'photo_version': version,
      'project_version': projectVersion,
      'operation_id': operation,
      'before': subject['human_decision'],
      'after': {'user_species_id': speciesId, 'user_species': species, 'updated_at': species == null ? null : now},
      'occurred_at': now,
    });
    await _json(request, 200, {'applied': true, 'operation_id': operation, 'snapshot': _mockBirdSnapshot(photo)});
    _emitMockBirdProjectVersion(projectId, projectVersion);
  }

  Future<void> _serveMockBirdHistory(HttpRequest request, String fileId) async {
    final query = request.uri.queryParameters;
    final history = _multiBirdHistory[fileId] ?? const <Map<String, dynamic>>[];
    final after = int.tryParse(query['after_event_seq'] ?? '0');
    final through = int.tryParse(query['through_event_seq'] ?? '${history.length}');
    final size = int.tryParse(query['page_size'] ?? '50');
    if (after == null || through == null || size == null || after < 0 || through < after || size < 1 || size > 100) {
      return _mockBirdError(request, 400, 'INVALID_CURSOR', '逐鸟历史的分页参数无效。');
    }
    if (through > history.length) return _mockBirdError(request, 410, 'HISTORY_CURSOR_EXPIRED', '逐鸟历史已变化，请重新打开。');
    final end = min(after + size, through);
    await _json(request, 200, {
      'device_id': deviceId,
      'project_id': _multiBirdProjectId,
      'file_id': fileId,
      'through_event_seq': through,
      'items': history.sublist(after, end),
      'next_event_seq': end,
      'has_more': end < through,
    });
  }

  void _completeMultiBirdAnalysis(String? mode) {
    final photos = _photos
        .where(
          (photo) => switch (mode) {
            'unrecognized' || 'new_only' => photo['analysis_state'] != 'completed',
            'filtered' => photo['analysis_state'] == 'skipped' || photo['clarity_state'] == 'blurred',
            _ => true,
          },
        )
        .toList();
    if (photos.isEmpty) return;
    for (final photo in photos) {
      final id = photo['file_id'] as String;
      _multiBirdRevisions.update(id, (revision) => revision + 1, ifAbsent: () => 2);
      photo['version'] = (photo['version'] as int) + 1;
      photo['analysis_state'] = 'completed';
    }
    final projectId = _multiBirdProjectId;
    _advanceProjectVersion(projectId);
    _emitMockBirdProjectVersion(projectId, _projectVersions[projectId]!);
  }

  void _emitMockBirdProjectVersion(String projectId, int version) => _emitEvent('project_updated', {'project_id': projectId, 'resource': 'files', 'version': version});

  void _restoreMultiBird(Map state) {
    if (state['multibird_revisions'] case final Map revisions) {
      for (final entry in revisions.entries) {
        if (_photosById.containsKey(entry.key) && entry.value is int) _multiBirdRevisions[entry.key as String] = entry.value as int;
      }
    }
    if (state['multibird_history'] case final Map histories) {
      for (final entry in histories.entries) {
        if (_photosById.containsKey(entry.key) && entry.value is List) {
          _multiBirdHistory[entry.key as String] = (entry.value as List).whereType<Map>().map(Map<String, dynamic>.from).toList();
        }
      }
    }
  }

  Future<void> _mockBirdError(HttpRequest request, int status, String code, String message, {Map<String, dynamic>? details}) => _json(request, status, {'error_code': code, 'error_message': message, 'details': ?details}, envelope: false);
}
