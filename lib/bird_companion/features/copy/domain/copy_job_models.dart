/// RC3 任务闭环响应模型（birdbox-copy-v1 §12/§13.5/§13.6）。
///
/// 与 `copy_models.dart` 的发送端严格解析相反，本文件全部为**容错解析**：
/// 响应协议尚未冻结（联调期后端 OpenAPI 可能增改字段），因此约定：
/// - 未知字段一律忽略；
/// - 缺失字段给默认值（绝不抛 `ProtocolCompatibilityException`，
///   仅 `CopyJobDetail.copyJobId` 等无法降级的身份字段除外）；
/// - 未知枚举保留原始 wire 值展示，不崩溃；`allowed_actions`
///   中的未知动作直接丢弃（迁移对照 §3.5：只渲染可识别的按钮）。
///
/// 能力声明模型（CopyCapabilities）沿用 copy_models.dart 的 rc3 严格版本。
library;

import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';

/// 复制任务状态机（§12）。常量类而非 enum：未知 wire 值保留原始字符串。
class CopyJobState {
  const CopyJobState._(this.wire, this.label, {required this.isTerminal}) : isCustom = false;

  const CopyJobState._custom(String raw) : wire = raw, label = raw, isTerminal = false, isCustom = true;

  static const draft = CopyJobState._('draft', '已创建', isTerminal: false);
  static const preflighted = CopyJobState._(
    'preflighted',
    '预检完成',
    isTerminal: false,
  );
  static const queued = CopyJobState._('queued', '排队中', isTerminal: false);
  static const acquiringTarget = CopyJobState._(
    'acquiring_target',
    '正在获取目标盘',
    isTerminal: false,
  );
  static const running = CopyJobState._('running', '复制中', isTerminal: false);
  static const pauseRequested = CopyJobState._(
    'pause_requested',
    '正在暂停',
    isTerminal: false,
  );
  static const paused = CopyJobState._('paused', '已暂停', isTerminal: false);
  static const cancelRequested = CopyJobState._(
    'cancel_requested',
    '正在取消',
    isTerminal: false,
  );
  static const cancelled = CopyJobState._('cancelled', '已取消', isTerminal: true);
  static const waitingForSource = CopyJobState._(
    'waiting_for_source',
    '等待相机卡',
    isTerminal: false,
  );
  static const waitingForTarget = CopyJobState._(
    'waiting_for_target',
    '等待目标设备',
    isTerminal: false,
  );
  static const completed = CopyJobState._('completed', '已完成', isTerminal: true);
  static const waitingForStorage = CopyJobState._('waiting_for_storage', '存储暂不可用', isTerminal: false);
  static const completedWithErrors = CopyJobState._(
    'completed_with_errors',
    '部分完成',
    isTerminal: true,
  );
  static const failed = CopyJobState._('failed', '失败', isTerminal: true);

  /// 解析失败（null/空）时的兜底；未知 wire 值走 `_custom` 保留原文。
  static const unknown = CopyJobState._('unknown', '未知状态', isTerminal: false);

  final String wire;
  final String label;
  final bool isTerminal;
  final bool isCustom;

  /// 文件仍在推进（含暂停/取消过渡期：当前文件完成后才停）。
  bool get isRunning => switch (wire) {
    'running' || 'acquiring_target' || 'pause_requested' || 'cancel_requested' => true,
    _ => false,
  };

  bool get isWaitingDevice => switch (wire) {
    'waiting_for_source' || 'waiting_for_target' || 'waiting_for_storage' => true,
    _ => false,
  };

  bool get isTransition => switch (wire) {
    'pause_requested' || 'cancel_requested' => true,
    _ => false,
  };

  static CopyJobState fromWire(String? raw) {
    if (raw == null || raw.trim().isEmpty) return unknown;
    return switch (raw.trim()) {
      'draft' => draft,
      'preflighted' => preflighted,
      'queued' => queued,
      'acquiring_target' => acquiringTarget,
      'running' => running,
      'pause_requested' => pauseRequested,
      'paused' => paused,
      'cancel_requested' => cancelRequested,
      'cancelled' => cancelled,
      'waiting_for_source' => waitingForSource,
      'waiting_for_target' => waitingForTarget,
      'waiting_for_storage' => waitingForStorage,
      'completed' => completed,
      'completed_with_errors' => completedWithErrors,
      'failed' => failed,
      _ => CopyJobState._custom(raw.trim()),
    };
  }

  @override
  bool operator ==(Object other) => other is CopyJobState && other.wire == wire;

  @override
  int get hashCode => wire.hashCode;
}

/// 文件项状态（§12）。与 `CopyJobState` 同样容错：未知值保留原文。
class CopyItemState {
  const CopyItemState._(this.wire, this.label);

  const CopyItemState._custom(String raw) : wire = raw, label = raw;

