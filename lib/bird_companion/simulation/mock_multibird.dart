/// 仅用于演示版内置模拟盒（`embeddedDemo == true`）的多鸟识别契约端点实现（`multibird-v1`）。
///
/// 让真机演示能够完整实测：单鸟与多鸟（2 目标）在统一 V5 纯黑暗室中的
/// 选框、多鸟胶囊切换、看这只/看原图、逐鸟改种与详细指标闭环。
class MockMultiBird {
  MockMultiBird(
    this._clock, {
    required this.deviceId,
    this.projectId = 'mock-batch-current',
    this.readProjectVersion,
    this.advanceProjectVersion,
  });

  static const policyVersion = 'demo-multibird-policy-v1';
  static const contractVersion = 'multibird-v1';

  final DateTime Function() _clock;
  final String deviceId;
  final String projectId;
  final int Function(String projectId)? readProjectVersion;
  final int Function(String projectId)? advanceProjectVersion;

  final Map<String, Map<String, dynamic>> _snapshots = {};
  final Map<String, List<Map<String, dynamic>>> _historyByFile = {};
  int _fallbackProjectVersion = 0;
  int _operationSeq = 0;

  int _versionFor(String targetProjectId) => readProjectVersion?.call(targetProjectId) ?? _fallbackProjectVersion;

  int _bumpVersionFor(String targetProjectId) {
    if (advanceProjectVersion != null) return advanceProjectVersion!(targetProjectId);
    _fallbackProjectVersion += 1;
    return _fallbackProjectVersion;
  }

  Map<String, dynamic> capabilitiesData() => const {
    'multibird': {
      'contract_version': contractVersion,
      'snapshot': true,
      'subject_decision': true,
      'summaries': true,
      'history': true,
      'maximum_subjects_per_photo': 16,
      'classification_policy_version': policyVersion,
      'legacy_photo_species_mode': 'primary_projection',
    },
  };

  Map<String, dynamic> snapshotFor(Map<String, dynamic> photo, Map<String, dynamic>? decision, {String? targetProjectId}) {
    final pid = targetProjectId ?? photo['project_id']?.toString() ?? projectId;
    final fileId = photo['file_id'].toString();
    final photoVersion = (decision?['version'] as num?)?.toInt() ?? (photo['version'] as num?)?.toInt() ?? 1;
    final projectVersion = _versionFor(pid);
    final existing = _snapshots[fileId];
    if (existing != null) {
      existing['project_id'] = pid;
      existing['photo_version'] = photoVersion;
      existing['project_version'] = projectVersion;
      return existing;
    }
    final created = _buildSnapshot(photo, photoVersion, pid, projectVersion);
    _snapshots[fileId] = created;
    return created;
  }

  Map<String, dynamic> summariesFor(
    List<String> fileIds,
    Map<String, Map<String, dynamic>> photosById,
    Map<String, Map<String, dynamic>> decisionsById, {
    String? targetProjectId,
  }) {
    final pid = targetProjectId ?? projectId;
    final projectVersion = _versionFor(pid);
    final items = <Map<String, dynamic>>[];
    for (final id in fileIds) {
      final photo = photosById[id];
      if (photo == null) {
        items.add({
          'file_id': id,
          'photo_version': null,
          'recognition_revision': null,
          'snapshot_version': null,
          'availability': 'not_found',
          'candidate_count': null,
          'total_detected_count': null,
          'truncated': null,
          'primary_subject_id': null,
          'primary_display_species': null,
        });
        continue;
      }
      final snap = snapshotFor(photo, decisionsById[id], targetProjectId: pid);
      final primaryId = snap['primary_subject_id'] as String?;
      final subjects = (snap['subjects'] as List).cast<Map<String, dynamic>>();
      final primary = primaryId == null ? null : subjects.where((s) => s['subject_id'] == primaryId).firstOrNull;
      final primarySpecies = _displaySpeciesOf(primary);
      items.add({
        'file_id': id,
        'photo_version': snap['photo_version'],
        'recognition_revision': snap['recognition_revision'],
        'snapshot_version': snap['snapshot_version'],
        'availability': 'ready',
        'candidate_count': snap['candidate_count'],
        'total_detected_count': snap['total_detected_count'],
        'truncated': snap['truncated'],
        'primary_subject_id': primaryId,
        'primary_display_species': primarySpecies,
      });
    }
    return {
      'device_id': deviceId,
      'project_id': pid,
      'project_version': projectVersion,
      'items': items,
    };
  }

