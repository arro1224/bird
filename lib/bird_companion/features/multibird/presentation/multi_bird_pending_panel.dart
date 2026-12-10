import 'package:flutter/material.dart';
import '../domain/multi_bird_actions.dart';

class MultiBirdPendingPanel extends StatefulWidget {
  const MultiBirdPendingPanel({super.key, required this.actions, required this.onOpen});
  final MultiBirdOfflineActions actions;
  final Future<void> Function(MultiBirdDecisionIntent) onOpen;
  @override
  State<MultiBirdPendingPanel> createState() => _MultiBirdPendingPanelState();
}

class _MultiBirdPendingPanelState extends State<MultiBirdPendingPanel> {
  bool _busy = false;
  String? _message;
  Future<void> _sync() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await widget.actions.synchronizeDecisions(force: true);
      if (mounted) setState(() => _message = '已同步 ${result.applied} 项，${result.remaining} 项仍需处理');
    } catch (_) {
      if (mounted) setState(() => _message = '同步暂未完成，原记录已保留。请核对连接或打开照片处理。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(MultiBirdPendingWrite entry) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('撤销本机待处理修改？'),
        content: const Text('仅撤销尚未发送或已明确拒绝的草稿，不会删除盒子上的历史。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('撤销修改')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await widget.actions.cancelDecision(entry.intent);
      if (mounted) setState(() => _message = '已撤销本机待处理修改');
    } catch (_) {
      if (mounted) setState(() => _message = '请求状态已变化，请先确认同步结果，记录没有被删除。');
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.actions.decisionChanges,
    builder: (context, _) {
      List<MultiBirdPendingWrite> pending;
      try {
        pending = widget.actions.pendingDecisions();
      } catch (_) {
        return const Card(
          child: Padding(padding: EdgeInsets.all(16), child: Text('逐鸟记录暂不可读，已保留原资料并停止自动重放。')),
        );
      }
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('逐鸟待同步修改 ${pending.length} 项', style: const TextStyle(fontWeight: FontWeight.w800)),
              const Text('只处理当前盒子的记录；冲突不会自动覆盖盒子结果。'),
              for (final entry in pending) ...[
                const Divider(height: 24),
                Text('${entry.intent.baseline.subject(entry.intent.subjectId)!.ordinal} 号鸟 · ${entry.intent.species ?? '恢复 AI'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('照片：${entry.intent.baseline.fileId}'),
                Text(switch (entry.delivery) {
                  MultiBirdDelivery.unsent => '仅本机 · 待同步',
                  MultiBirdDelivery.resultUnknown => '结果待确认 · 保留原请求',
                  MultiBirdDelivery.confirmed => '盒子已确认 · 等待更新显示',
                  MultiBirdDelivery.conflict => '冲突 · 草稿保留，需重新确认',
                  MultiBirdDelivery.applied => '已同步',
                }),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(onPressed: () => widget.onOpen(entry.intent), child: const Text('打开照片处理')),
                    if (entry.canCancel) TextButton(onPressed: _busy ? null : () => _cancel(entry), child: const Text('撤销待处理修改')),
                  ],
                ),
              ],
              if (_message != null) Text(_message!),
              if (pending.isNotEmpty) OutlinedButton.icon(onPressed: _busy || !widget.actions.canSynchronizeDecisions ? null : _sync, icon: const Icon(Icons.sync), label: Text(_busy ? '正在同步' : '同步逐鸟修改')),
            ],
          ),
        ),
      );
    },
  );
}
