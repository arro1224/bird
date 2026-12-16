import 'dart:io';

import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/copy/data/copy_api.dart';
import 'package:aves/bird_companion/features/gallery/data/multibird_gallery_api.dart';
import 'package:aves/bird_companion/features/gallery/data/photo_api.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/jobs/data/job_api.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_api.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/simulation/mock_box_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const project = 'mock-batch-current';
  const multiPhoto = 'photo-0002';

  test('embedded simulator exposes versioned multibird summaries on the existing album pages', () async {
    final box = MockBoxServer(embeddedDemo: true, logRequests: false, photoCount: 65);
    final client = ApiClient()..configure(await box.start());
    addTearDown(box.close);
    addTearDown(client.dispose);
    final api = MultiBirdApi(client);
    final gallery = await MultibirdGalleryApi(client).capabilities();
    expect(gallery.summaries, isTrue);
    expect(gallery.filter, isFalse);
    final firstPage = await PhotoApi(client).page(project, const PhotoQuery(pageSize: 60));
    final secondPage = await PhotoApi(client).page(project, PhotoQuery(pageSize: 60, cursor: firstPage.nextCursor));
    expect(firstPage.projectVersion, secondPage.projectVersion);
    expect(secondPage.items, hasLength(5));
    final summaries = await api.summaries(project, expectedProjectVersion: secondPage.projectVersion!, fileIds: secondPage.items.map((p) => p.id).toList());
    expect(summaries.items.singleWhere((row) => row.fileId == multiPhoto).candidateCount, 2);
    expect(summaries.items.singleWhere((row) => row.fileId == 'photo-0001').availability, MultiBirdSummaryAvailability.processing);
    final photo = secondPage.items.singleWhere((item) => item.id == multiPhoto);
    final snapshot = await api.snapshot(multiPhoto);
    expect((snapshot.sourceImage.width, snapshot.sourceImage.height), (1536, 1024));
    expect(photo.preview.thumbnailUri?.path, '/mock/media/multibird-scene.png');
    expect((photo.preview.width, photo.preview.height), (1536, 1024));
    expect(snapshot.subjects.first.box.toJson(), {'x': .11, 'y': .15, 'width': .30, 'height': .56});
    expect(snapshot.subjects.last.classification.candidates.single.name, '池鹭');
    final distantBird = (await api.snapshot('photo-0010')).subjects.last;
    expect(distantBird.classification.status, MultiBirdClassificationStatus.skipped);
    expect(distantBird.box.toJson(), {'x': .85, 'y': .25, 'width': .06, 'height': .07});
  });

  test('per-bird edits replay once, survive restart and keep their history after reanalysis', () async {
    final work = await Directory.systemTemp.createTemp('multibird-mock-');
    addTearDown(() => work.delete(recursive: true));
    final state = File('${work.path}/box.json');
    MockBoxServer createBox() => MockBoxServer(embeddedDemo: true, logRequests: false, photoCount: 12, stateFile: state);
    var box = createBox();
    final client = ApiClient()..configure(await box.start());
    addTearDown(() => box.close());
    addTearDown(client.dispose);
    final api = MultiBirdApi(client);
    final baseline = await api.snapshot(multiPhoto);
    final subject = baseline.subjects.last;
    final edit = MultiBirdDecisionIntent(baseline: baseline, subjectId: subject.id, speciesId: null, species: '演示白鹭');
    final receipt = await api.decide(edit);
    expect(receipt.snapshot.subject(subject.id)!.humanDecision.species, '演示白鹭');
    expect(receipt.snapshot.photoVersion, baseline.photoVersion + 1);
    expect(receipt.snapshot.projectVersion, baseline.projectVersion + 1);
    expect((await api.decide(edit)).operationId, receipt.operationId);
    final different = MultiBirdDecisionIntent(baseline: baseline, subjectId: subject.id, speciesId: null, species: '其他鸟种', key: edit.key);
    await expectLater(api.decide(different), throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)));
    await expectLater(
      api.summaries(project, expectedProjectVersion: baseline.projectVersion, fileIds: [multiPhoto]),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
    );
    await box.close();
    box = createBox();
    client.configure(await box.start());
    expect((await api.snapshot(multiPhoto)).subject(subject.id)!.humanDecision.species, '演示白鹭');
    final job = await client.post('/api/v1/projects/$project/analysis-jobs', data: {'mode': 'all'});
    await box.completeJob(job['job_id'] as String);
    final refreshed = await api.snapshot(multiPhoto);
    expect(refreshed.revision, isNot(baseline.revision));
    expect(refreshed.subject(subject.id), isNull);
    expect(refreshed.subjects.last.humanDecision.hasOverride, isFalse);
    expect((await api.decide(edit)).operationId, receipt.operationId);
    final history = await api.history(multiPhoto, after: 0, pageSize: 1);
    expect(history.items.single.after.species, '演示白鹭');
    expect(history.items.single.revision, baseline.revision);
    expect(history.hasMore, isFalse);
  });

  test('standard simulator keeps its existing capabilities', () async {
    final box = MockBoxServer(logRequests: false, photoCount: 4);
    final client = ApiClient()..configure(await box.start());
    addTearDown(box.close);
    addTearDown(client.dispose);
    expect((await MultiBirdApi(client).capabilities()).recognizesProtocol, isFalse);
  });

  test('embedded simulator confirms cancellation and exposes the active copy query', () async {
    final box = MockBoxServer(embeddedDemo: true, logRequests: false, photoCount: 4);
    final client = ApiClient()..configure(await box.start());
    addTearDown(box.close);
    addTearDown(client.dispose);
    final jobs = JobApi(client);
    final job = await client.post('/api/v1/projects/$project/analysis-jobs', data: {'mode': 'all'});
    final id = job['job_id'] as String;
    final cancelled = await jobs.controlWorkflowJob(id, 'cancel', job['version'] as int, 'demo-cancel-test');
    expect(cancelled.pendingCancellation, isFalse);
    expect((await jobs.detail(id)).pendingCancellation, isFalse);
    expect((await CopyApi(client).listActiveJobs()).activeFilterSupported, isTrue);
  });
}
