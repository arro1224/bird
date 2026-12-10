import 'package:aves/bird_companion/core/models/protocol_validation.dart';

enum MultiBirdDetectionStatus { pending, processing, completed, failed }

enum MultiBirdClassificationStatus { pending, processing, classified, skipped, failed }

enum MultiBirdVerdict { high, medium, unknown }

enum MultiBirdSkipReason { tooSmall, blurred }

enum MultiBirdUnsupportedReason { absent, futureVersion, endpointMissing }

enum MultiBirdLegacySpeciesMode { primaryProjection, readOnly }

/// New multibird-v1 data only. Legacy Top-K and num_birds cannot create subjects.
class MultiBirdCapabilities {
  const MultiBirdCapabilities.unsupported(this.unsupportedReason)
    : recognizesProtocol = false,
      snapshot = false,
      subjectDecision = false,
      summaries = false,
      history = false,
      maximumSubjects = null,
      classificationPolicyVersion = null,
      legacySpeciesMode = null;

  MultiBirdCapabilities._(_Wire r)
    : recognizesProtocol = true,
      unsupportedReason = null,
      snapshot = r.boolean('snapshot'),
      subjectDecision = r.boolean('subject_decision'),
      summaries = r.boolean('summaries'),
      history = r.boolean('history'),
      maximumSubjects = r.integer('maximum_subjects_per_photo', minimum: 1),
      classificationPolicyVersion = r.text('classification_policy_version')!,
      legacySpeciesMode = switch (r.text('legacy_photo_species_mode')) {
        'primary_projection' => MultiBirdLegacySpeciesMode.primaryProjection,
        'read_only' => MultiBirdLegacySpeciesMode.readOnly,
        _ => r.fail('legacy_photo_species_mode', '未知的兼容模式'),
      } {
    if (subjectDecision && !snapshot) r.fail('subject_decision', '逐鸟修改依赖快照能力');
  }

  /// ApiClient has already unwrapped the existing R0 data envelope.
  factory MultiBirdCapabilities.fromApiData(Map<String, dynamic> data) {
    final raw = data['multibird'];
    if (raw == null) return const MultiBirdCapabilities.unsupported(MultiBirdUnsupportedReason.absent);
    final value = _Wire.object(raw, 'multibird');
    if (value['contract_version'] != 'multibird-v1') return const MultiBirdCapabilities.unsupported(MultiBirdUnsupportedReason.futureVersion);
    return MultiBirdCapabilities._(
      _Wire(value, 'multibird', const {
        'contract_version',
        'snapshot',
        'subject_decision',
        'summaries',
        'history',
        'maximum_subjects_per_photo',
        'classification_policy_version',
        'legacy_photo_species_mode',
      }),
    );
  }

  final bool recognizesProtocol, snapshot, subjectDecision, summaries, history;
  final MultiBirdUnsupportedReason? unsupportedReason;
  final int? maximumSubjects;
  final String? classificationPolicyVersion;
  final MultiBirdLegacySpeciesMode? legacySpeciesMode;
  Map<String, dynamic> toApiData() => {
    'multibird': !recognizesProtocol
        ? null
        : {
            'contract_version': 'multibird-v1',
            'snapshot': snapshot,
            'subject_decision': subjectDecision,
            'summaries': summaries,
            'history': history,
            'maximum_subjects_per_photo': maximumSubjects,
            'classification_policy_version': classificationPolicyVersion,
            'legacy_photo_species_mode': legacySpeciesMode == MultiBirdLegacySpeciesMode.primaryProjection ? 'primary_projection' : 'read_only',
          },
  };
}

class MultiBirdBox {
  MultiBirdBox._(_Wire r) : x = r.number('x', maximum: 1), y = r.number('y', maximum: 1), width = r.number('width', maximum: 1, positive: true), height = r.number('height', maximum: 1, positive: true) {
    if (x + width > 1 + 1e-9 || y + height > 1 + 1e-9) r.fail('bbox', '框超出转正原图');
  }
  final double x, y, width, height;
  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'width': width, 'height': height};
}

