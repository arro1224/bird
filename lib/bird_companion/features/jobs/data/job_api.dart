import 'dart:async';
import 'package:aves/bird_companion/core/storage/diagnostic_storage.dart';
import 'package:aves/bird_companion/core/models/job_models.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/network/api_endpoints.dart';
import 'package:aves/bird_companion/features/jobs/domain/job_failure.dart';
import 'package:aves/bird_companion/features/jobs/domain/job_create_requests.dart';
import 'package:aves/bird_companion/features/jobs/domain/job_report.dart';
import 'package:aves/bird_companion/features/jobs/domain/job_page.dart';
import 'package:aves/bird_companion/features/jobs/data/job_read_diagnostics.dart';
import 'package:aves/bird_companion/features/jobs/domain/import_analysis_models.dart';

class JobApi {
  JobApi(this._c, {this.diagnostics, this.controlStorage, this.currentDeviceId});
  final ApiClient _c;
  final JobReadDiagnostics? diagnostics;
  final DiagnosticStorage? controlStorage;
  final String? Function()? currentDeviceId;
  int? _roundGeneration;
  Future<bool>? _roundCapability;
  final _roundReads = <(String, int?), Future<RoundCancellationState>>{};
  final _roundFinished = <(String, int?)>{};
  final _cancelIntents = <String, Map<String, dynamic>>{};
  final _cancelActions = <String, Future<BirdJobStatus>>{};
  Future<void> _cancelWrites = Future<void>.value();

  bool cancellationPending(String jobId) {
    try {
      return _cancelIntent(jobId) != null;
    } catch (_) {
      return true;
    }
  }

  void _checkGeneration(int generation) {
    if (generation != _c.sessionGeneration) throw const ApiException(message: 'Device session changed while reading the job', code: 'JOB_SESSION_CHANGED', retryable: true);
  }

  String get _controlScope {
    final device = currentDeviceId?.call();
    if (controlStorage != null && (device == null || device.isEmpty)) throw StateError('The original device is not connected');
    return device ?? _c.baseUri?.authority ?? 'unconfigured';
  }

  String _intentSlot(String id) => 'job-cancel:v1:$_controlScope:${Uri.encodeComponent(id)}';
  Map<String, dynamic>? _cancelIntent(String id) {
    if (controlStorage != null && currentDeviceId?.call() == null) return null;
    final slot = _intentSlot(id);
    final raw = _cancelIntents[slot] ?? controlStorage?.read<Map>(slot);
    if (raw == null) return null;
    if (raw['job_id'] != id || raw['version'] is! int || (raw['version'] as int) < 0 || raw['key'] is! String || (raw['key'] as String).length < 8) {
      throw const ProtocolCompatibilityException('cancel_intent', 'Original cancellation intent is invalid');
    }
    return Map<String, dynamic>.from(raw);
  }

  Future<void> _writeIntent(String slot, Map<String, dynamic>? value, {String? expectedKey}) {
    final write = _cancelWrites.catchError((Object _) {}).then((_) async {
      if (value == null) {
        final current = controlStorage?.read<Map>(slot) ?? _cancelIntents[slot];
        if (expectedKey != null && current?['key'] != expectedKey) return;
        await controlStorage?.remove(slot);
        _cancelIntents.remove(slot);
      } else {
        await controlStorage?.write(slot, value);
        _cancelIntents[slot] = value;
      }
    });
    _cancelWrites = write;
    return write;
  }

  Future<BirdJobStatus> _withRoundStatus(BirdJobStatus job, {int? expectedGeneration}) async {
    final generation = expectedGeneration ?? _c.sessionGeneration;
    _checkGeneration(generation);
    if (_roundGeneration != generation) {
      _roundGeneration = generation;
      _roundCapability = null;
      _roundReads.clear();
      _roundFinished.clear();
    }
    var result = job;
    if (job.type == BirdJobType.analysis && job.state == BirdJobState.cancelled) {
      final key = (job.id, job.version);
      Future<RoundCancellationState>? read;
      try {
        final status = _roundFinished.contains(key) ? RoundCancellationState.confirmed : await (read = _roundReads.putIfAbsent(key, () => _readRoundStatus(job.id, generation)));
        _checkGeneration(generation);
        if (status == RoundCancellationState.confirmed) _roundFinished.add(key);
        result = BirdJobStatus.fromJson({
          ...job.toJson(),
          'pending_cancellation': status != RoundCancellationState.confirmed,
          'round_stopping': status == RoundCancellationState.stopping,
          'round_cancellation_state': status.name,
          if (status != RoundCancellationState.confirmed) 'available_actions': const <String>[],
        });
      } finally {
        if (read != null && identical(_roundReads[key], read)) _roundReads.removeWhere((entry, _) => entry == key);
      }
    }
    _checkGeneration(generation);
    final intent = _cancelIntent(job.id);
    if (intent != null) {
      if (result.isTerminal && !result.pendingCancellation && result.version != null && result.version! >= (intent['version'] as int)) {
        await _writeIntent(_intentSlot(job.id), null, expectedKey: intent['key'] as String);
      } else if (!result.pendingCancellation) {
        result = BirdJobStatus.fromJson({
          ...result.toJson(),
          'pending_cancellation': true,
          if (result.type == BirdJobType.analysis && result.state == BirdJobState.cancelled) 'round_cancellation_state': RoundCancellationState.unconfirmed.name,
        });
      }
    }
    _checkGeneration(generation);
    return result;
  }

