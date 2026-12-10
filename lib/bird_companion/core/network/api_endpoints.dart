abstract final class ApiEndpoints {
  /// Machine-readable API and DTO baseline. This metadata does not change
  /// runtime routing; new endpoints are added only in their implementation
  /// batch after the contract is accepted.
  static const contractVersion = 'birdbox-v1@1.0.0';

  static const health = '/health';
  // rc4 provisioning extension. Compose it separately so the immutable
  // birdbox-v1@1.0.0 endpoint inventory remains exactly frozen.
  static const apiV1Prefix = '/api/v1';
  static const recognitionCapabilities = '$apiV1Prefix/recognition-capabilities';
  // App-confirmed multibird-v1 extension. Kept outside immutable birdbox-v1.
  static String multiBirdRecognition(String fileId) => '$apiV1Prefix/files/${Uri.encodeComponent(fileId)}/bird-recognition';
  static const importAnalysisStatusTemplate = '$apiV1Prefix/projects/{project_id}/import-analysis';
  static String importAnalysisStatus(String projectId) => '$apiV1Prefix/projects/${Uri.encodeComponent(projectId)}/import-analysis';
  static String recognitionEvents(String jobId) => '$apiV1Prefix/jobs/${Uri.encodeComponent(jobId)}/recognition-events';
  static String startSmartFollow(String jobId) => '$apiV1Prefix/jobs/$jobId/smart-follow-sessions';
  static String smartFollowSession(String sessionId) => '$apiV1Prefix/smart-follow-sessions/$sessionId';
  static String smartFollowCopyJobs(String sessionId) => '${smartFollowSession(sessionId)}/copy-jobs';
  static String smartFollowActions(String sessionId) => '${smartFollowSession(sessionId)}/actions';
  static String smartFollowEvents(String sessionId) => '${smartFollowSession(sessionId)}/events';
  static String copyMetadataRoot(String copyJobId) => '$apiV1Prefix/copy-jobs/${Uri.encodeComponent(copyJobId)}';
  static String metadataUpdate(String id) => '$apiV1Prefix/smart-follow-metadata-updates/${Uri.encodeComponent(id)}';
  static String metadataPreview(String id) => '$apiV1Prefix/metadata-update-previews/${Uri.encodeComponent(id)}';
  // SmartFollow 信息统一更新（联合开发任务书 §6.8）。与上面四项同在
  // /api/v1 下，同样不进上方冻结的 birdbox-v1@1.0.0 清单。
  static String smartFollowMetadataAvailability(String sessionId) => '${smartFollowSession(sessionId)}/metadata-update-availability';
  static String smartFollowMetadataPreview(String sessionId) => '${smartFollowSession(sessionId)}/metadata-updates/preview';
  static String smartFollowMetadataUpdates(String sessionId) => '${smartFollowSession(sessionId)}/metadata-updates';
  static const smartFollowMetadataPreviewDetail = '$apiV1Prefix/smart-follow-metadata-previews/{previewId}';
  static const smartFollowMetadataUpdateDetail = '$apiV1Prefix/smart-follow-metadata-updates/{updateId}';
  static final mediaPathPattern = RegExp('^${RegExp.escape(apiV1Prefix)}/files/[^/]+/(thumbnail|preview)\$');
  static const pairing = '$apiV1Prefix/pairing';
  static const deviceStatus = '/api/v1/device/status';
  static const devicePair = '/api/v1/device/pair';
  static const taskControl = '/api/v1/jobs/{jobId}/actions';
  static const events = '/api/v1/events';
  static const currentCardScan = '/api/v1/storage/cards/current/scan';
  static const currentCardRescan = '/api/v1/storage/cards/current/rescan';
  static const batches = '/api/v1/projects';
  static const projectImports = '/api/v1/projects/{projectId}/imports';
  static const projectAnalysisJobs = '/api/v1/projects/{projectId}/analysis-jobs';
  static const currentBatch = '/api/v1/projects/current';
  static const batchResume = '/api/v1/projects/{batchId}/resume';
  static const photos = '/api/v1/projects/{batchId}/files';
  static const batchPhotoOperation = '/api/v1/projects/{batchId}/files/actions';
  static const groups = '/api/v1/projects/{batchId}/groups';
  static const scenes = '/api/v1/projects/{batchId}/scenes';
  static const speciesSearch = '/api/v1/species';
  static const photoDetail = '/api/v1/files/{fileId}';
  static const photoDecision = '/api/v1/files/{fileId}/decision';
  static const photoHistory = '/api/v1/files/{fileId}/history';
  // 过渡期保留（birdbox-v1 冻结契约仍含此二端点）；新 App 不再调用，
  // 由 birdbox-copy-v1 接口取代（迁移对照文档 §4.1）。
  static const legacyCopyEstimate = '/api/v1/projects/{batchId}/copy/estimate';
  static const legacyCopyCreate = '/api/v1/projects/{batchId}/copy';
  static const jobs = '/api/v1/jobs';
  static const jobDetail = '/api/v1/jobs/{jobId}';
  static const jobFailures = '/api/v1/jobs/{jobId}/failures';
  static const jobReport = '/api/v1/jobs/{jobId}/report';
  static const jobDelete = '/api/v1/jobs/{jobId}';
  static const logExport = '/api/v1/logs/export';
  // birdbox-copy-v1 copy/backup extension (v1.0-rc3). Compose it separately so the immutable birdbox-v1@1.0.0
  // endpoint inventory remains exactly frozen.
  static const storageDevices = '$apiV1Prefix/storage/devices';
  static const storageDefaultTarget = '$apiV1Prefix/storage/default-target';
  static const storageSource = '$apiV1Prefix/storage/source';
  static const copyCapabilities = '$apiV1Prefix/copy-capabilities';
  static const copyPreferences = '$apiV1Prefix/copy-preferences';
  static const copyScopeOptions = '$apiV1Prefix/copy-scope-options';
  static const batchCopyAssets = '$apiV1Prefix/batches/{batchId}/copy-assets';
  static const storageDeviceAlias = '$apiV1Prefix/storage/devices/{mediaId}/alias';
  static const storageDeviceSafeRemove = '$apiV1Prefix/storage/devices/{mediaId}/safe-remove';
  static const copySelections = '$apiV1Prefix/batches/{batchId}/copy-selections';
  static const copySelectionSessions = '$apiV1Prefix/batches/{batchId}/copy-selection-sessions';
  static const copySelectionSessionChunks = '$apiV1Prefix/copy-selection-sessions/{sessionId}/chunks';
  static const copySelectionSessionSeal = '$apiV1Prefix/copy-selection-sessions/{sessionId}/seal';
  static const copySelectionDetail = '$apiV1Prefix/copy-selections/{selectionId}';
  static const copyJobPreview = '$apiV1Prefix/copy-jobs/preview';
  static const copyPreviewDetail = '$apiV1Prefix/copy-previews/{previewId}';
  static const copyJobs = '$apiV1Prefix/copy-jobs';
  static const copyJobDetail = '$apiV1Prefix/copy-jobs/{copyJobId}';
  static const copyJobSafeRemove = '$copyJobDetail/safe-remove';
  static const copyJobItems = '$apiV1Prefix/copy-jobs/{copyJobId}/items';
  static const copyJobEvents = '$apiV1Prefix/copy-jobs/{copyJobId}/events';
  static const copyJobReport = '$apiV1Prefix/copy-jobs/{copyJobId}/report';
  static const copyJobAction = '$apiV1Prefix/copy-jobs/{copyJobId}/actions/{action}';
  static const copyPreviewItems = '$apiV1Prefix/copy-previews/{previewId}/items';
  // 2026-12-03 反馈契约的能力探测；用 apiV1Prefix 组合，不进入冻结的
  // birdbox-v1@1.0.0 端点清单。
  static const feedbackCapabilities = '$apiV1Prefix/feedback-capabilities';
  static String multiBirdDecision(String fileId, String subjectId) => '${multiBirdRecognition(fileId)}/subjects/${Uri.encodeComponent(subjectId)}/decision';
  static String multiBirdHistory(String fileId) => '${multiBirdRecognition(fileId)}/history';
  static String multiBirdSummaries(String projectId) => '$apiV1Prefix/projects/${Uri.encodeComponent(projectId)}/bird-recognition-summaries/query';
}