class MultiBirdSourceImage {
  MultiBirdSourceImage._(_Wire r) : width = r.integer('width', minimum: 1), height = r.integer('height', minimum: 1) {
    if (r.value['orientation_applied'] != true || r.value['coordinate_space'] != 'upright_original_normalized') r.fail('coordinate_space', '必须使用 EXIF 转正原图归一化坐标');
  }
  final int width, height;
  Map<String, dynamic> toJson() => {'width': width, 'height': height, 'orientation_applied': true, 'coordinate_space': 'upright_original_normalized'};
}

class MultiBirdSpeciesCandidate {
  MultiBirdSpeciesCandidate._(_Wire r)
    : speciesId = r.text('species_id', nullable: true),
      name = r.text('name', maxLength: 256)!,
      latinName = r.text('latin_name', nullable: true, maxLength: 256),
      confidence = r.number('confidence', maximum: 1);
  final String? speciesId, latinName;
  final String name;
  final double confidence;
  Map<String, dynamic> toJson() => {'species_id': speciesId, 'name': name, 'latin_name': latinName, 'confidence': confidence};
}

class MultiBirdClassification {
  MultiBirdClassification._(_Wire r)
    : status = r.enumeration('status', MultiBirdClassificationStatus.values),
      skipReason = switch (r.value['skip_reason']) {
        null => null,
        'too_small' => MultiBirdSkipReason.tooSmall,
        'blurred' => MultiBirdSkipReason.blurred,
        _ => r.fail('skip_reason', '未知的逐目标过滤原因'),
      },
      verdict = r.value['verdict'] == null ? null : r.enumeration('verdict', MultiBirdVerdict.values),
      modelVersion = r.text('model_version', nullable: true),
      candidates = List.unmodifiable(r.objects('species_topn').map((w) => MultiBirdSpeciesCandidate._(w.expect(const {'species_id', 'name', 'latin_name', 'confidence'})))) {
    switch (status) {
      case MultiBirdClassificationStatus.classified:
        if (candidates.isEmpty || verdict == null || skipReason != null || modelVersion == null) r.fail('classification', '已分类目标必须有候选、判定和模型版本');
      case MultiBirdClassificationStatus.skipped:
        if (candidates.isNotEmpty || verdict != null || skipReason == null) r.fail('classification', '过滤目标不得伪造候选或概率');
      case MultiBirdClassificationStatus.pending || MultiBirdClassificationStatus.processing || MultiBirdClassificationStatus.failed:
        if (candidates.isNotEmpty || verdict != null || skipReason != null) r.fail('classification', '分类未完成时不得提供当前候选');
    }
    final ids = <String>{};
    double previous = double.infinity;
    for (final c in candidates) {
      if (!ids.add(c.speciesId == null ? 'name:${c.name}' : 'id:${c.speciesId}')) r.fail('species_topn', '候选重复');
      if (c.confidence > previous) r.fail('species_topn', '候选必须按概率降序');
      previous = c.confidence;
    }
  }
  final MultiBirdClassificationStatus status;
  final MultiBirdSkipReason? skipReason;
  final MultiBirdVerdict? verdict;
  final String? modelVersion;
  final List<MultiBirdSpeciesCandidate> candidates;
  bool get canEditSpecies => status == MultiBirdClassificationStatus.classified;
  Map<String, dynamic> toJson() => {
    'status': status.name,
    'skip_reason': skipReason == MultiBirdSkipReason.tooSmall ? 'too_small' : skipReason?.name,
    'verdict': verdict?.name,
    'species_topn': candidates.map((c) => c.toJson()).toList(),
    'model_version': modelVersion,
  };
}

