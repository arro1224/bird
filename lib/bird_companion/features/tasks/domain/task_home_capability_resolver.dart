import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/core/models/device_models.dart';
import 'package:aves/bird_companion/core/models/job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/storage/domain/card_scan_result.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';

/// Computes task-home entries exclusively from the frozen birdbox-v1 reads
/// and the device-scoped local pending queue.
///
/// [remote] 为盒子 `copy-capabilities` 声明（RC3 能力门控）：
/// - null（获取失败/端点未部署）→ 完全回退本地推导，不劣化现状；
/// - 有值时严格遵循（copyReady / supported_scopes）。
abstract final class TaskHomeCapabilityResolver {
  static List<TaskType> resolve({
    required bool connected,
    required bool authorityReady,
    required DeviceStatus? deviceStatus,
    required BatchSummary? currentProject,
    required CardScanResult? currentScan,
    required Iterable<BirdJobStatus> jobs,
    required bool hasPendingOperations,
    CopyCapabilities? remote,
  }) {
    return resolveCapabilities(
      connected: connected,
      authorityReady: authorityReady,
      deviceStatus: deviceStatus,
      currentProject: currentProject,
      currentScan: currentScan,
      jobs: jobs,
      hasPendingOperations: hasPendingOperations,
      remote: remote,
    ).where((capability) => capability.enabled).map((capability) => capability.type).toList(growable: false);
  }

  static List<TaskHomeActionCapability> resolveCapabilities({
    required bool connected,
    required bool authorityReady,
    required DeviceStatus? deviceStatus,
    required BatchSummary? currentProject,
    required CardScanResult? currentScan,
    required Iterable<BirdJobStatus> jobs,
    required bool hasPendingOperations,
    CopyCapabilities? remote,
  }) {
    const descriptions = {
      TaskType.importIndex: '读取存储卡并建立批次',
      TaskType.aiAnalysis: '分析当前批次照片',
      TaskType.copy: '确认范围和目标设备',
      TaskType.fullBackup: '备份源设备全部摄影资料',
      TaskType.sync: '同步批次和审片结果',
    };
    if (!connected || !authorityReady || deviceStatus == null) {
      final reason = !connected
          ? '连接盒子后可用'
          : !authorityReady
          ? '正在读取盒子权威状态'
          : '盒子状态暂不可用';
      return [
        for (final type in TaskType.values)
          TaskHomeActionCapability(
            type: type,
            enabled: false,
            description: descriptions[type]!,
            disabledReason: reason,
          ),
      ];
    }

    final blockingJobs = jobs.where(_blocksNewWork).toList(growable: false);
    final scanBusy = currentScan?.state == CardScanState.scanning || blockingJobs.any((job) => job.workflowStage == 'scanning');
    final importBusy = blockingJobs.any((job) => job.type == BirdJobType.import);
    final importEnabled = currentScan != null && !scanBusy && !importBusy;
    final importReason = currentScan == null
        ? '尚未取得存储卡扫描状态'
        : scanBusy
        ? '正在扫描存储卡，请稍候'
        : importBusy
        ? '已有导入任务正在执行'
        : null;

    final projectId = currentProject?.id.trim();
    final hasProject = projectId != null && projectId.isNotEmpty;
    // 批次摘要的 total_files 由盒子在导入完成时回填，实际观测到它会滞后或缺失
    // （2026-11-18 真机：导入 60/60 完成，但摘要仍是 0，导致「复制照片」被误判为
    // 「当前批次没有可处理照片」）。只要该项目有已完成的导入任务且张数 > 0，
    // 就可以确定批次里有照片，用它兜底摘要。
    final importedCount = hasProject
        ? jobs
              .where(
                (job) =>
                    job.type == BirdJobType.import &&
                    job.state == BirdJobState.completed &&
                    _belongsToProject(job, projectId),
              )
              .fold<int>(0, (best, job) => job.totalCount > best ? job.totalCount : best)
        : 0;
    final hasPhotos = hasProject && (currentProject!.totalFiles > 0 || importedCount > 0);

    // 复制与全量备份都是「目标写任务」：同一时间只能有一个（协议 §16）。
    // 分析任务不阻止复制（§3.1），导入也不阻止；只有另一个目标写任务互斥。
    final targetWriteBusy = blockingJobs.any(
      (job) => job.type == BirdJobType.copy,
    );
    final targetWriteReason = targetWriteBusy ? '已有复制/备份任务正在使用目标设备' : null;

    final projectPipelineBusy =
        hasProject &&
        blockingJobs.any(
          (job) => (job.type == BirdJobType.import || job.type == BirdJobType.analysis) && _belongsToProject(job, projectId),
        );
    final analysisReason = !hasProject
        ? '当前没有可用批次'
        : projectPipelineBusy
        ? '当前批次已有任务正在执行'
        : !hasPhotos
        ? '正在同步批次照片状态，请稍候刷新'
        : null;

    final cardPresent = deviceStatus.card.inserted;
    final remoteCopyReady = remote == null || remote.copyReady;
    final remoteFullBackupSupported = remote == null || remote.supportedScopes.contains(CopyScope.mediaFullBackup);

    // 同一批次已经有识别任务时，入口是「看」而不是「再配一遍」：运行中看进度，
    // 完成看结果，失败/取消进入该任务真实支持的操作。
    final latestAnalysis = hasProject ? _latestAnalysisForProject(jobs, projectId) : null;
    final (analysisLabel, analysisHint) = switch (latestAnalysis?.state) {
      BirdJobState.completed => ('看识别结果', '这一批已经识别过'),
      BirdJobState.failed => ('看识别问题', '上次识别有没成功的'),
      BirdJobState.cancelled => ('看识别记录', '上次识别已取消'),
      BirdJobState.running || BirdJobState.idle || BirdJobState.queued || BirdJobState.paused => ('看识别进度', '盒子正在分析这一批'),
      _ => (null, null),
    };
    final copyReason = !hasProject
        ? '当前没有可用批次'
        : !hasPhotos
        ? '当前批次没有可处理照片'
        : !remoteCopyReady
        ? '盒子复制功能暂不可用'
        : targetWriteReason;
    final fullBackupReason = !cardPresent
        ? '未检测到相机存储卡'
        : !remoteCopyReady
        ? '盒子复制功能暂不可用'
        : !remoteFullBackupSupported
        ? '当前盒子不支持全量备份'
        : targetWriteReason;

    return [
      TaskHomeActionCapability(
        type: TaskType.importIndex,
        enabled: importEnabled,
        description: descriptions[TaskType.importIndex]!,
        disabledReason: importReason,
      ),
      TaskHomeActionCapability(
        type: TaskType.aiAnalysis,
        enabled: hasPhotos && !projectPipelineBusy,
        description: descriptions[TaskType.aiAnalysis]!,
        disabledReason: analysisReason,
        label: analysisLabel,
        hint: analysisHint,
      ),
      TaskHomeActionCapability(
        type: TaskType.copy,
        enabled: hasPhotos && !targetWriteBusy && remoteCopyReady,
        description: descriptions[TaskType.copy]!,
        disabledReason: copyReason,
      ),
      TaskHomeActionCapability(
        type: TaskType.fullBackup,
        enabled: cardPresent && !targetWriteBusy && remoteCopyReady && remoteFullBackupSupported,
        description: descriptions[TaskType.fullBackup]!,
        disabledReason: fullBackupReason,
      ),
      TaskHomeActionCapability(
        type: TaskType.sync,
        enabled: hasPendingOperations,
        description: descriptions[TaskType.sync]!,
        disabledReason: hasPendingOperations ? null : '没有待同步的本地修改',
      ),
    ];
  }

