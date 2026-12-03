import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_job_recovery.dart';
import 'package:flutter/material.dart';

/// A cold-start entry back into saved tasks, without forcing navigation.
class ActiveCopyJobsBanner extends StatelessWidget {
  const ActiveCopyJobsBanner({super.key, required this.recovery});
  final CopyJobRecovery recovery;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([recovery, recovery.store]),
    builder: (context, _) {
      final device = recovery.currentDeviceId();
      if (device == null) return const SizedBox.shrink();
      final active = recovery.store.activeForDevice(device).where((job) => !recovery.isFollowChild(device, job.jobId));
      final recent = recovery.store.forDevice(device).where((job) => !recovery.isFollowChild(device, job.jobId));
      final latestId = recovery.latestHistoryId(device);
      final jobs = active.isNotEmpty
          ? active
          : latestId == null
          ? recent.take(1)
          : recent.where((job) => job.jobId == latestId).take(1);
      if (jobs.isEmpty) return const SizedBox.shrink();
      return Card(
        key: const Key('active-copy-jobs-banner'),
        child: Column(
          children: [
            for (final job in jobs)
              ListTile(
                leading: const Icon(Icons.content_copy_outlined),
                title: Text(job.state.isTerminal ? '查看最近普通复制结果' : '继续查看普通复制任务'),
                subtitle: Text('任务 ${job.jobId}\n上次读取：${job.state.label}${recovery.canRead(device) ? '' : ' · 等待盒子连接'}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => guardBirdNavigation(context, () => Navigator.of(context).pushNamed(BirdRoutes.copyJobDetail, arguments: CopyJobDetailArgs(job.jobId, deviceId: device))),
              ),
            if (recovery.activeFilterUnsupported)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '旧版盒子只能自动找到最近一页任务；更早的请到「复制任务记录」里翻。',
                    key: Key('active-copy-jobs-legacy-hint'),
                    style: TextStyle(fontSize: 13, height: 1.4, color: Color(0xFF5C6653)),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
