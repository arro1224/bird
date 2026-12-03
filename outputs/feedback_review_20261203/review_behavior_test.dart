import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/jobs/data/job_api.dart';
import 'package:aves/bird_companion/features/connection/domain/provisioning_models.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';

class DelayedPhotos implements PhotoRepository {
  final first = Completer<PhotoPage>();
  int calls = 0;
  @override
  Future<PhotoPage> page(String batchId, PhotoQuery query) {
    calls++;
    return calls == 1 ? first.future : Future.value(const PhotoPage(items: [], hasMore: false, projectVersion: 2));
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ReviewClient extends ApiClient {
  ReviewClient({this.oldBackend = false, this.round});
  final bool oldBackend;
  final Map<String, dynamic>? round;
  @override
  Future<Map<String, dynamic>> get(String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) async {
    if (path.endsWith('feedback-capabilities')) {
      if (oldBackend) throw const ApiException(message: 'not deployed', statusCode: 404);
      return {'round_cancellation': true};
    }
    if (path.endsWith('round-cancellation')) return round ?? {};
    return {
      'job_id': 'analysis-review', 'job_type': 'analysis',
      'job_state': 'cancelled', 'workflow_stage': 'analyzing',
      'progress': 0.3, 'total_count': 110, 'finished_count': 35,
      'failed_count': 0, 'skipped_count': 0,
      'version': 12, 'available_actions': <String>[],
    };
  }
}

void main() {
  test('newer project event during first snapshot triggers a follow-up read', () async {
    final photos = DelayedPhotos();
    final bus = AppDataChangeBus();
    final cubit = GalleryCubit(photos, 'project-review', null, bus, null, null, () => 'box-review');
    addTearDown(cubit.close);
    addTearDown(bus.dispose);
    final initial = cubit.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(photos.calls, 1);
    bus.publishChange(const ProjectFilesChanged(deviceId: 'box-review', projectId: 'project-review', version: 2));
    await Future<void>.delayed(Duration.zero);
    photos.first.complete(const PhotoPage(items: [], hasMore: false, projectVersion: 1));
    await initial;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(photos.calls, greaterThanOrEqualTo(2),
      reason: 'discarding an old snapshot must release its active token and drain the newer event');
    expect(cubit.state.resultComplete, isTrue);
  });
  test('old backend cannot prove whole-round safe stop', () async {
    final client = ReviewClient(oldBackend: true);
    addTearDown(client.dispose);
    final job = await JobApi(client).detail('analysis-review');
    expect(job.pendingCancellation, isTrue,
      reason: '404 proves only that the new safe-stop capability is absent');
  });
  test('no cancellation record cannot prove whole-round safe stop', () async {
    final client = ReviewClient();
    addTearDown(client.dispose);
    final job = await JobApi(client).detail('analysis-review');
    expect(job.pendingCancellation, isTrue,
      reason: 'data=null unwraps to {}; there is no round cancellation evidence');
  });
  for (final state in ['stopping', 'cancelled']) {
    test('explicit round evidence: $state', () async {
      final client = ReviewClient(round: {
        'analysis_job_id': 'analysis-review',
        'contract_version': 'round-cancellation-v1', 'state': state,
      });
      addTearDown(client.dispose);
      final job = await JobApi(client).detail('analysis-review');
      expect(job.pendingCancellation, state == 'stopping');
      expect(job.roundStopping, state == 'stopping');
    });
  }
  test('saved STA models parse the delivered v1 examples', () {
    final fixture = jsonDecode(File('.codex-tmp/feedback_20261203_review/full/BirdBox_v14_App完整反馈包_20261202/protocol/wifi_reuse_v1_examples.json').readAsStringSync()) as Map<String, dynamic>;
    final profiles = SavedStaPage.fromJson(Map<String, dynamic>.from(fixture['list_response']['payload'] as Map));
    final operation = SavedStaOperation.fromJson(Map<String, dynamic>.from(fixture['query_response']['payload'] as Map));
    expect(profiles.profiles.single.id, 'profile-example-a');
    expect(operation.outcome, SavedStaOutcome.succeeded);
    expect(operation.profileId, profiles.profiles.single.id);
  });
}
