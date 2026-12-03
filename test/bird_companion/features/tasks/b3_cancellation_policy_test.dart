import 'package:aves/bird_companion/core/models/job_models.dart';
import 'package:aves/bird_companion/features/jobs/domain/import_analysis_models.dart';
import 'package:aves/bird_companion/features/jobs/presentation/widgets/job_card.dart';
import 'package:aves/bird_companion/features/tasks/domain/task_experience.dart';
import 'package:aves/bird_companion/features/tasks/presentation/adapters/job_status_view_adapter.dart';
import 'package:aves/bird_companion/features/tasks/presentation/pages/task_detail_page.dart';
import 'package:aves/bird_companion/features/tasks/presentation/production_task_experience_data_source.dart';
import 'package:aves/bird_companion/features/tasks/presentation/task_experience_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'f28_b5_cancel_race_test.dart' as race;
import 'import_analysis_service_test.dart' as fixture;

void main() {
  for (final stage in [null, 'waiting_import', 'importing', 'thumbnailing', 'analyzing', 'finalizing', 'future-stage']) {
    for (final state in [BirdJobState.queued, BirdJobState.running, BirdJobState.paused]) {
      test('B3 cancel visibility follows actual stage $stage and state $state', () {
        final job = BirdJobStatus(id: 'analysis', type: BirdJobType.analysis, state: state, workflowStage: stage, availableActions: const ['cancel']);
        final allowed = stage == 'analyzing' && state != BirdJobState.queued;
        expect(job.canCancelInCurrentPhase, allowed);
        expect(JobStatusViewAdapter.toTaskSummary(job)!.availableActions.contains(TaskAction.cancel), allowed);
      });
    }
  }

  test('B3 imports and photo-preparation tasks never expose cancel', () {
    for (final type in [BirdJobType.import, BirdJobType.sync]) {
      final job = BirdJobStatus(id: 'job', type: type, state: BirdJobState.running, workflowStage: 'analyzing', availableActions: const ['cancel']);
      expect(job.canCancelInCurrentPhase, false);
      expect(JobStatusViewAdapter.toTaskSummary(job)!.availableActions.contains(TaskAction.cancel), false);
    }
  });

  test('B3 changing timestamps cannot extend the 90-second cancellation poll budget', () {
    var now = DateTime.utc(2026, 12, 3);
    final window = CancellationPollWindow(clock: () => now);
    expect(window.shouldPoll('round-a', pending: true, pollable: true), true);
    now = now.add(const Duration(seconds: 89));
    expect(window.shouldPoll('round-a', pending: true, pollable: true), true);
    now = now.add(const Duration(seconds: 1));
    expect(window.shouldPoll('round-a', pending: true, pollable: true), false);
    expect(window.shouldPoll('unsupported', pending: true, pollable: false), false);
    expect(window.shouldPoll('no-record', pending: true, pollable: false), false);
  });

  test('B3 managed intent survives cancelled AI while the round still stops, including reopening', () async {
    final box = _StoppingBox();
    final env = race.Env(box: box);
    await env.start();
    final stoppedAi = await env.cancel('analysis-project-1');
    expect(stoppedAi.state, BirdJobState.cancelled);
    expect(stoppedAi.pendingCancellation, true);
    expect(env.service.cancelPending(stoppedAi.id), true);
    env.restart();
    await env.service.refresh('project-1');
    expect(env.service.cancelPending(stoppedAi.id), true);
    final pending = box.current.analysisJob;
    box.current = ImportStartResult(
      workflow: box.current.workflow,
      importJob: box.current.importJob,
      analysisJob: BirdJobStatus.fromJson({...pending.toJson(), 'pending_cancellation': false, 'round_stopping': false, 'round_cancellation_state': 'confirmed'}),
    );
    await env.service.refresh('project-1');
    expect(env.service.cancelPending(stoppedAi.id), false);
    expect(box.controls, hasLength(1));
  });

  test('B3 managed service refuses a waiting-import cancellation without a POST', () async {
    final box = race.Box()..current = fixture.result('project-1');
    final env = race.Env(box: box);
    await env.start();
    await expectLater(env.cancel('analysis-project-1'), throwsStateError);
    expect(box.controls, isEmpty);
  });

  for (final status in [RoundCancellationState.unsupported, RoundCancellationState.noRecord, RoundCancellationState.stopping, RoundCancellationState.unconfirmed]) {
    testWidgets('B3 $status remains visible with a manual read-only result check', (tester) async {
      final job = BirdJobStatus(
        id: 'analysis-test',
        type: BirdJobType.analysis,
        state: BirdJobState.cancelled,
        pendingCancellation: true,
        roundCancellationState: status,
        roundStopping: status == RoundCancellationState.stopping,
        availableActions: const ['delete'],
      );
      final task = JobStatusViewAdapter.toTaskSummary(job)!;
      expect(task.group, TaskGroup.attention);
      final controller = TaskExperienceController(const ProductionTaskExperienceDataSource())..replaceRepositoryTasks([task]);
      addTearDown(controller.dispose);
      var checks = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: TaskDetailPage(
            controller: controller,
            taskId: task.id,
            onControl: (_, action) async {
              expect(action, TaskAction.cancel);
              checks++;
            },
          ),
        ),
      );
      expect(find.text(status.description), findsOneWidget);
      final button = find.text('核对取消结果');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(checks, 1);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: JobCard(job: job, pendingCancellation: true, onTap: () {}),
          ),
        ),
      );
      expect(find.text(status.label), findsOneWidget);
      expect(find.text('删除'), findsNothing);
    });
  }
}

class _StoppingBox extends race.Box {
  @override
  Future<BirdJobStatus> controlWorkflowJob(String jobId, String action, int version, String key) async {
    final job = await super.controlWorkflowJob(jobId, action, version, key);
    current = ImportStartResult(workflow: current.workflow, importJob: current.importJob, analysisJob: BirdJobStatus.fromJson({...job.toJson(), 'pending_cancellation': true, 'round_stopping': true, 'round_cancellation_state': 'stopping'}));
    return current.analysisJob;
  }
}