class MultiBirdHumanDecision {
  MultiBirdHumanDecision._(_Wire r) : speciesId = r.text('user_species_id', nullable: true), species = r.text('user_species', nullable: true, maxLength: 256), _updatedAtWire = r.text('updated_at', nullable: true) {
    if (speciesId != null && species == null) r.fail('user_species', '鸟种 ID 必须配合名称');
    if (species != null && _updatedAtWire == null) r.fail('updated_at', '人工结果必须有修改时间');
    if (_updatedAtWire != null) _Wire.timestamp(_updatedAtWire, '${r.path}.updated_at');
  }
  final String? speciesId, species, _updatedAtWire;
  DateTime? get updatedAt => _updatedAtWire == null ? null : DateTime.parse(_updatedAtWire);
  bool get hasOverride => species != null;
  Map<String, dynamic> toJson() => {'user_species_id': speciesId, 'user_species': species, 'updated_at': _updatedAtWire};
}

class MultiBirdSubject {
  MultiBirdSubject._(_Wire r)
    : id = r.text('subject_id')!,
      ordinal = r.integer('display_ordinal', minimum: 1),
      version = r.integer('subject_version'),
      box = MultiBirdBox._(r.child('bbox', const {'x', 'y', 'width', 'height'})),
      detectionConfidence = r.value['detection_confidence'] == null ? null : r.number('detection_confidence', maximum: 1),
      classification = MultiBirdClassification._(r.child('classification', const {'status', 'skip_reason', 'verdict', 'species_topn', 'model_version'})),
      humanDecision = MultiBirdHumanDecision._(r.child('human_decision', const {'user_species_id', 'user_species', 'updated_at'}));
  final String id;
  final int ordinal, version;
  final MultiBirdBox box;
  final double? detectionConfidence;
  final MultiBirdClassification classification;
  final MultiBirdHumanDecision humanDecision;
  String? get displaySpecies => humanDecision.species ?? (classification.candidates.isEmpty ? null : classification.candidates.first.name);
  double? get displayModelConfidence => humanDecision.hasOverride || classification.candidates.isEmpty ? null : classification.candidates.first.confidence;
  Map<String, dynamic> toJson() => {
    'subject_id': id,
    'display_ordinal': ordinal,
    'subject_version': version,
    'bbox': box.toJson(),
    'detection_confidence': detectionConfidence,
    'classification': classification.toJson(),
    'human_decision': humanDecision.toJson(),
  };
}

class MultiBirdPhotoScore {
  MultiBirdPhotoScore._(_Wire r)
    : value = r.number('value'),
      scaleMax = r.number('scale_max', positive: true),
      source = r.text('source')!,
      policyVersion = r.text('policy_version')!,
      derivedFromSubjectId = r.text('derived_from_subject_id', nullable: true) {
    if (value > scaleMax) r.fail('value', '照片分不能超过已声明满分');
  }
  final double value, scaleMax;
  final String source, policyVersion;
  final String? derivedFromSubjectId;
  Map<String, dynamic> toJson() => {'value': value, 'scale_max': scaleMax, 'source': source, 'policy_version': policyVersion, 'derived_from_subject_id': derivedFromSubjectId};
}

