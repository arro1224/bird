import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/bird_ui.dart';
import 'package:aves/bird_companion/core/network/event_client.dart';
import 'package:aves/bird_companion/core/sync/pending_operation.dart';
import 'package:aves/bird_companion/core/widgets/page_back_button.dart';
import 'package:aves/bird_companion/features/settings/domain/diagnostic_result.dart';
import 'package:flutter/material.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_pending_panel.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});
  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  List<DiagnosticResult> _results = const [];
  var _checkingApi = false;
  var _dependenciesReady = false;
  MultiBirdOfflineActions? _birdActions(BirdCompanionDependencies dependencies) {
    try {
      final repo = dependencies.multiBirdRepository;
      return repo is MultiBirdOfflineActions ? repo as MultiBirdOfflineActions : null;
    } on NoSuchMethodError {
      return null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_dependenciesReady) {
      _dependenciesReady = true;
      _run();
    }
  }

  Future<void> _run() async {
    final dependencies = BirdCompanionScope.of(context);
    final session = dependencies.deviceSessionCubit.state;
    final pending = _pendingForActiveDevice(dependencies);
    int? birds;
    try {
      birds = _birdActions(dependencies)?.pendingDecisions().length ?? 0;
    } catch (_) {
      birds = null;
    }
    setState(() {
      _checkingApi = true;
      _results = [
        DiagnosticResult(label: '设备同步', passed: session.isConnected, detail: session.isConnected ? '当前设备已连接' : '尚未连接设备'),
        DiagnosticResult(
          label: '尚未传回盒子的修改',
          passed: pending.isEmpty && birds == 0,
          detail: birds == null ? '逐鸟记录需要检查，原资料保留' : '${pending.length + birds} 项（逐鸟 $birds 项）',
        ),
      ];
    });
    final eventState = dependencies.eventClient.currentState;
    if (!mounted) return;
    setState(() {
      _checkingApi = false;
      _results = [
        _results[0],
        _results[1],
        DiagnosticResult(
          label: '同步状态',
          passed: eventState == EventConnectionState.connected,
          detail: eventState == EventConnectionState.connected ? '修改可以自动传回盒子' : '连接后可重新同步',
        ),
      ];
    });
  }

  Future<void> _retryPending() async {
    final dependencies = BirdCompanionScope.of(context);
    setState(() => _checkingApi = true);
    final result = await dependencies.birdSyncService.synchronize();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已更新 ${result.syncedCount} 项，${result.remainingOperations.length} 项仍需处理',
        ),
      ),
    );
    await _run();
  }

  List<PendingOperation> _pendingForActiveDevice(
    BirdCompanionDependencies dependencies,
  ) {
    final deviceId = dependencies.deviceSessionCubit.state.device?.id.trim();
    if (deviceId == null || deviceId.isEmpty) return const [];
    return dependencies.pendingOperationStore.readAll().where((operation) => operation.deviceId == deviceId).toList(growable: false);
  }

  Future<void> _acceptRemote(PendingOperation operation) async {
    final accepted = await BirdCompanionScope.of(
      context,
    ).birdSyncService.acceptRemote(operation.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          accepted ? '已采用盒子中的版本，本机冲突操作已移除。' : '当前操作无法处理，请确认仍连接原来的盒子。',
        ),
      ),
    );
    await _run();
  }

  Future<void> _reviewConflict(PendingOperation operation) async {
    final fileId = operation.fileId?.trim() ?? operation.payload['file_id']?.toString().trim();
    if (fileId == null || fileId.isEmpty) return;
    final projectId = operation.projectId?.trim() ?? operation.payload['project_id']?.toString().trim();
    await Navigator.of(context).pushNamed(
      BirdRoutes.photoDetail,
      arguments: projectId == null || projectId.isEmpty ? PhotoDetailArgs(fileId) : PhotoDetailArgs.fromReview(ReviewContext(batchId: projectId), fileId: fileId),
    );
    if (mounted) await _run();
  }

  String _operationLabel(PendingOperation operation) => switch (operation.type) {
    PendingOperationType.updateReview => '单张人工复核',
    PendingOperationType.batchReview => '批量审阅/标签',
    PendingOperationType.controlJob => '任务控制',
    PendingOperationType.createCopyJob => '创建复制任务',
  };

  @override
  Widget build(BuildContext context) {
    final pending = _pendingForActiveDevice(
      BirdCompanionScope.of(context),
    );
    return Scaffold(
      backgroundColor: AppColors.brand,
      appBar: AppBar(
        leading: const BirdPageBackButton(),
        title: const Text('待同步修改'),
        actions: [IconButton(onPressed: _checkingApi ? null : _run, icon: const Icon(Icons.refresh))],
      ),
      body: BirdDarkTheme(
        child: _results.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const BirdConnectionLine(),
                  const SizedBox(height: 28),
                  Text('待同步修改', style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Text('查看尚未传回盒子的修改，连接后可重新同步或处理冲突', style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 24),
                  if (_birdActions(BirdCompanionScope.of(context)) != null)
                    MultiBirdPendingPanel(
                      actions: _birdActions(BirdCompanionScope.of(context))!,
                      onOpen: (intent) async {
                        final dependencies = BirdCompanionScope.of(context);
                        if (dependencies.deviceSessionCubit.state.device?.id != intent.baseline.deviceId) return;
                        await Navigator.of(context).pushNamed(
                          BirdRoutes.photoDetail,
                          arguments: PhotoDetailArgs.fromReview(ReviewContext(batchId: intent.baseline.projectId), fileId: intent.baseline.fileId),
                        );
                        if (mounted) await _run();
                      },
                    ),
                  for (final result in _results)
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: ListTile(
                        leading: DecoratedBox(
                          decoration: ShapeDecoration(color: result.passed ? AppColors.brandLight : AppColors.amberLight, shape: const CircleBorder()),
                          child: Padding(
                            padding: const EdgeInsets.all(9),
                            child: Icon(result.passed ? Icons.check_rounded : Icons.priority_high_rounded, color: result.passed ? AppColors.brand : AppColors.warning),
                          ),
                        ),
                        title: Text(result.label),
                        subtitle: Text(result.detail),
                      ),
                    ),
                  if (pending.isNotEmpty)
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: ExpansionTile(
                        leading: const Icon(Icons.sync_problem_outlined, color: AppColors.warning),
                        title: Text('尚未传回盒子的修改 ${pending.length} 项'),
                        subtitle: const Text('可以查看原因并重新尝试'),
                        children: [
                          for (final operation in pending) ...[
                            ListTile(
                              dense: true,
                              leading: Icon(
                                operation.status == PendingOperationStatus.conflict ? Icons.warning_amber_rounded : Icons.cloud_upload_outlined,
                                color: operation.status == PendingOperationStatus.conflict ? AppColors.danger : AppColors.warning,
                              ),
                              title: Text(_operationLabel(operation)),
                              subtitle: Text(
                                operation.failureReason == null ? '${operation.status.name} · ${operation.createdAt.toLocal()}' : '已重试 ${operation.retryCount} 次：${operation.failureReason}',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (operation.status == PendingOperationStatus.conflict)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  10,
                                ),
                                child: Row(
                                  children: [
                                    if (operation.type == PendingOperationType.updateReview)
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () => _reviewConflict(operation),
                                          child: const Text('打开照片重新确认'),
                                        ),
                                      ),
                                    if (operation.type == PendingOperationType.updateReview) const SizedBox(width: 8),
                                    Expanded(
                                      child: TextButton(
                                        onPressed: () => _acceptRemote(operation),
                                        child: const Text('采用盒子版本'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: _checkingApi ? null : _retryPending,
                                icon: const Icon(Icons.sync),
                                label: const Text('立即重试全部'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  const SizedBox(height: 4),
                  Text('网络状态、盒子运行日志和手机连接诊断请在“网络诊断”与“系统与日志”中查看。', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
      ),
    );
  }
}