  static BirdJobStatus? _latestAnalysisForProject(Iterable<BirdJobStatus> jobs, String projectId) {
    BirdJobStatus? best;
    var bestRank = 99;
    for (final job in jobs) {
      if (job.type != BirdJobType.analysis || !_belongsToProject(job, projectId)) continue;
      final rank = switch (job.state) {
        BirdJobState.running || BirdJobState.idle => 0,
        BirdJobState.queued => 1,
        BirdJobState.paused => 2,
        BirdJobState.failed => 3,
        BirdJobState.completed => 4,
        BirdJobState.cancelled => 5,
        BirdJobState.unknown => 6,
      };
      if (rank < bestRank) {
        best = job;
        bestRank = rank;
      }
    }
    return best;
  }

  static bool _belongsToProject(BirdJobStatus job, String projectId) {
    final sourceProjectId = job.sourceProjectId?.trim();
    // A missing source id cannot prove that the work belongs elsewhere, so it
    // conservatively blocks a duplicate write for the current project.
    return sourceProjectId == null || sourceProjectId.isEmpty || sourceProjectId == projectId;
  }

  static bool _blocksNewWork(BirdJobStatus job) => switch (job.state) {
    BirdJobState.queued || BirdJobState.idle || BirdJobState.running || BirdJobState.paused || BirdJobState.unknown => true,
    BirdJobState.failed => job.availableActions.any(
      const {'retry', 'retry_failed', 'skip_failed', 'cancel'}.contains,
    ),
    BirdJobState.completed || BirdJobState.cancelled => false,
  };
}