  Map<String, dynamic>? applyDecision({
    required Map<String, dynamic> photo,
    required Map<String, dynamic>? decision,
    required String subjectId,
    required Map<String, dynamic> body,
  }) {
    final snap = snapshotFor(photo, decision);
    final subjects = (snap['subjects'] as List).cast<Map<String, dynamic>>();
    final subject = subjects.where((s) => s['subject_id'] == subjectId).firstOrNull;
    if (subject == null) return null;

    final before = Map<String, dynamic>.from(subject['human_decision'] as Map);
    final nowIso = _clock().toUtc().toIso8601String();
    final restoreAi = body['action'] == 'restore_ai' || (body['user_species'] == null && body['user_species_id'] == null);
    final after = restoreAi
        ? <String, dynamic>{'user_species_id': null, 'user_species': null, 'updated_at': nowIso}
        : <String, dynamic>{
            'user_species_id': body['user_species_id']?.toString(),
            'user_species': body['user_species']?.toString(),
            'updated_at': nowIso,
          };

    subject['human_decision'] = after;
    subject['subject_version'] = (subject['subject_version'] as int) + 1;
    snap['snapshot_version'] = (snap['snapshot_version'] as int) + 1;
    final nextPhotoVersion = (snap['photo_version'] as int) + 1;
    snap['photo_version'] = nextPhotoVersion;
    photo['version'] = nextPhotoVersion;
    if (decision != null) {
      decision['version'] = nextPhotoVersion;
      if (snap['primary_subject_id'] == subjectId) {
        decision['user_species_id'] = after['user_species_id'];
        decision['user_species'] = after['user_species'];
        decision['species_source'] = restoreAi ? 'ai' : 'human';
      }
    }
    final pid = snap['project_id']?.toString() ?? projectId;
    final nextProjectVersion = _bumpVersionFor(pid);
    snap['project_version'] = nextProjectVersion;

    final fileId = photo['file_id'].toString();
    final list = _historyByFile.putIfAbsent(fileId, () => []);
    final opId = 'demo-mb-op-${++_operationSeq}';
    final seq = list.length + 1;
    list.add({
      'event_seq': seq,
      'event_id': 'demo-mb-evt-$fileId-$seq',
      'file_id': fileId,
      'scope': 'subject',
      'subject_id': subjectId,
      'display_ordinal_at_change': subject['display_ordinal'],
      'recognition_revision': snap['recognition_revision'],
      'subject_version': subject['subject_version'],
      'snapshot_version': snap['snapshot_version'],
      'photo_version': nextPhotoVersion,
      'project_version': nextProjectVersion,
      'operation_id': opId,
      'before': before,
      'after': after,
      'occurred_at': nowIso,
    });

    return {
      'applied': true,
      'operation_id': opId,
      'snapshot': snap,
    };
  }

  Map<String, dynamic> historyFor(String fileId, {int after = 0, int pageSize = 50}) {
    final all = _historyByFile[fileId] ?? const <Map<String, dynamic>>[];
    final filtered = all.where((e) => (e['event_seq'] as int) > after).take(pageSize).toList(growable: false);
    final lastSeq = all.isEmpty ? 0 : (all.last['event_seq'] as int);
    final nextSeq = filtered.isEmpty ? after : (filtered.last['event_seq'] as int);
    return {
      'device_id': deviceId,
      'project_id': projectId,
      'file_id': fileId,
      'through_event_seq': lastSeq,
      'items': filtered,
      'next_event_seq': nextSeq,
      'has_more': nextSeq < lastSeq,
    };
  }