class MultiBirdSnapshot {
  factory MultiBirdSnapshot.fromJson(Map<String, dynamic> json) => MultiBirdSnapshot._(
    _Wire(json, 'snapshot', const {
      'contract_version',
      'device_id',
      'project_id',
      'file_id',
      'recognition_revision',
      'snapshot_version',
      'photo_version',
      'project_version',
      'classification_policy_version',
      'detection_status',
      'source_image',
      'primary_subject_id',
      'candidate_count',
      'total_detected_count',
      'truncated',
      'subjects',
      'photo_score',
    }),
  );
  MultiBirdSnapshot._(_Wire r)
    : deviceId = r.text('device_id')!,
      projectId = r.text('project_id')!,
      fileId = r.text('file_id')!,
      revision = r.text('recognition_revision')!,
      snapshotVersion = r.integer('snapshot_version'),
      photoVersion = r.integer('photo_version'),
      projectVersion = r.integer('project_version'),
      classificationPolicyVersion = r.text('classification_policy_version')!,
      detectionStatus = r.enumeration('detection_status', MultiBirdDetectionStatus.values),
      sourceImage = MultiBirdSourceImage._(r.child('source_image', const {'width', 'height', 'orientation_applied', 'coordinate_space'})),
      primarySubjectId = r.text('primary_subject_id', nullable: true),
      candidateCount = r.integer('candidate_count'),
      totalDetectedCount = r.value['total_detected_count'] == null ? null : r.integer('total_detected_count'),
      truncated = r.boolean('truncated'),
      subjects = List.unmodifiable(
        r
            .objects('subjects')
            .map(
              (w) => MultiBirdSubject._(
                w.expect(const {
                  'subject_id',
                  'display_ordinal',
                  'subject_version',
                  'bbox',
                  'detection_confidence',
                  'classification',
                  'human_decision',
                }),
              ),
            ),
      ),
      photoScore = r.value['photo_score'] == null ? null : MultiBirdPhotoScore._(r.child('photo_score', const {'value', 'scale_max', 'source', 'policy_version', 'derived_from_subject_id'})) {
    if (r.value['contract_version'] != 'multibird-v1') r.fail('contract_version', '不支持的多鸟快照版本');
    if (subjects.map((s) => s.id).toSet().length != subjects.length) r.fail('subjects', '目标 ID 重复');
    if (subjects.map((s) => s.ordinal).toSet().length != subjects.length) r.fail('subjects', '展示编号重复');
    if (candidateCount != subjects.length) r.fail('candidate_count', '目标数与快照不一致');
    if (primarySubjectId != null && subject(primarySubjectId!) == null) r.fail('primary_subject_id', '主鸟不属于当前快照');
    if (!truncated && totalDetectedCount != candidateCount || truncated && (candidateCount == 0 || totalDetectedCount != null && totalDetectedCount! <= candidateCount)) r.fail('truncated', '目标总数和截断状态不一致');
    if (detectionStatus != MultiBirdDetectionStatus.completed && (subjects.isNotEmpty || candidateCount != 0 || photoScore != null)) r.fail('detection_status', '检测未完成时不能伪造当前目标结果');
    if (photoScore?.derivedFromSubjectId != null && photoScore!.derivedFromSubjectId != primarySubjectId) r.fail('photo_score', '依赖目标的照片分必须明确属于当前主鸟');
  }
  final String deviceId, projectId, fileId, revision, classificationPolicyVersion;
  final int snapshotVersion, photoVersion, projectVersion, candidateCount;
  final int? totalDetectedCount;
  final bool truncated;
  final MultiBirdDetectionStatus detectionStatus;
  final MultiBirdSourceImage sourceImage;
  final String? primarySubjectId;
  final List<MultiBirdSubject> subjects;
  final MultiBirdPhotoScore? photoScore;
  MultiBirdSubject? subject(String id) {
    for (final s in subjects) {
      if (s.id == id) return s;
    }
    return null;
  }

  MultiBirdSubject? get primarySubject => primarySubjectId == null ? null : subject(primarySubjectId!);
  bool get isNoBird => detectionStatus == MultiBirdDetectionStatus.completed && candidateCount == 0 && !truncated;
  Map<String, dynamic> toJson() => {
    'contract_version': 'multibird-v1',
    'device_id': deviceId,
    'project_id': projectId,
    'file_id': fileId,
    'recognition_revision': revision,
    'snapshot_version': snapshotVersion,
    'photo_version': photoVersion,
    'project_version': projectVersion,
    'classification_policy_version': classificationPolicyVersion,
    'detection_status': detectionStatus.name,
    'source_image': sourceImage.toJson(),
    'primary_subject_id': primarySubjectId,
    'candidate_count': candidateCount,
    'total_detected_count': totalDetectedCount,
    'truncated': truncated,
    'subjects': subjects.map((s) => s.toJson()).toList(),
    'photo_score': photoScore?.toJson(),
  };
}