  Future<bool> _supportsRoundStatus() async {
    try {
      final data = await _c.get(ApiEndpoints.feedbackCapabilities);
      if (data['round_cancellation'] == false) return false;
      if (data['contract_version'] != 'feedback-20261203-v1' || data['round_cancellation'] != true) throw const ProtocolCompatibilityException('feedback-capabilities', 'Unsupported cancellation capability contract');
      return true;
    } on ApiException catch (error) {
      if (error.statusCode != 404) rethrow;
      return false;
    }
  }

  Future<RoundCancellationState> _readRoundStatus(String jobId, int generation) async {
    final capability = _roundCapability ??= _supportsRoundStatus();
    try {
      final supported = await capability;
      _checkGeneration(generation);
      if (!supported) return RoundCancellationState.unsupported;
    } catch (_) {
      _checkGeneration(generation);
      if (identical(_roundCapability, capability)) _roundCapability = null;
      return RoundCancellationState.unconfirmed;
    }
    try {
      final path = ApiEndpoints.jobDetail.replaceFirst('{jobId}', Uri.encodeComponent(jobId));
      final data = await _c.get('$path/round-cancellation');
      _checkGeneration(generation);
      if (data.isEmpty) return RoundCancellationState.noRecord;
      if (data['analysis_job_id'] != jobId || data['contract_version'] != 'round-cancellation-v1') return RoundCancellationState.unconfirmed;
      if (data['state'] == 'stopping') return RoundCancellationState.stopping;
      bool emptyIds(String field) => data[field] is List && (data[field] as List).isEmpty;
      if (data['state'] == 'cancelled' &&
          data['safe_boundary_required'] == true &&
          data['in_flight_follow_files'] is int &&
          data['in_flight_follow_files'] == 0 &&
          emptyIds('pending_worker_job_ids') &&
          emptyIds('pending_follow_session_ids') &&
          emptyIds('pending_copy_job_ids')) {
        return RoundCancellationState.confirmed;
      }
      return RoundCancellationState.unconfirmed;
    } catch (error) {
      _checkGeneration(generation);
      if (error is ApiException && error.statusCode == 404) {
        _roundCapability = Future<bool>.value(false);
        return RoundCancellationState.unsupported;
      }
      // Persisted job state alone is not proof of a safe write boundary.
      return RoundCancellationState.unconfirmed;
    }
  }

  Future<JobPage> page({
    String? cursor,
    int pageSize = 50,
    String? state,
    String? type,
  }) async {
    _validatePageSize(pageSize);
    final generation = _c.sessionGeneration;
    final d = await _c.get(
      ApiEndpoints.jobs,
      queryParameters: {
        'page_size': pageSize,
        if (cursor?.isNotEmpty == true) 'cursor': cursor,
        if (state?.isNotEmpty == true) 'state': state,
        if (type?.isNotEmpty == true) 'type': type,
      },
    );
    _checkGeneration(generation);
    final items = (d['items'] as List? ?? const []).whereType<Map>().map((x) => BirdJobStatus.fromJson(Map<String, dynamic>.from(x))).toList(growable: false);
    final checked = <BirdJobStatus>[];
    for (var start = 0; start < items.length; start += 6) {
      checked.addAll(await Future.wait(items.skip(start).take(6).map((job) => _withRoundStatus(job, expectedGeneration: generation))));
    }
    _checkGeneration(generation);
    return JobPage(
      items: checked,
      hasMore: d['has_more'] == true,
      nextCursor: _cursor(d['next_cursor']),
    );
  }

  Future<BirdJobStatus> detail(String id) async {
    _validateId(id, 'jobId');
    final generation = _c.sessionGeneration;
    Map<String, dynamic>? raw;
    Object? failure;
    try {
      raw = await _c.get(ApiEndpoints.jobDetail.replaceFirst('{jobId}', Uri.encodeComponent(id)));
      _checkGeneration(generation);
      final job = BirdJobStatus.fromJson(raw);
      if (job.id != id) throw const ProtocolCompatibilityException('job_id', '返回的任务与请求不一致');
      return await _withRoundStatus(job, expectedGeneration: generation);
    } catch (error) {
      failure = error;
      rethrow;
    } finally {
      diagnostics?.record(id, batchId: raw?['source_project_id'], error: failure, responseReceived: raw != null);
    }
  }

