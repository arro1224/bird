import 'package:equatable/equatable.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';

class BatchSummary extends Equatable {
  const BatchSummary({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.totalFiles,
    required this.analyzedCount,
    required this.reviewCount,
    required this.keepCount,
    required this.discardCount,
    required this.pendingCopyCount,
    required this.copyState,
    this.state,
    this.activeJobId,
    this.sceneCount = 0,
    this.burstGroupCount = 0,
    this.cover,
    this.recognizedCount,
    this.filteredCount,
    this.previewCount,
    this.thumbnailCount,
    this.countsUpdatedAt,
    this.countsFromCache = false,
    this.countsDeviceId,
    this.projectVersion,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final int totalFiles;
  final int analyzedCount;
  final int reviewCount;
  int get pendingReviewCount => reviewCount;
  final int keepCount;
  final int discardCount;
  final int pendingCopyCount;
  final String copyState;
  final String? state;
  final String? activeJobId;
  final int sceneCount;
  final int burstGroupCount;
  final PreviewRef? cover;
  final int? recognizedCount, filteredCount, previewCount, thumbnailCount;

  String get photoSummary => [
    '$totalFiles 张',
    if (previewCount != null) '盒子预览 $previewCount 张',
    if (thumbnailCount != null) '小图 $thumbnailCount 张',
  ].join(' · ');
  String get takenAt => createdAt.toLocal().toString().substring(0, 16);
  final DateTime? countsUpdatedAt;
  final bool countsFromCache;
  final String? countsDeviceId;

  /// Project CAS used only by files/actions, never a photo decision version.
  final int? projectVersion;

  factory BatchSummary.fromJson(Map<String, dynamic> json) => BatchSummary(
    id: ProtocolValidation.requiredId(json, 'project_id'),
    name: json['name']?.toString() ?? json['project_name']?.toString() ?? '未命名拍摄记录',
    createdAt:
        ProtocolValidation.optionalDateTime(json, 'created_at') ??
        (throw const ProtocolCompatibilityException(
          'created_at',
          '不能为空',
        )),
    totalFiles: ProtocolValidation.nonNegativeInt(json, 'total_files'),
    analyzedCount: ProtocolValidation.nonNegativeInt(
      json,
      'analyzed_count',
    ),
    reviewCount: json['pending_review_count'] != null ? ProtocolValidation.nonNegativeInt(json, 'pending_review_count') : ProtocolValidation.nonNegativeInt(json, 'review_count'),
    keepCount: ProtocolValidation.nonNegativeInt(json, 'keep_count'),
    discardCount: ProtocolValidation.nonNegativeInt(
      json,
      'discard_count',
    ),
    pendingCopyCount: ProtocolValidation.nonNegativeInt(
      json,
      'pending_copy_count',
    ),
    copyState: json['copy_state']?.toString() ?? 'unknown',
    state: _optionalString(json['state']),
    activeJobId: _optionalString(json['active_job_id']),
    sceneCount: (json['scene_count'] as num?)?.toInt() ?? 0,
    burstGroupCount: (json['burst_group_count'] as num?)?.toInt() ?? 0,
    cover: json['cover'] is Map ? PreviewRef.fromJson(Map<String, dynamic>.from(json['cover'] as Map)) : null,
    recognizedCount: ProtocolValidation.optionalNonNegativeInt(json, 'recognized_count'),
    previewCount: ProtocolValidation.optionalNonNegativeInt(json, 'preview_count'),
    thumbnailCount: ProtocolValidation.optionalNonNegativeInt(json, 'thumbnail_count'),
    filteredCount: ProtocolValidation.optionalNonNegativeInt(json, 'filtered_count'),
    countsUpdatedAt: ProtocolValidation.optionalDateTime(json, '_app_counts_updated_at'),
    countsFromCache: json['_app_counts_from_cache'] == true,
    countsDeviceId: json['_app_counts_device_id'] as String?,
    projectVersion: ProtocolValidation.optionalNonNegativeInt(json, 'version'),
  );

  Map<String, dynamic> toJson() => {
    'project_id': id,
    'name': name,
    'created_at': createdAt.toIso8601String(),
    'total_files': totalFiles,
    'analyzed_count': analyzedCount,
    'pending_review_count': reviewCount,
    // Keep the legacy field while older K7 firmware is still supported.
    'review_count': reviewCount,
    'keep_count': keepCount,
    'discard_count': discardCount,
    'pending_copy_count': pendingCopyCount,
    'copy_state': copyState,
    if (state != null) 'state': state,
    if (activeJobId != null) 'active_job_id': activeJobId,
    'scene_count': sceneCount,
    'burst_group_count': burstGroupCount,
    if (cover != null) 'cover': cover!.toJson(),
    if (recognizedCount != null) 'recognized_count': recognizedCount,
    if (previewCount != null) 'preview_count': previewCount,
    if (thumbnailCount != null) 'thumbnail_count': thumbnailCount,
    if (filteredCount != null) 'filtered_count': filteredCount,
    if (countsUpdatedAt != null) '_app_counts_updated_at': countsUpdatedAt!.toUtc().toIso8601String(),
    if (countsFromCache) '_app_counts_from_cache': true,
    if (countsDeviceId != null) '_app_counts_device_id': countsDeviceId,
    if (projectVersion != null) 'version': projectVersion,
  };

  BatchSummary copyWith({
    int? reviewCount,
    int? keepCount,
    int? discardCount,
    String? state,
    String? activeJobId,
    DateTime? countsUpdatedAt,
    bool? countsFromCache,
    String? countsDeviceId,
    int? projectVersion,
  }) => BatchSummary(
    id: id,
    name: name,
    createdAt: createdAt,
    totalFiles: totalFiles,
    analyzedCount: analyzedCount,
    reviewCount: reviewCount ?? this.reviewCount,
    keepCount: keepCount ?? this.keepCount,
    discardCount: discardCount ?? this.discardCount,
    pendingCopyCount: pendingCopyCount,
    copyState: copyState,
    state: state ?? this.state,
    activeJobId: activeJobId ?? this.activeJobId,
    sceneCount: sceneCount,
    burstGroupCount: burstGroupCount,
    cover: cover,
    recognizedCount: recognizedCount,
    filteredCount: filteredCount,
    previewCount: previewCount,
    thumbnailCount: thumbnailCount,
    countsUpdatedAt: countsUpdatedAt ?? this.countsUpdatedAt,
    countsFromCache: countsFromCache ?? this.countsFromCache,
    countsDeviceId: countsDeviceId ?? this.countsDeviceId,
    projectVersion: projectVersion ?? this.projectVersion,
  );

  @override
  List<Object?> get props => [
    id,
    name,
    createdAt,
    totalFiles,
    analyzedCount,
    reviewCount,
    keepCount,
    discardCount,
    pendingCopyCount,
    copyState,
    state,
    activeJobId,
    sceneCount,
    burstGroupCount,
    cover,
    recognizedCount,
    filteredCount,
    previewCount,
    thumbnailCount,
    countsUpdatedAt,
    countsFromCache,
    countsDeviceId,
    projectVersion,
  ];
}

String? _optionalString(Object? value) {
  final normalized = value?.toString().trim();
  return normalized == null || normalized.isEmpty ? null : normalized;
}
