import 'dart:async';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/presentation/photo_detail_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repo extends Fake implements ReviewRepository {
  int calls = 0, version = 12;
  Future<ReviewDetail> Function(String)? read;
  ReviewDetail detailFor(String id) => ReviewDetail(
    photo: PhotoDetail(
      summary: PhotoSummary(id: id, filename: '$id.jpg', format: 'JPEG', preview: const PreviewRef(), analysisState: AnalysisState.completed, version: version),
    ),
  );
  @override
  Future<ReviewDetail> detail(String id) async {
    calls++;
    return read == null ? detailFor(id) : read!(id);
  }
}

void main() {
  late _Repo repo;
  late AppDataChangeBus bus;
  late SessionRefreshCoordinator refresh;
  late PhotoDetailCubit cubit;
  var device = 'box-a';
  setUp(() {
    repo = _Repo();
    bus = AppDataChangeBus();
    refresh = SessionRefreshCoordinator();
    device = 'box-a';
    cubit = PhotoDetailCubit(repo, refresh, bus, 'project', () => device);
  });
  tearDown(() async {
    await cubit.close();
    await bus.dispose();
    await refresh.dispose();
  });
  test('foreground refresh recovers changed photo version without receiving a websocket event', () async {
    await cubit.load('photo');
    repo.version = 13;
    refresh.requestRefresh();
    await pumpEventQueue();
    expect(cubit.state.detail!.photo.summary.version, 13);
    expect(repo.calls, 2);
  });
  test('matching recognition facts refresh the parent photo version while other files and devices do not', () async {
    await cubit.load('photo');
    repo.version = 13;
    bus.publishChange(const RecognitionFactsChanged(deviceId: 'box-b', projectId: 'project', fileIds: {'photo'}));
    bus.publishChange(const RecognitionFactsChanged(deviceId: 'box-a', projectId: 'project', fileIds: {'other'}));
    await pumpEventQueue();
    expect(repo.calls, 1);
    bus.publishChange(const RecognitionFactsChanged(deviceId: 'box-a', projectId: 'project', fileIds: {'photo'}));
    await pumpEventQueue();
    expect(cubit.state.detail!.photo.summary.version, 13);
  });
  test('events during an in-flight read coalesce into one follow-up', () async {
    final held = Completer<ReviewDetail>();
    repo.read = (_) => held.future;
    final work = cubit.load('photo');
    for (var i = 0; i < 30; i++) {
      bus.publishChange(const AnalysisCompleted(deviceId: 'box-a', projectId: 'project'));
    }
    await pumpEventQueue();
    expect(repo.calls, 1);
    repo.read = null;
    repo.version = 14;
    held.complete(repo.detailFor('photo'));
    await work;
    await pumpEventQueue();
    expect(repo.calls, 2);
    expect(cubit.state.detail!.photo.summary.version, 14);
  });
  test('late previous-photo response cannot replace a newer navigation target', () async {
    final held = Completer<ReviewDetail>();
    repo.read = (id) => id == 'old' ? held.future : Future.value(repo.detailFor(id));
    final old = cubit.load('old');
    await cubit.load('new');
    held.complete(repo.detailFor('old'));
    await old;
    expect(cubit.state.detail!.photo.summary.id, 'new');
  });
  test('a device change discards an in-flight parent photo response', () async {
    final held = Completer<ReviewDetail>();
    repo.read = (_) => held.future;
    final work = cubit.load('photo');
    device = 'box-b';
    held.complete(repo.detailFor('photo'));
    await work;
    expect(cubit.state.detail, isNull);
  });
  test('closing discards late reads without emitting after disposal', () async {
    final held = Completer<ReviewDetail>();
    repo.read = (_) => held.future;
    final work = cubit.load('photo');
    await cubit.close();
    held.complete(repo.detailFor('photo'));
    await work;
    expect(cubit.isClosed, true);
  });
}