  static const pending = CopyItemState._('pending', '待复制');
  static const copying = CopyItemState._('copying', '复制中');
  static const verifying = CopyItemState._('verifying', '校验中');
  static const copied = CopyItemState._('copied', '已复制');
  static const failed = CopyItemState._('failed', '失败');
  static const skippedConflict = CopyItemState._('skipped_conflict', '同名跳过');
  static const notApplicable = CopyItemState._('not_applicable', '不适用');

  final String wire;
  final String label;

  static CopyItemState fromWire(String? raw) {
    if (raw == null || raw.trim().isEmpty) return pending;
    return switch (raw.trim()) {
      'pending' => pending,
      'copying' => copying,
      'verifying' => verifying,
      'copied' => copied,
      'failed' => failed,
      'skipped_conflict' => skippedConflict,
      'not_applicable' => notApplicable,
      _ => CopyItemState._custom(raw.trim()),
    };
  }

  @override
  bool operator ==(Object other) => other is CopyItemState && other.wire == wire;

  @override
  int get hashCode => wire.hashCode;
}

/// 任务详情允许的动作（迁移对照 §3.5）。未知名直接丢弃。
class CopyAllowedAction {
  const CopyAllowedAction._(this.wire, this.label);

  static const pause = CopyAllowedAction._('pause', '暂停');
  static const resume = CopyAllowedAction._('resume', '继续');
  static const cancel = CopyAllowedAction._('cancel', '取消任务');
  static const retryFailed = CopyAllowedAction._('retry_failed', '重试失败项');
  static const safeRemoveSource = CopyAllowedAction._(
    'safe_remove_source',
    '安全移除源设备',
  );
  static const safeRemoveTarget = CopyAllowedAction._(
    'safe_remove_target',
    '安全移除目标设备',
  );

  static const values = [
    pause,
    resume,
    cancel,
    retryFailed,
    safeRemoveSource,
    safeRemoveTarget,
  ];

  final String wire;
  final String label;

  static CopyAllowedAction? fromWire(String? raw) {
    if (raw == null) return null;
    return switch (raw.trim()) {
      'pause' => pause,
      'resume' => resume,
      'cancel' => cancel,
      'retry_failed' => retryFailed,
      'safe_remove_source' => safeRemoveSource,
      'safe_remove_target' => safeRemoveTarget,
      _ => null,
    };
  }

  @override
  bool operator ==(Object other) => other is CopyAllowedAction && other.wire == wire;

  @override
  int get hashCode => wire.hashCode;
}

/// 任务进度统计（§13.5）。全部数值缺失给 0/null，不做格式校验。
class CopyJobStats {
  const CopyJobStats({
    required this.totalFiles,
    required this.copiedFiles,
    required this.failedFiles,
    required this.skippedFiles,
    required this.notApplicableFiles,
    required this.totalBytes,
    required this.copiedBytes,
    this.elapsedSeconds,
    this.etaSeconds,
    this.bytesPerSecond,
    this.currentFile,
    this.progressPercent,
    this.knownFileCounts = const {'total_files', 'copied_files', 'failed_files', 'skipped_files', 'not_applicable_files'},
    this.copiedBytesKnown = true,
  });

  final int totalFiles;
  final int copiedFiles;
  final int failedFiles;
  final int skippedFiles;
  final int notApplicableFiles;
  final int totalBytes;
  final int copiedBytes;
  final num? elapsedSeconds;
  final int? etaSeconds;
  final num? bytesPerSecond;
  final String? currentFile;

  /// 后端 P1-5 反馈当前为假值：UI 对 0/null 必须不渲染进度卡。
  final double? progressPercent;

  /// Missing/invalid fields must not become evidence of zero outcomes.
  final Set<String> knownFileCounts;
  final bool copiedBytesKnown;

  factory CopyJobStats.fromJson(Map<String, dynamic> json) => CopyJobStats(
    totalFiles: _int(json, 'total_files') ?? 0,
    copiedFiles: _int(json, 'copied_files') ?? 0,
    failedFiles: _int(json, 'failed_files') ?? 0,
    skippedFiles: _int(json, 'skipped_files') ?? 0,
    notApplicableFiles: _int(json, 'not_applicable_files') ?? 0,
    totalBytes: _int(json, 'total_bytes') ?? 0,
    copiedBytes: _int(json, 'copied_bytes') ?? 0,
    elapsedSeconds: _nonNegativeNumber(json['elapsed_seconds']),
    etaSeconds: _int(json, 'eta_seconds'),
    bytesPerSecond: _nonNegativeNumber(json['bytes_per_second']),
    currentFile: json['current_file']?.toString(),
    progressPercent: _progressPercent(json['progress_percent']),
    copiedBytesKnown: json['copied_bytes'] is int && (json['copied_bytes'] as int) >= 0,
    knownFileCounts: Set.unmodifiable({'total_files', 'copied_files', 'failed_files', 'skipped_files', 'not_applicable_files'}.where((key) => json[key] is int && (json[key] as int) >= 0)),
  );