  Map<String, dynamic> _buildSnapshot(Map<String, dynamic> photo, int photoVersion, String targetProjectId, int projectVersion) {
    final fileId = photo['file_id'].toString();
    final ref = photo['preview_ref']?.toString() ?? '';
    final isSandpiper = ref.contains('sandpiper.png');
    final isEgret = ref.contains('egret.png');
    final isWarbler = ref.contains('warbler.png');
    final width = isSandpiper ? 864 : 1024;
    final height = isSandpiper ? 1821 : 1536;

    final recognition = photo['recognition'] as Map<String, dynamic>?;
    final topN = (recognition?['species_topn'] as List? ?? const []).cast<Map<String, dynamic>>();
    final first = topN.isNotEmpty ? topN.first : null;
    final second = topN.length > 1 ? topN[1] : null;
    final totalScore = ((photo['rating'] as Map<String, dynamic>?)?['total_score'] as num?)?.toDouble() ?? 4.3;

    final primaryId = 'subj-$fileId-1';
    final primaryBbox = isSandpiper
        ? const {'x': 0.16, 'y': 0.24, 'width': 0.68, 'height': 0.44}
        : isEgret
        ? const {'x': 0.22, 'y': 0.17, 'width': 0.46, 'height': 0.56}
        : isWarbler
        ? const {'x': 0.28, 'y': 0.18, 'width': 0.44, 'height': 0.52}
        : const {'x': 0.24, 'y': 0.22, 'width': 0.48, 'height': 0.48};

    final primaryCandidates = <Map<String, dynamic>>[
      if (first != null)
        {
          'species_id': first['species_id']?.toString(),
          'name': first['name']?.toString() ?? '未知鸟种',
          'latin_name': first['english_name']?.toString(),
          'confidence': ((first['confidence'] as num?)?.toDouble() ?? 0.91),
        },
      if (second != null)
        {
          'species_id': second['species_id']?.toString(),
          'name': second['name']?.toString() ?? '中白鹭',
          'latin_name': second['english_name']?.toString(),
          'confidence': ((second['confidence'] as num?)?.toDouble() ?? 0.12),
        },
    ];
    final topConf = primaryCandidates.isEmpty ? 0.0 : (primaryCandidates.first['confidence'] as double);
    final verdict = primaryCandidates.isEmpty
        ? 'unknown'
        : topConf >= 0.8
        ? 'high'
        : topConf >= 0.6
        ? 'medium'
        : 'unknown';

    final subjects = <Map<String, dynamic>>[
      {
        'subject_id': primaryId,
        'display_ordinal': 1,
        'subject_version': 0,
        'bbox': primaryBbox,
        'detection_confidence': 0.95,
        'classification': {
          'status': 'classified',
          'skip_reason': null,
          'verdict': verdict,
          'species_topn': primaryCandidates,
          'model_version': 'bird-demo-mb-1.0',
        },
        'human_decision': {
          'user_species_id': null,
          'user_species': null,
          'updated_at': null,
        },
      },
      // 让演示版白鹭照片带有第 2 个目标，方便真机直接演示暗室多鸟切换与「看这只/看原图」。
      if (isEgret)
        {
          'subject_id': 'subj-$fileId-2',
          'display_ordinal': 2,
          'subject_version': 0,
          'bbox': const {'x': 0.72, 'y': 0.56, 'width': 0.20, 'height': 0.22},
          'detection_confidence': 0.84,
          'classification': const {
            'status': 'classified',
            'skip_reason': null,
            'verdict': 'medium',
            'species_topn': [
              {'species_id': 'pond-heron', 'name': '池鹭', 'latin_name': 'Ardeola bacchus', 'confidence': 0.68},
              {'species_id': 'night-heron', 'name': '夜鹭', 'latin_name': 'Nycticorax nycticorax', 'confidence': 0.19},
            ],
            'model_version': 'bird-demo-mb-1.0',
          },
          'human_decision': const {
            'user_species_id': null,
            'user_species': null,
            'updated_at': null,
          },
        },
    ];

    return {
      'contract_version': contractVersion,
      'device_id': deviceId,
      'project_id': targetProjectId,
      'file_id': fileId,
      'recognition_revision': 'demo-rev-$fileId',
      'snapshot_version': 1,
      'photo_version': photoVersion,
      'project_version': projectVersion,
      'classification_policy_version': policyVersion,
      'detection_status': 'completed',
      'source_image': {
        'width': width,
        'height': height,
        'orientation_applied': true,
        'coordinate_space': 'upright_original_normalized',
      },
      'primary_subject_id': primaryId,
      'candidate_count': subjects.length,
      'total_detected_count': subjects.length,
      'truncated': false,
      'subjects': subjects,
      'photo_score': {
        'value': totalScore.clamp(1.0, 5.0),
        'scale_max': 5.0,
        'source': 'demo_rating',
        'policy_version': policyVersion,
        'derived_from_subject_id': primaryId,
      },
    };
  }

  static String? _displaySpeciesOf(Map<String, dynamic>? subject) {
    if (subject == null) return null;
    final human = (subject['human_decision'] as Map<String, dynamic>?)?['user_species']?.toString();
    if (human != null && human.trim().isNotEmpty) return human.trim();
    final candidates = ((subject['classification'] as Map<String, dynamic>?)?['species_topn'] as List?) ?? const [];
    if (candidates.isEmpty) return null;
    return (candidates.first as Map<String, dynamic>)['name']?.toString();
  }
}