class MultiBirdDecisionReceipt {
  MultiBirdDecisionReceipt.fromJson(Map<String, dynamic> json)
    : operationId = _Wire(json, 'receipt', const {'applied', 'operation_id', 'snapshot'}).text('operation_id')!,
      snapshot = MultiBirdSnapshot.fromJson(_Wire.object(json['snapshot'], 'receipt.snapshot')) {
    if (json['applied'] != true) throw const ProtocolCompatibilityException('receipt.applied', '必须有已提交回执');
  }
  final String operationId;
  final MultiBirdSnapshot snapshot;
  Map<String, dynamic> toJson() => {'applied': true, 'operation_id': operationId, 'snapshot': snapshot.toJson()};
}

class MultiBirdHistoryEvent {
  MultiBirdHistoryEvent._(_Wire r)
    : sequence = r.integer('event_seq', minimum: 1),
      eventId = r.text('event_id')!,
      fileId = r.text('file_id')!,
      subjectId = r.text('subject_id')!,
      ordinal = r.integer('display_ordinal_at_change', minimum: 1),
      revision = r.text('recognition_revision')!,
      subjectVersion = r.integer('subject_version', minimum: 1),
      snapshotVersion = r.integer('snapshot_version'),
      photoVersion = r.integer('photo_version'),
      projectVersion = r.integer('project_version'),
      operationId = r.text('operation_id')!,
      before = MultiBirdHumanDecision._(r.child('before', const {'user_species_id', 'user_species', 'updated_at'})),
      after = MultiBirdHumanDecision._(r.child('after', const {'user_species_id', 'user_species', 'updated_at'})),
      occurredAt = r.text('occurred_at')! {
    if (r.value['scope'] != 'subject') r.fail('scope', '必须为逐鸟历史');
    _Wire.timestamp(occurredAt, '${r.path}.occurred_at');
  }
  final int sequence, ordinal, subjectVersion, snapshotVersion, photoVersion, projectVersion;
  final String eventId, fileId, subjectId, revision, operationId, occurredAt;
  final MultiBirdHumanDecision before, after;
}

class MultiBirdHistoryPage {
  factory MultiBirdHistoryPage.fromJson(Map<String, dynamic> json) => MultiBirdHistoryPage._(
    _Wire(json, 'history', const {'device_id', 'project_id', 'file_id', 'through_event_seq', 'items', 'next_event_seq', 'has_more'}),
  );
  MultiBirdHistoryPage._(_Wire r)
    : deviceId = r.text('device_id')!,
      projectId = r.text('project_id')!,
      fileId = r.text('file_id')!,
      through = r.integer('through_event_seq'),
      next = r.integer('next_event_seq'),
      hasMore = r.boolean('has_more'),
      items = List.unmodifiable(
        r
            .objects('items')
            .map(
              (v) => MultiBirdHistoryEvent._(
                v.expect(const {
                  'event_seq',
                  'event_id',
                  'file_id',
                  'scope',
                  'subject_id',
                  'display_ordinal_at_change',
                  'recognition_revision',
                  'subject_version',
                  'snapshot_version',
                  'photo_version',
                  'project_version',
                  'operation_id',
                  'before',
                  'after',
                  'occurred_at',
                }),
              ),
            ),
      ) {
    if (items.length > 100) r.fail('items', '历史页超出上限');
    final ids = <String>{}, operations = <String>{};
    var previous = 0;
    for (final event in items) {
      if (event.fileId != fileId || event.sequence <= previous || event.sequence > through || !ids.add(event.eventId) || !operations.add(event.operationId)) r.fail('items', '历史身份、顺序或范围不一致');
      previous = event.sequence;
    }
    if (next > through || items.isNotEmpty && next != items.last.sequence || hasMore && (items.isEmpty || next >= through)) r.fail('next_event_seq', '历史游标不一致');
  }
  final String deviceId, projectId, fileId;
  final int through, next;
  final bool hasMore;
  final List<MultiBirdHistoryEvent> items;
}