  /// Only use valid server progress. total_files outcome coverage is not yet
  /// confirmed on the board; copied/total cannot be used as a substitute.
  double? get effectiveProgressPercent {
    final explicit = progressPercent;
    return explicit != null && explicit.isFinite && explicit > 0 && explicit <= 1 ? explicit : null;
  }
}

/// 任务详情中的设备展示快照（§13.5）。
///
/// 响应字段未冻结，全部 nullable；**不得复用** `StorageDeviceSummary.fromJson`
/// （发送端严格模型，联调期会崩）。
class CopyJobDeviceSnapshot {
  const CopyJobDeviceSnapshot({
    this.mediaId,
    this.displayName,
    this.kind,
    this.userAlias,
  });

  final String? mediaId;
  final String? displayName;
  final String? kind;
  final String? userAlias;

  String? get presentationLabel {
    final alias = userAlias?.trim();
    if (_usableDeviceName(alias, mediaId)) return alias;
    final name = displayName?.trim();
    if (_usableDeviceName(name, mediaId)) return name;
    return null;
  }

  factory CopyJobDeviceSnapshot.fromJson(Map<String, dynamic> json) => CopyJobDeviceSnapshot(
    mediaId: _string(json, 'media_id'),
    displayName: _string(json, 'display_name'),
    kind: _string(json, 'kind'),
    userAlias: _string(json, 'user_alias'),
  );
}

/// 复制任务详情（§13.5）。
class CopyJobDetail {
  const CopyJobDetail({
    required this.copyJobId,
    required this.state,
    required this.stateVersion,
    this.stateVersionKnown = true,
    required this.eventSeq,
    required this.allowedActions,
    this.stats,
    this.sourceDevice,
    this.targetDevice,
    this.scopeWire,
    this.batchId,
    this.selectionId,
    this.createdAt,
    this.startedAt,
    this.finishedAt,
    this.reviewExportEnabled,
    this.errorCode,
    this.errorMessage,
    this.origin,
    this.parentSessionId,
    this.skippedDuplicateCount,
    this.targetDeviceLabel,
    this.targetFolderPath,
    this.estimatedCopyBytes,
  });

  /// 唯一必填字段：没有任务 id 时该响应不可用，直接抛协议异常。
  final String copyJobId;
  final CopyJobState state;

  /// 依次尝试 state_version / expected_state_version / version，缺省 0。
  final int stateVersion;
  final bool stateVersionKnown;
  final int eventSeq;
  final CopyJobStats? stats;
  final CopyJobDeviceSnapshot? sourceDevice;
  final CopyJobDeviceSnapshot? targetDevice;

  /// 只渲染后端返回的可识别动作（未知动作解析时已丢弃）。
  final List<CopyAllowedAction> allowedActions;
  final String? scopeWire;
  final String? batchId;
  final String? selectionId;
  final DateTime? createdAt;
  final DateTime? startedAt;
  final DateTime? finishedAt;

  /// Frozen task configuration, never the phone's current preference.
  final bool? reviewExportEnabled;

  /// 任务级失败原因（v10 问题 2：不可恢复时必须给出明确错误码）。
  /// 后端字段未冻结，容错读取；缺失时不显示。
  final String? errorCode;
  final String? errorMessage;

  /// Additive server association; absence never establishes a guessed parent.
  final String? origin;
  final String? parentSessionId;

  /// V4B B3 可选账本字段（12-10 交接协议，缺省时保留 null 未知态）。
  final int? skippedDuplicateCount;
  final String? targetDeviceLabel;
  final String? targetFolderPath;
  final int? estimatedCopyBytes;

  bool get isFullBackup => scopeWire == 'media_full_backup';