  Future<BirdJobStatus> createImport(
    String projectId,
    ImportJobRequest request,
  ) => _c
      .post(
        ApiEndpoints.projectImports.replaceFirst('{projectId}', projectId),
        data: request.toJson(),
        idempotencyKey: request.idempotencyKey,
      )
      .then(BirdJobStatus.fromJson);

  Future<ImportStartResult> startImportWorkflow(String project, Map<String, dynamic> request, String key) async {
    _validateId(project, 'projectId');
    if (request['auto_analysis'] is! Map || key.isEmpty) throw ArgumentError('自动识别配置及原请求键不能为空');
    return ImportStartResult.fromEnvelope(
      await _c.postEnvelope(ApiEndpoints.projectImports.replaceFirst('{projectId}', Uri.encodeComponent(project)), data: request, idempotencyKey: key),
      projectId: project,
    );
  }

  Future<ImportStartResult> importWorkflow(String project) async {
    _validateId(project, 'projectId');
    final generation = _c.sessionGeneration;
    final result = ImportStartResult.fromSnapshot(await _c.get(ApiEndpoints.importAnalysisStatus(project)), projectId: project);
    _checkGeneration(generation);
    return ImportStartResult(
      workflow: result.workflow,
      importJob: result.importJob,
      analysisJob: await _withRoundStatus(result.analysisJob, expectedGeneration: generation),
    );
  }

  Future<BirdJobStatus> controlWorkflowJob(String id, String action, int version, String key) async {
    _validateId(id, 'jobId');
    if (!jobControlActions.contains(action) || version < 0 || key.isEmpty) throw ArgumentError('无效任务动作');
    final generation = _c.sessionGeneration;
    final job = BirdJobStatus.fromJson(await _c.post(ApiEndpoints.taskControl.replaceFirst('{jobId}', Uri.encodeComponent(id)), data: {'action': action, 'version': version}, idempotencyKey: key));
    _checkGeneration(generation);
    if (job.id != id) throw const ProtocolCompatibilityException('job_id', '动作返回了其他任务');
    return action == 'cancel' ? _withRoundStatus(job, expectedGeneration: generation) : job;
  }

  Future<BirdJobStatus> createAnalysis(
    String projectId,
    AnalysisJobRequest request,
  ) async {
    final normalizedProjectId = projectId.trim();
    _validateId(normalizedProjectId, 'projectId');
    final job = BirdJobStatus.fromJson(
      await _c.post(
        ApiEndpoints.projectAnalysisJobs.replaceFirst(
          '{projectId}',
          normalizedProjectId,
        ),
        data: request.toJson(),
        idempotencyKey: request.idempotencyKey,
      ),
    );
    if (job.type != BirdJobType.analysis) {
      throw const ProtocolCompatibilityException(
        'job_type',
        'analysis-jobs 必须返回分析任务',
      );
    }
    final sourceProjectId = job.sourceProjectId?.trim();
    if (sourceProjectId != null && sourceProjectId.isNotEmpty && sourceProjectId != normalizedProjectId) {
      throw const ProtocolCompatibilityException(
        'source_project_id',
        '必须与请求项目一致',
      );
    }
    return job;
  }

  Future<BirdJobStatus> control(
    String id,
    String action, {
    required int version,
  }) {
    _validateId(id, 'jobId');
    if (!jobControlActions.contains(action)) {
      throw ArgumentError.value(
        action,
        'action',
        'must match birdbox-v1',
      );
    }
    if (version < 0) {
      throw ArgumentError.value(version, 'version', 'must be non-negative');
    }
    if (action != 'cancel') return _postControl(id, action, version, null);
    final slot = _intentSlot(id);
    final existing = _cancelActions[slot];
    if (existing != null) return existing;
    final request = _cancel(id, version, slot);
    _cancelActions[slot] = request;
    return request.whenComplete(() {
      if (identical(_cancelActions[slot], request)) _cancelActions.removeWhere((entry, _) => entry == slot);
    });
  }

  Future<BirdJobStatus> _postControl(String id, String action, int version, String? key) async {
    final generation = _c.sessionGeneration;
    final job = BirdJobStatus.fromJson(await _c.post(ApiEndpoints.taskControl.replaceFirst('{jobId}', Uri.encodeComponent(id)), data: {'action': action, 'version': version}, idempotencyKey: key));
    _checkGeneration(generation);
    if (job.id != id) throw const ProtocolCompatibilityException('job_id', 'Control response belongs to another job');
    return action == 'cancel' ? _withRoundStatus(job, expectedGeneration: generation) : job;
  }