enum MultiBirdSummaryAvailability {
  ready,
  pending,
  processing,
  failed,
  legacy,
  notFound;

  String get wireValue => this == notFound ? 'not_found' : name;
}

/// N3 is a photo-level projection, never a list of independent gallery cards.
class MultiBirdSummary {
  factory MultiBirdSummary.fromJson(Map<String, dynamic> json) => MultiBirdSummary._(
    _Wire(json, 'summary', const {
      'file_id',
      'photo_version',
      'recognition_revision',
      'snapshot_version',
      'availability',
      'candidate_count',
      'total_detected_count',
      'truncated',
      'primary_subject_id',
      'primary_display_species',
    }),
  );
  MultiBirdSummary._(_Wire r)
    : fileId = r.text('file_id')!,
      photoVersion = r.value['photo_version'] == null ? null : r.integer('photo_version'),
      revision = r.text('recognition_revision', nullable: true),
      snapshotVersion = r.value['snapshot_version'] == null ? null : r.integer('snapshot_version'),
      availability = MultiBirdSummaryAvailability.values.where((v) => v.wireValue == r.value['availability']).firstOrNull ?? r.fail('availability', '未知摘要状态'),
      candidateCount = r.value['candidate_count'] == null ? null : r.integer('candidate_count'),
      totalDetectedCount = r.value['total_detected_count'] == null ? null : r.integer('total_detected_count'),
      truncated = r.value['truncated'] == null ? null : r.boolean('truncated'),
      primarySubjectId = r.text('primary_subject_id', nullable: true),
      primaryDisplaySpecies = r.text('primary_display_species', nullable: true, maxLength: 256) {
    if (availability == MultiBirdSummaryAvailability.notFound ? photoVersion != null : photoVersion == null) r.fail('photo_version', '照片版本与可用状态不一致');
    if (availability == MultiBirdSummaryAvailability.ready) {
      if (revision == null || snapshotVersion == null || candidateCount == null || truncated == null) r.fail('availability', '完成的摘要缺少识别版本或目标计数');
      if (!truncated! && totalDetectedCount != candidateCount || truncated! && (candidateCount == 0 || totalDetectedCount != null && totalDetectedCount! <= candidateCount!)) r.fail('truncated', '目标总数和截断状态不一致');
      if (candidateCount == 0 && primarySubjectId != null || primarySubjectId == null && primaryDisplaySpecies != null) r.fail('primary_subject_id', '主鸟与目标状态不一致');
    } else if ([revision, snapshotVersion, candidateCount, totalDetectedCount, truncated, primarySubjectId, primaryDisplaySpecies].any((v) => v != null)) {
      r.fail('availability', '尚无当前结果时多鸟信息必须为 null');
    }
  }
  final String fileId;
  final int? photoVersion, snapshotVersion, candidateCount, totalDetectedCount;
  final String? revision, primarySubjectId, primaryDisplaySpecies;
  final bool? truncated;
  final MultiBirdSummaryAvailability availability;
  Map<String, dynamic> toJson() => {
    'file_id': fileId,
    'photo_version': photoVersion,
    'recognition_revision': revision,
    'snapshot_version': snapshotVersion,
    'availability': availability.wireValue,
    'candidate_count': candidateCount,
    'total_detected_count': totalDetectedCount,
    'truncated': truncated,
    'primary_subject_id': primarySubjectId,
    'primary_display_species': primaryDisplaySpecies,
  };
}