  factory CopyJobDetail.fromJson(Map<String, dynamic> json) {
    final rawState = json['state'];
    if (rawState == null) {
      throw const ProtocolCompatibilityException('state', '不能为空');
    }
    final rawStats = json['stats'] ?? json['progress'];
    final metrics = rawStats is Map ? Map<String, dynamic>.from(rawStats) : <String, dynamic>{};
    final timing = json['timing'];
    if (timing is Map) {
      for (final key in ['elapsed_seconds', 'bytes_per_second']) {
        if (_nonNegativeNumber(metrics[key]) == null && _nonNegativeNumber(timing[key]) != null) metrics[key] = timing[key];
      }
    }
    final rawActions = json['allowed_actions'];
    final version = _nonNegativeCount(json['state_version']) ?? _nonNegativeCount(json['expected_state_version']) ?? _nonNegativeCount(json['version']);
    return CopyJobDetail(
      copyJobId: ProtocolValidation.requiredId(json, 'copy_job_id'),
      state: CopyJobState.fromWire(rawState?.toString()),
      stateVersion: version ?? 0,
      stateVersionKnown: version != null,
      eventSeq: _int(json, 'event_seq') ?? 0,
      stats: rawStats is Map || timing is Map ? CopyJobStats.fromJson(metrics) : null,
      sourceDevice: _jobDeviceSnapshot(json, 'source'),
      targetDevice: _jobDeviceSnapshot(json, 'target'),
      allowedActions: (rawActions is List ? rawActions : const []).map((action) => CopyAllowedAction.fromWire(action?.toString())).whereType<CopyAllowedAction>().toList(growable: false),
      scopeWire: _string(json, 'scope'),
      batchId: _string(json, 'batch_id'),
      selectionId: _string(json, 'selection_id'),
      createdAt: ProtocolValidation.optionalDateTime(json, 'created_at'),
      startedAt: ProtocolValidation.optionalDateTime(json, 'started_at'),
      finishedAt: ProtocolValidation.optionalDateTime(json, 'finished_at'),
      reviewExportEnabled: json['review_export'] is Map && (json['review_export'] as Map)['enabled'] is bool ? (json['review_export'] as Map)['enabled'] as bool : null,
      errorCode: _string(json, 'error_code') ?? _string(json, 'failure_reason'),
      errorMessage: _string(json, 'error_message') ?? _string(json, 'failure_message'),
      origin: _string(json, 'origin'),
      parentSessionId: json['parent_session_id'] == null ? null : ProtocolValidation.requiredId(json, 'parent_session_id'),
      skippedDuplicateCount: _nonNegativeCount(json['skipped_duplicate_count']),
      targetDeviceLabel: _string(json, 'target_device_label'),
      targetFolderPath: _relativeReportFolder(json['target_folder_path']),
      estimatedCopyBytes: _nonNegativeCount(json['estimated_copy_bytes']),
    );
  }
}

/// 任务列表行（列表端点契约未冻结：仅要求 copy_job_id，其余容错）。
class CopyJobListItem {
  const CopyJobListItem({
    required this.copyJobId,
    required this.state,
    this.scopeWire,
    this.stats,
    this.createdAt,
    this.isFollowChild = false,
  });

  final String copyJobId;
  final CopyJobState state;
  final String? scopeWire;
  final CopyJobStats? stats;
  final DateTime? createdAt;
  final bool isFollowChild;

  bool get isFullBackup => scopeWire == 'media_full_backup';

  factory CopyJobListItem.fromJson(Map<String, dynamic> json) {
    final rawStats = json['stats'] ?? json['progress'];
    return CopyJobListItem(
      copyJobId: ProtocolValidation.requiredId(json, 'copy_job_id'),
      state: CopyJobState.fromWire(json['state']?.toString()),
      scopeWire: _string(json, 'scope'),
      stats: rawStats is Map ? CopyJobStats.fromJson(Map<String, dynamic>.from(rawStats)) : null,
      createdAt: ProtocolValidation.optionalDateTime(json, 'created_at'),
      isFollowChild: json['origin'] == 'smart_follow' || _string(json, 'parent_session_id') != null,
    );
  }
}

/// 计划结论独立于执行 state；缺失或未来状态不能推断为将复制。
enum CopyPlanState {
  copy,
  skipConflict,
  notApplicable,
  blocked,
  unknown;

  static CopyPlanState fromWire(Object? value) => switch (value) {
    'copy' => copy,
    'skip_conflict' => skipConflict,
    'not_applicable' => notApplicable,
    'blocked' => blocked,
    _ => unknown,
  };

  String get label => switch (this) {
    copy => '将复制',
    skipConflict => '将跳过',
    notApplicable => '不适用',
    blocked => '已阻止',
    unknown => '计划未确认',
  };
}

/// 文件项（§10.2）。任务详情失败项与预检明细复用同一模型。
class CopyJobItem {
  const CopyJobItem({
    required this.copyItemId,
    this.assetId,
    this.sourceMediaId,
    this.sourceRelativePath,
    this.sourceSize,
    this.sourceMtimeNs,
    this.targetRelativeDirectory,
    this.targetFilename,
    this.state = CopyItemState.pending,
    this.planState = CopyPlanState.unknown,
    this.planMetadataValid = true,
    this.conflictDecision,
    this.errorCode,
    this.errorMessage,
  });

  /// copy_item_id | item_id | id 三键容错（未冻结）。
  final String copyItemId;
  final String? assetId;
  final String? sourceMediaId;
  final String? sourceRelativePath;
  final int? sourceSize;
  final int? sourceMtimeNs;
  final String? targetRelativeDirectory;
  final String? targetFilename;
  final CopyItemState state;
  final CopyPlanState planState;

  /// Strict validation for preflight only; task history remains tolerant.
  final bool planMetadataValid;

  /// 预检明细：skip / overwrite / keep_both；任务项可能缺失。
  final String? conflictDecision;

  /// 失败原因错误码（§15 COPY_* 等，未冻结，容错解析）。
  /// 兼容 error_code | failure_reason；缺失时 UI 用通用文案。
  final String? errorCode;

  /// 后端给的人类可读失败说明（可能是空/内部细节，UI 侧再判断可用性）。
  final String? errorMessage;