  Future<BirdJobStatus> _cancel(String id, int version, String slot) async {
    final generation = _c.sessionGeneration;
    final intent = _cancelIntent(id) ?? {'job_id': id, 'version': version, 'key': 'cancel-$id-$version'};
    await _writeIntent(slot, intent); // The exact body/key survives lost receipts.
    _checkGeneration(generation);
    try {
      return await _postControl(id, 'cancel', intent['version'] as int, intent['key'] as String);
    } on ApiException catch (error) {
      if (generation == _c.sessionGeneration && error.statusCode != null && error.statusCode! >= 400 && error.statusCode! < 500 && !{408, 429}.contains(error.statusCode)) await _writeIntent(slot, null, expectedKey: intent['key'] as String);
      rethrow;
    }
  }

  Future<JobReport> report(String id) async {
    _validateId(id, 'jobId');
    final report = JobReport.fromJson(
      await _c.get(ApiEndpoints.jobReport.replaceFirst('{jobId}', id)),
    );
    if (report.jobId != id) {
      throw const ProtocolCompatibilityException(
        'job_id',
        '必须与请求的任务一致',
      );
    }
    return report;
  }

  Future<void> delete(String id) async {
    final generation = _c.sessionGeneration;
    final current = await detail(id);
    _checkGeneration(generation);
    if (current.pendingCancellation) throw const ApiException(message: 'The round has not safely stopped', code: 'job_worker_still_stopping', statusCode: 409, retryable: true);
    await _c.delete(ApiEndpoints.jobDelete.replaceFirst('{jobId}', Uri.encodeComponent(id)));
  }

  Future<String?> exportLogs({
    String scope = 'device_and_jobs',
    String? jobId,
  }) async {
    if (!const {'device', 'jobs', 'device_and_jobs'}.contains(scope)) {
      throw ArgumentError.value(scope, 'scope', 'must match birdbox-v1');
    }
    if (jobId != null) _validateId(jobId, 'jobId');
    final data = await _c.post(
      ApiEndpoints.logExport,
      data: {
        'scope': scope,
        'job_id': ?jobId,
      },
    );
    ProtocolValidation.requiredId(data, 'export_id');
    final state = ProtocolValidation.requiredId(data, 'state');
    if (state != 'ready') {
      throw const ProtocolCompatibilityException(
        'state',
        '必须是 ready',
      );
    }
    final downloadUrl = ProtocolValidation.requiredId(data, 'download_url');
    if (Uri.tryParse(downloadUrl) == null) {
      throw const ProtocolCompatibilityException(
        'download_url',
        '必须是有效 URI',
      );
    }
    if (ProtocolValidation.optionalDateTime(data, 'expires_at') == null) {
      throw const ProtocolCompatibilityException('expires_at', '不能为空');
    }
    return downloadUrl;
  }

  Future<JobFailurePage> failurePage(
    String jobId, {
    String? cursor,
    int pageSize = 50,
  }) async {
    _validateId(jobId, 'jobId');
    _validatePageSize(pageSize);
    final data = await _c.get(
      ApiEndpoints.jobFailures.replaceFirst('{jobId}', jobId),
      queryParameters: {
        'page_size': pageSize,
        if (cursor?.isNotEmpty == true) 'cursor': cursor,
      },
    );
    final rawItems = data['items'];
    final hasMore = data['has_more'];
    if (rawItems is! List) {
      throw const ProtocolCompatibilityException(
        'items',
        '必须是失败项列表',
      );
    }
    if (hasMore is! bool) {
      throw const ProtocolCompatibilityException(
        'has_more',
        '必须是布尔值',
      );
    }
    final nextCursor = _cursor(data['next_cursor']);
    if (hasMore && nextCursor == null) {
      throw const ProtocolCompatibilityException(
        'next_cursor',
        '存在下一页时不能为空',
      );
    }
    return JobFailurePage(
      items: rawItems.indexed
          .map((entry) {
            final item = entry.$2;
            if (item is! Map) {
              throw ProtocolCompatibilityException(
                'items[${entry.$1}]',
                '必须是对象',
              );
            }
            return JobFailure.fromJson(Map<String, dynamic>.from(item));
          })
          .toList(growable: false),
      hasMore: hasMore,
      nextCursor: nextCursor,
    );
  }

  static void _validateId(String value, String name) {
    if (value.trim().isEmpty) {
      throw ArgumentError.value(value, name, 'must not be empty');
    }
  }

  static void _validatePageSize(int pageSize) {
    if (pageSize < 1 || pageSize > 200) {
      throw RangeError.range(pageSize, 1, 200, 'pageSize');
    }
  }

  static String? _cursor(Object? value) {
    final cursor = value?.toString().trim();
    return cursor == null || cursor.isEmpty ? null : cursor;
  }
}
