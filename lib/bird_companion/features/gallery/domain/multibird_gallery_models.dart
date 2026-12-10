import 'dart:convert';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'photo_query.dart';
import 'photo_repository.dart';

const multibirdGalleryVersion = 'multibird-gallery-v1';
const multibirdGalleryRule = 'completed-detection-min2-v1';

int galleryInt(Map<String, dynamic> value, String key) {
  final raw = value[key];
  if (raw is! int || raw < 0 || raw > 9007199254740991) throw ProtocolCompatibilityException(key, '缺少有效的安全非负整数');
  return raw;
}

bool isMultiBirdPhoto(MultiBirdSummary summary) => summary.availability == MultiBirdSummaryAvailability.ready && ((summary.candidateCount ?? 0) >= 2 || summary.truncated == true);

class MultibirdGalleryUnavailable implements Exception {
  const MultibirdGalleryUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

Map<String, dynamic> galleryObject(Object? value) {
  if (value is! Map || value.keys.any((k) => k is! String)) throw const ProtocolCompatibilityException('multibird_gallery', '响应对象无效');
  return Map<String, dynamic>.from(value);
}

void galleryFields(Map<String, dynamic> value, Set<String> fields) {
  if (value.keys.toSet().difference(fields).isNotEmpty || fields.difference(value.keys.toSet()).isNotEmpty) throw const ProtocolCompatibilityException('multibird_gallery', '响应字段缺失或不受支持');
}

class MultibirdGalleryCapabilities {
  const MultibirdGalleryCapabilities({required this.summaries, this.filter = false, this.counts = false});
  final bool summaries, filter, counts;
  factory MultibirdGalleryCapabilities.parse(Map<String, dynamic> data) {
    final summaries = MultiBirdCapabilities.fromApiData(data).summaries;
    final raw = data['multibird_gallery'];
    if (raw == null) return MultibirdGalleryCapabilities(summaries: summaries);
    final value = galleryObject(raw);
    if (value['contract_version'] != multibirdGalleryVersion) return MultibirdGalleryCapabilities(summaries: summaries);
    galleryFields(value, {'contract_version', 'classification_rule', 'list_filter', 'project_counts', 'snapshot_pagination', 'maximum_page_size'});
    if (value['classification_rule'] != multibirdGalleryRule ||
        value['snapshot_pagination'] != true ||
        value['maximum_page_size'] != 60 ||
        value['list_filter'] is! bool ||
        value['project_counts'] is! bool ||
        !summaries && (value['list_filter'] == true || value['project_counts'] == true)) {
      throw const ProtocolCompatibilityException('multibird_gallery.capabilities', '能力声明不一致');
    }
    return MultibirdGalleryCapabilities(summaries: summaries, filter: value['list_filter'] == true, counts: value['project_counts'] == true);
  }
}

int galleryCodePointCompare(String a, String b) {
  final left = a.runes.toList(), right = b.runes.toList();
  for (var i = 0; i < left.length && i < right.length; i++) {
    final d = left[i].compareTo(right[i]);
    if (d != 0) return d;
  }
  return left.length.compareTo(right.length);
}

String? _text(String? value) {
  final result = value?.trim().toLowerCase();
  return result == null || result.isEmpty ? null : result;
}

Map<String, dynamic> multibirdGalleryFilter(PhotoQuery query) => {
  'bird_count_min': query.multiBirdOnly ? 2 : null,
  'species': _text(query.species),
  'search': _text(query.search),
  'min_score': query.minScore,
  'min_confidence': query.minConfidence,
  'tags': query.tags.map((t) => t.trim().toLowerCase()).where((t) => t.isNotEmpty).toSet().toList()..sort(galleryCodePointCompare),
  'keep_state': query.keepState,
  'analysis_state': query.analysisState,
  'clarity_state': query.clarityState,
  'recognition_state': query.recognitionState,
  'recommended_only': query.recommendedOnly,
  'group_id': query.groupId,
  'scene_id': query.sceneId,
};

Object? _canonical(Object? value) => value is Map
    ? {for (final key in value.keys.toList()..sort()) key: _canonical(value[key])}
    : value is List
    ? value.map(_canonical).toList()
    : value;
bool galleryEqual(Object? a, Object? b) => jsonEncode(_canonical(a)) == jsonEncode(_canonical(b));

/// The opt-in response is checked before any row or count reaches the UI.
PhotoPage parseMultibirdGalleryPage(Map<String, dynamic> data, {required String device, required String project, required PhotoQuery query, required MultibirdGalleryCapabilities capabilities, int? version, int alreadyLoaded = 0}) {
  galleryFields(data, {'items', 'version', 'has_more', 'next_cursor', 'multibird_gallery'});
  final meta = galleryObject(data['multibird_gallery']);
  galleryFields(meta, {'contract_version', 'classification_rule', 'device_id', 'project_id', 'project_version', 'applied_filter', 'sort', 'page_size', 'project_counts', 'matched_photo_count'});
  final receivedVersion = galleryInt(data, 'version');
  if (version != null && receivedVersion != version) throw PhotoSnapshotChanged(version, receivedVersion: receivedVersion);
  if (meta['contract_version'] != multibirdGalleryVersion ||
      meta['classification_rule'] != multibirdGalleryRule ||
      meta['device_id'] != device ||
      meta['project_id'] != project ||
      meta['project_version'] != receivedVersion ||
      meta['sort'] != query.sort ||
      meta['page_size'] != query.pageSize ||
      !galleryEqual(meta['applied_filter'], multibirdGalleryFilter(query))) {
    throw const ProtocolCompatibilityException('multibird_gallery.scope', '列表与当前盒子、版本或筛选条件不一致');
  }
  final rows = data['items'];
  if (rows is! List || rows.length > query.pageSize || data['has_more'] is! bool || data['next_cursor'] != null && (data['next_cursor'] is! String || (data['next_cursor'] as String).trim().isEmpty)) {
    throw const ProtocolCompatibilityException('multibird_gallery.page', '分页格式无效');
  }
  final photos = rows.map((raw) {
    final row = galleryObject(raw);
    galleryInt(row, 'version');
    for (final field in ['file_id', 'filename', 'format']) {
      final text = row[field];
      if (text is! String || text.isEmpty || text.trim() != text) throw ProtocolCompatibilityException(field, '照片字段缺失或无效');
    }
    for (final field in ['thumb_ref', 'preview_ref']) {
      if (!row.containsKey(field) || row[field] != null && row[field] is! String) throw ProtocolCompatibilityException(field, '照片媒体字段缺失或无效');
    }
    if (row['is_recommended'] is! bool ||
        row['user_tags'] is! List ||
        (row['user_tags'] as List).any((t) => t is! String) ||
        !const {'queued', 'processing', 'completed', 'low_confidence', 'skipped', 'failed'}.contains(row['analysis_state'])) {
      throw const ProtocolCompatibilityException('multibird_gallery.photo', '照片状态字段缺失或无效');
    }
    return PhotoSummary.fromJson(row);
  }).toList();
  if (photos.map((p) => p.id).toSet().length != photos.length || data['has_more'] == true && (photos.isEmpty || data['next_cursor'] == null) || data['has_more'] == false && data['next_cursor'] != null) {
    throw const ProtocolCompatibilityException('multibird_gallery.page', '分页重复或未继续前进');
  }
  int? multi, unknown, matched;
  if (capabilities.counts) {
    final counts = galleryObject(meta['project_counts']);
    galleryFields(counts, {'scope', 'project_photo_count', 'no_bird_photo_count', 'single_bird_photo_count', 'multibird_photo_count', 'unknown_photo_count'});
    final total = galleryInt(counts, 'project_photo_count');
    multi = galleryInt(counts, 'multibird_photo_count');
    unknown = galleryInt(counts, 'unknown_photo_count');
    matched = galleryInt(meta, 'matched_photo_count');
    final sum = multi + unknown + galleryInt(counts, 'no_bird_photo_count') + galleryInt(counts, 'single_bird_photo_count');
    final observed = alreadyLoaded + photos.length;
    if (counts['scope'] != 'project_snapshot' || total != sum || matched > multi || observed > matched || data['has_more'] == true && observed >= matched || data['has_more'] == false && observed != matched) {
      throw const ProtocolCompatibilityException('multibird_gallery.counts', '统计与完整项目或分页不一致');
    }
  } else if (meta['project_counts'] != null || meta['matched_photo_count'] != null) {
    throw const ProtocolCompatibilityException('multibird_gallery.counts', '未声明的统计能力');
  }
  return PhotoPage(items: photos, hasMore: data['has_more'] == true, nextCursor: data['next_cursor'] as String?, projectVersion: receivedVersion, matchedCount: matched, multiBirdCount: multi, unknownBirdCount: unknown);
}