  /// UI 失败文案：优先后端可用 message，否则按错误码映射，
  /// 都没有时回退通用文案（不硬编码任何一种失败语义）。
  ///
  /// v10 问题 1：后端内部英文异常（如 `expected exactly one present
  /// device...`）不得直接透出。只有含中文的人类可读文案才视为可用，
  /// 纯英文/ASCII 诊断一律降级为本文件的错误码映射。
  String get failureText {
    final raw = errorMessage?.trim();
    final usable = raw != null && raw.isNotEmpty && RegExp(r'[\u4e00-\u9fff]').hasMatch(raw) && !raw.contains(RegExp(r'[/\\]')) && !raw.contains('Exception') && !raw.contains('http://') && !raw.contains('https://');
    if (usable) return raw;
    final code = errorCode;
    if (code == null || code.isEmpty) return '复制失败，可重试失败项。';
    return switch (code) {
      'COPY_HASH_MISMATCH' => '副本校验不一致，可重试失败项。',
      'COPY_IO_ERROR' => '读写文件失败，请检查设备后重试失败项。',
      'COPY_DEVICE_REMOVED' => '复制期间设备被拔出，请插回原设备后恢复任务。',
      'COPY_TARGET_NOT_PRESENT' => '目标 U 盘已断开，请插回原目标盘。',
      'COPY_SOURCE_NOT_PRESENT' => '源相机卡已断开，请插回原相机卡。',
      'COPY_STORAGE_UNAVAILABLE' => '正在恢复存储设备，原任务已保留。',
      'COPY_INSUFFICIENT_SPACE' => '目标设备空间不足，请更换目标盘后重试失败项。',
      'COPY_SOURCE_CHANGED' => '源文件在复制期间变化，请重新预检后重试。',
      'COPY_METADATA_WRITE_FAILED' => '审阅信息写入失败，原片副本不受影响，可重试失败项。',
      _ => '复制失败（$code），可重试失败项。',
    };
  }

  String? get targetPath {
    final dir = targetRelativeDirectory?.trim();
    final file = targetFilename?.trim();
    if (dir == null || dir.isEmpty) return (file == null || file.isEmpty) ? null : file;
    if (file == null || file.isEmpty) return dir;
    return '$dir/$file';
  }

  factory CopyJobItem.fromJson(Map<String, dynamic> json) {
    final rawId = _string(json, 'copy_item_id') ?? _string(json, 'preview_item_id') ?? _string(json, 'item_id') ?? _string(json, 'id');
    if (rawId == null || rawId.isEmpty) {
      throw const ProtocolCompatibilityException('copy_item_id', '不能为空');
    }
    return CopyJobItem(
      copyItemId: rawId,
      assetId: _string(json, 'asset_id'),
      sourceMediaId: _string(json, 'source_media_id'),
      sourceRelativePath: _string(json, 'source_relative_path'),
      sourceSize: _int(json, 'source_size'),
      sourceMtimeNs: _int(json, 'source_mtime_ns'),
      targetRelativeDirectory: _string(json, 'target_relative_directory'),
      targetFilename: _string(json, 'target_filename'),
      state: CopyItemState.fromWire(json['state']?.toString()),
      planState: CopyPlanState.fromWire(json['plan_state']),
      planMetadataValid:
          json['source_size'] is int &&
          json['source_relative_path'] is String &&
          (json['source_mtime_ns'] == null || json['source_mtime_ns'] is int) &&
          ['asset_id', 'source_media_id', 'target_relative_directory', 'target_filename', 'conflict_decision'].every((key) => json[key] == null || json[key] is String),
      conflictDecision: _string(json, 'conflict_decision'),
      errorCode: _string(json, 'error_code') ?? _string(json, 'failure_reason'),
      errorMessage: _string(json, 'error_message') ?? _string(json, 'failure_message'),
    );
  }

  CopyJobItem copyWith({CopyItemState? state}) => CopyJobItem(
    copyItemId: copyItemId,
    assetId: assetId,
    sourceMediaId: sourceMediaId,
    sourceRelativePath: sourceRelativePath,
    sourceSize: sourceSize,
    sourceMtimeNs: sourceMtimeNs,
    targetRelativeDirectory: targetRelativeDirectory,
    targetFilename: targetFilename,
    state: state ?? this.state,
    planState: planState,
    planMetadataValid: planMetadataValid,
    conflictDecision: conflictDecision,
    errorCode: errorCode,
    errorMessage: errorMessage,
  );
}

/// 分页容器基形：{items, has_more, next_cursor}。
/// next_cursor 兼容 int/String；has_more 缺失时以 next_cursor 是否存在推断。
class _PageFields {
  const _PageFields({required this.hasMore, this.nextCursor});

  final bool hasMore;
  final String? nextCursor;

  factory _PageFields.fromJson(Map<String, dynamic> json) {
    final cursor = _string(json, 'next_cursor') ?? _string(json, 'next_after_seq');
    final rawHasMore = json['has_more'];
    final hasMore = rawHasMore is bool ? rawHasMore : cursor != null;
    return _PageFields(hasMore: hasMore, nextCursor: cursor);
  }
}