class MultiBirdSummaryPage {
  factory MultiBirdSummaryPage.fromJson(Map<String, dynamic> json) => MultiBirdSummaryPage._(_Wire(json, 'summaries', const {'device_id', 'project_id', 'project_version', 'items'}));
  MultiBirdSummaryPage._(_Wire r)
    : deviceId = r.text('device_id')!,
      projectId = r.text('project_id')!,
      projectVersion = r.integer('project_version'),
      items = List.unmodifiable(r.objects('items').map((item) => MultiBirdSummary.fromJson(item.value))) {
    if (items.length > 60 || items.map((s) => s.fileId).toSet().length != items.length) r.fail('items', '摘要超出上限或包含重复照片');
  }
  final String deviceId, projectId;
  final int projectVersion;
  final List<MultiBirdSummary> items;
}

/// Strict reads: missing values never become synthetic zeros or empty results.
class _Wire {
  _Wire(this.value, this.path, Set<String> fields) {
    expect(fields);
  }
  final Map<String, dynamic> value;
  final String path;
  _Wire expect(Set<String> fields) {
    if (value.keys.toSet().difference(fields).isNotEmpty || fields.difference(value.keys.toSet()).isNotEmpty) fail('', '字段缺失或包含未定义字段');
    return this;
  }

  Never fail(String field, String reason) => throw ProtocolCompatibilityException(field.isEmpty ? path : '$path.$field', reason);
  static Map<String, dynamic> object(Object? raw, String path) {
    if (raw is! Map || raw.keys.any((k) => k is! String)) throw ProtocolCompatibilityException(path, '必须为对象');
    return Map<String, dynamic>.from(raw);
  }

  _Wire child(String key, Set<String> fields) => _Wire(object(value[key], '$path.$key'), '$path.$key', fields);
  Iterable<_Wire> objects(String key) sync* {
    final raw = value[key];
    if (raw is! List) fail(key, '必须为数组');
    for (var i = 0; i < raw.length; i++) {
      final objectValue = object(raw[i], '$path.$key[$i]');
      yield _Wire(objectValue, '$path.$key[$i]', objectValue.keys.toSet());
    }
  }

  String? text(String key, {bool nullable = false, int? maxLength}) {
    final raw = value[key];
    if (raw == null && nullable) return null;
    if (raw is! String || raw.isEmpty || raw.trim() != raw || maxLength != null && raw.runes.length > maxLength) fail(key, '必须为非空且格式正确的字符串');
    return raw;
  }

  int integer(String key, {int minimum = 0}) {
    final raw = value[key];
    if (raw is! int || raw < minimum || raw > 9007199254740991) fail(key, '必须为有效整数');
    return raw;
  }

  double number(String key, {double? maximum, bool positive = false}) {
    final raw = value[key];
    if (raw is! num || !raw.isFinite || raw < 0 || positive && raw <= 0 || maximum != null && raw > maximum) fail(key, '数值超出协议范围');
    return raw.toDouble();
  }

  bool boolean(String key) {
    final raw = value[key];
    if (raw is! bool) fail(key, '必须为布尔值');
    return raw;
  }

  T enumeration<T extends Enum>(String key, List<T> values) {
    for (final v in values) {
      if (v.name == value[key]) return v;
    }
    return fail(key, '未知状态');
  }

  static void timestamp(String raw, String path) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,9})?(Z|[+-](\d{2}):(\d{2}))$').firstMatch(raw);
    if (m != null) {
      final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
      final d = DateTime.utc(v[0], v[1], v[2]);
      if (d.year == v[0] && d.month == v[1] && d.day == v[2] && v[3] <= 23 && v[4] <= 59 && v[5] <= 59 && (m.group(7) == 'Z' || int.parse(m.group(8)!) <= 23 && int.parse(m.group(9)!) <= 59)) return;
    }
    throw ProtocolCompatibilityException(path, '必须为有效的带时区时间');
  }
}