/// 文件明细分页。
class CopyJobItemPage {
  const CopyJobItemPage({required this.items, required this.hasMore, this.nextCursor, this.protocolComplete = true});

  final List<CopyJobItem> items;
  final bool hasMore;
  final String? nextCursor;
  final bool protocolComplete;

  factory CopyJobItemPage.fromJson(Map<String, dynamic> json) {
    final page = _PageFields.fromJson(json);
    final rawItems = json['items'];
    return CopyJobItemPage(
      protocolComplete: json['has_more'] is bool && rawItems is List && rawItems.every((item) => item is Map),
      items: rawItems is List ? rawItems.whereType<Map>().map((item) => CopyJobItem.fromJson(Map<String, dynamic>.from(item))).toList(growable: false) : const [],
      hasMore: page.hasMore,
      nextCursor: page.nextCursor,
    );
  }
}

/// 任务列表分页。
class CopyJobPage {
  const CopyJobPage({required this.items, required this.hasMore, this.nextCursor, this.activeFilterSupported = true});

  final List<CopyJobListItem> items;
  final bool hasMore;
  final String? nextCursor;

  /// 旧版盒子没有 `copy-jobs?state=active`，只能读最近一页；调用方要明确提示，
  /// 不能把「没找到」当成「没有在跑的任务」。
  final bool activeFilterSupported;

  factory CopyJobPage.fromJson(Map<String, dynamic> json) {
    final page = _PageFields.fromJson(json);
    final rawItems = json['items'];
    return CopyJobPage(
      items: rawItems is List
          ? rawItems
                .whereType<Map>()
                .map(
                  (item) => CopyJobListItem.fromJson(Map<String, dynamic>.from(item)),
                )
                .toList(growable: false)
          : const [],
      hasMore: page.hasMore,
      nextCursor: page.nextCursor,
    );
  }
}

/// 任务事件（§13.5 events）。seq 兼容 seq | event_seq。
class CopyJobEvent {
  const CopyJobEvent({
    required this.seq,
    this.type,
    this.message,
    this.createdAt,
    this.payload = const {},
  });

  final int? seq;
  final String? type;
  final String? message;
  final DateTime? createdAt;
  final Map<String, dynamic> payload;

  factory CopyJobEvent.fromJson(Map<String, dynamic> json) => CopyJobEvent(
    seq: _int(json, 'seq') ?? _int(json, 'event_seq'),
    type: _string(json, 'type') ?? _string(json, 'event_type'),
    message: _string(json, 'message') ?? _string(json, 'event_type'),
    createdAt: ProtocolValidation.optionalDateTime(json, 'created_at'),
    payload: json['payload'] is Map ? Map<String, dynamic>.unmodifiable(Map<String, dynamic>.from(json['payload'] as Map)) : const {},
  );
}

/// 事件分页。
class CopyJobEventPage {
  const CopyJobEventPage({required this.events, required this.hasMore, this.nextCursor});

  final List<CopyJobEvent> events;
  final bool hasMore;
  final String? nextCursor;

  factory CopyJobEventPage.fromJson(Map<String, dynamic> json) {
    final page = _PageFields.fromJson(json);
    // Mixed-version boxes historically called this list `items`.
    final rawEvents = json['events'] ?? json['items'];
    return CopyJobEventPage(
      events: rawEvents is List
          ? rawEvents
                .whereType<Map>()
                .map(
                  (event) => CopyJobEvent.fromJson(Map<String, dynamic>.from(event)),
                )
                .toList(growable: false)
          : const [],
      hasMore: page.hasMore,
      nextCursor: page.nextCursor,
    );
  }
}

/// 任务结果报告（迁移对照 §3.6，字段全 optional）。
class CopyReport {
  const CopyReport({
    this.copyJobId,
    this.selectionId,
    this.reviewSnapshotId,
    this.logicalPhotoCount,
    this.actualFileCount,
    this.copiedFiles,
    this.failedFiles,
    this.skippedFiles,
    this.notApplicableFiles,
    this.rawCount,
    this.jpegCount,
    this.videoCount,
    this.companionCount,
    this.totalBytes,
    this.copiedBytes,
    this.elapsedSeconds,
    this.bytesPerSecond,
    this.xmpCount,
    this.csvStatus,
    this.embedSuccessCount,
    this.embedDegradedCount,
    this.exportFailedCount,
    this.sourceDevice,
    this.targetDevice,
    this.generatedAt,
    this.skippedDuplicateCount,
    this.targetDeviceLabel,
    this.targetFolderPath,
    this.estimatedCopyBytes,
  });

  final String? copyJobId;
  final String? selectionId;
  final String? reviewSnapshotId;
  final int? logicalPhotoCount;
  final int? actualFileCount;
  final int? copiedFiles;
  final int? failedFiles;
  final int? skippedFiles;
  final int? notApplicableFiles;
  final int? rawCount;
  final int? jpegCount;
  final int? videoCount;
  final int? companionCount;
  final int? totalBytes;
  final int? copiedBytes;
  final num? elapsedSeconds;
  final num? bytesPerSecond;
  final int? xmpCount;

  /// csv 导出状态 wire 值（success/failed/...，未冻结）。
  final String? csvStatus;
  final int? embedSuccessCount;
  final int? embedDegradedCount;
  final int? exportFailedCount;
  final CopyJobDeviceSnapshot? sourceDevice;
  final CopyJobDeviceSnapshot? targetDevice;
  final DateTime? generatedAt;
  final int? skippedDuplicateCount;
  final String? targetDeviceLabel;
  final String? targetFolderPath;
  final int? estimatedCopyBytes;

  /// “部分成功不得显示成成功”：有失败文件、CSV 导出失败或嵌入降级
  /// 都按部分完成渲染。
  bool get isPartialSuccess => (failedFiles ?? 0) > 0 || csvStatus == 'failed' || (embedDegradedCount ?? 0) > 0 || (exportFailedCount ?? 0) > 0;

  factory CopyReport.fromJson(Map<String, dynamic> json) {
    return CopyReport(
      copyJobId: _string(json, 'copy_job_id'),
      selectionId: _string(json, 'selection_id'),
      reviewSnapshotId: _string(json, 'review_snapshot_id'),
      logicalPhotoCount: _nonNegativeCount(json['logical_photo_count']),
      actualFileCount: _nonNegativeCount(json['actual_file_count']),
      copiedFiles: _nonNegativeCount(json['copied_files']),
      failedFiles: _nonNegativeCount(json['failed_files']),
      skippedFiles: _nonNegativeCount(json['skipped_files']),
      skippedDuplicateCount: _nonNegativeCount(json['skipped_duplicate_count']),
      targetDeviceLabel: _string(json, 'target_device_label'),
      targetFolderPath: _relativeReportFolder(json['target_folder_path']),
      estimatedCopyBytes: _nonNegativeCount(json['estimated_copy_bytes']),
      notApplicableFiles: _nonNegativeCount(json['not_applicable_files']),
      rawCount: _nonNegativeCount(json['raw_count']),
      jpegCount: _nonNegativeCount(json['jpeg_count']),
      videoCount: _nonNegativeCount(json['video_count']),
      companionCount: _nonNegativeCount(json['companion_count']),
      totalBytes: _nonNegativeCount(json['total_bytes']),
      copiedBytes: _nonNegativeCount(json['copied_bytes']),
      elapsedSeconds: _timingNumber(json, 'elapsed_seconds'),
      bytesPerSecond: _timingNumber(json, 'bytes_per_second'),
      xmpCount: _nonNegativeCount(json['xmp_count']),
      csvStatus: _string(json, 'csv_status'),
      embedSuccessCount: _nonNegativeCount(json['embed_success_count']),
      embedDegradedCount: _nonNegativeCount(json['embed_degraded_count']),
      exportFailedCount: _nonNegativeCount(json['export_failed_count']),
      sourceDevice: _jobDeviceSnapshot(json, 'source'),
      targetDevice: _jobDeviceSnapshot(json, 'target'),
      generatedAt: ProtocolValidation.optionalDateTime(json, 'generated_at'),
    );
  }
}

String? _relativeReportFolder(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  final path = raw.replaceAll(r'\', '/');
  if (path.contains(':') ||
      path.split('/').any((part) => part.isEmpty || part == '.' || part == '..')) {
    return null;
  }
  return path;
}

/// Target summary for dashboard polling. Unavailable capacity stays null.
class DefaultTargetStorage {
  const DefaultTargetStorage({
    required this.mediaId,
    required this.label,
    required this.online,
    this.availableBytes,
  });

  final String mediaId;
  final String label;
  final bool online;
  final int? availableBytes;

  factory DefaultTargetStorage.fromJson(Map<String, dynamic> json) {
    final online = json['online'];
    if (online is! bool) {
      throw const ProtocolCompatibilityException('online', '必须是布尔值');
    }
    return DefaultTargetStorage(
      mediaId: ProtocolValidation.requiredId(json, 'media_id'),
      label: ProtocolValidation.requiredId(json, 'label'),
      online: online,
      availableBytes: ProtocolValidation.optionalNonNegativeInt(
        json, 'available_bytes',
      ),
    );
  }
}

/// The earlier of the two removal holds determines how long the prompt is valid.
class CopySafeRemoval {
  const CopySafeRemoval._({required this.keepUntil});

  final DateTime? keepUntil;
  bool get safeToRemove => keepUntil?.isAfter(DateTime.now()) ?? true;

  factory CopySafeRemoval.fromJson(
    Map<String, dynamic> json, {
    required String expectedCopyJobId,
  }) {
    const invalid = ProtocolCompatibilityException(
      'safe_to_remove',
      '尚未确认相机卡和硬盘均可拔下',
    );
    final devices = json['devices'];
    if (json['copy_job_id'] != expectedCopyJobId ||
        json['safe_to_remove'] != true ||
        devices is! Map<String, dynamic>) {
      throw invalid;
    }
    DateTime? firstExpiry;
    final now = DateTime.now();
    for (final role in ['source', 'target']) {
      final device = devices[role];
      if (device is! Map<String, dynamic> || device['safe_to_remove'] != true) {
        throw invalid;
      }
      ProtocolValidation.requiredId(device, 'media_id');
      final expiry = ProtocolValidation.optionalDateTime(device, 'keep_until');
      if (device['state'] == 'already_absent' && expiry == null) continue;
      if (device['state'] != 'unmounted' || expiry == null || !expiry.isAfter(now)) {
        throw invalid;
      }
      if (firstExpiry == null || expiry.isBefore(firstExpiry)) firstExpiry = expiry;
    }
    return CopySafeRemoval._(keepUntil: firstExpiry);
  }
}

/// 安全移除结果（§13.6/§4.5）。safe_to_remove 缺失按 false（保守）。
class SafeRemoveResult {
  const SafeRemoveResult({
    required this.safeToRemove,
    this.reason,
    this.keepUntil,
  });

  final bool safeToRemove;
  final String? reason;
  final DateTime? keepUntil;

  factory SafeRemoveResult.fromJson(Map<String, dynamic> json) => SafeRemoveResult(
    safeToRemove: _bool(json, 'safe_to_remove', fallback: false),
    reason: _string(json, 'reason'),
    keepUntil: ProtocolValidation.optionalDateTime(json, 'keep_until'),
  );
}

/// 设备列表响应：行仍走严格 `StorageDeviceSummary.fromJson`；
/// 顶层推荐目标键容错 last_successful_target_media_id |
/// recommended_target_media_id（覆盖审计 P1-3）。
class CopyDeviceList {
  const CopyDeviceList({required this.devices, this.recommendedTargetMediaId});

  final List<StorageDeviceSummary> devices;
  final String? recommendedTargetMediaId;

  factory CopyDeviceList.fromJson(Map<String, dynamic> json) {
    final rawDevices = json['devices'];
    final recommended = _string(json, 'last_successful_target_media_id') ?? _string(json, 'recommended_target_media_id');
    return CopyDeviceList(
      devices: rawDevices is List
          ? rawDevices
                .whereType<Map>()
                .map(
                  (device) => StorageDeviceSummary.fromJson(
                    Map<String, dynamic>.from(device),
                  ),
                )
                .toList(growable: false)
          : const [],
      recommendedTargetMediaId: recommended,
    );
  }
}

// ---- 容错解析 helpers：非法值一律回退默认，不抛异常 ----

String? _string(Map<String, dynamic> json, String key) {
  final raw = json[key];
  if (raw == null) return null;
  final value = raw.toString().trim();
  return value.isEmpty ? null : value;
}

int? _int(Map<String, dynamic> json, String key) {
  final raw = json[key];
  if (raw is num && raw.isFinite) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

bool _bool(Map<String, dynamic> json, String key, {required bool fallback}) {
  final raw = json[key];
  if (raw is bool) return raw;
  if (raw is String) return raw.trim() == 'true';
  return fallback;
}

double? _progressPercent(Object? raw) {
  if (raw is! num || !raw.isFinite || raw < 0 || raw > 100) return null;
  // 0..1 视为比例，>1 视为百分数（契约未冻结，两形态都接受）。
  if (raw <= 1) return raw.toDouble();
  return (raw / 100).toDouble();
}

num? _nonNegativeNumber(Object? raw) {
  final value = raw is num
      ? raw
      : raw is String
      ? num.tryParse(raw.trim())
      : null;
  return value != null && value.isFinite && value >= 0 ? value : null;
}

num? _timingNumber(Map<String, dynamic> json, String key) {
  final timing = json['timing'];
  return _nonNegativeNumber(json[key]) ?? (timing is Map ? _nonNegativeNumber(timing[key]) : null);
}

bool _usableDeviceName(String? value, String? mediaId) => value != null && value.isNotEmpty && value != mediaId && !RegExp(r'^(media_|/dev/|/mnt/|/media/|[0-9a-fA-F]{8}-[0-9a-fA-F-]{27,})').hasMatch(value);

int? _nonNegativeCount(Object? raw) {
  final number = _nonNegativeNumber(raw);
  return number != null && number == number.roundToDouble() ? number.toInt() : null;
}

CopyJobDeviceSnapshot? _jobDeviceSnapshot(Map<String, dynamic> json, String role) {
  final raw = json['${role}_device'];
  final fields = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  fields['media_id'] ??= json['${role}_media_id'];
  return fields.isEmpty || fields.values.every((value) => value == null) ? null : CopyJobDeviceSnapshot.fromJson(fields);
}
