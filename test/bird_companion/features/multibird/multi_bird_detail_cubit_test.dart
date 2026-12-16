import 'dart:async';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_detail_cubit.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_geometry.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';

class DetailReadRepository implements MultiBirdRepository {
  int reads = 0;
  int? requestedVersion;
  Future<MultiBirdReadResult> Function()? next;
  MultiBirdReadResult value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: testSnapshot());
  @override
  Future<MultiBirdReadResult> read(String projectId, String fileId, {bool forceRefresh = false, int? expectedPhotoVersion}) async {
    reads++;
    requestedVersion = expectedPhotoVersion;
    return next == null ? value : next!();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late DetailReadRepository repo;
  late MultiBirdDetailCubit cubit;
  setUp(() {
    repo = DetailReadRepository();
    cubit = MultiBirdDetailCubit(repo, projectId: 'test-project', fileId: 'test-file', photoVersion: 12);
  });
  tearDown(() => cubit.close());
  test('defaults to the server primary and selecting another bird is read-only', () async {
    await cubit.load();
    final original = cubit.state.snapshot!.toJson();
    cubit.select(cubit.state.snapshot!.subjects[1].id);
    expect(cubit.state.selected!.ordinal, 2);
    expect(cubit.state.snapshot!.toJson(), equals(original));
    expect(repo.reads, 1);
    expect(repo.requestedVersion, 12);
  });
  test('same revision refresh retains ID despite reordered display data', () async {
    await cubit.load();
    final id = cubit.state.snapshot!.subjects[1].id;
    cubit.select(id);
    repo.value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: MultiBirdSnapshot.fromJson(fixtureValue('snapshot_reordered')));
    await cubit.load(forceRefresh: true);
    expect(cubit.state.selectedId, id);
  });
  test('reanalysis resets selection even when the old subject ID is reused', () async {
    await cubit.load();
    cubit.select(cubit.state.snapshot!.subjects[1].id);
    repo.value = MultiBirdReadResult(
      source: MultiBirdReadSource.remote,
      snapshot: testSnapshot(revision: 'new-run', photoVersion: 13),
    );
    await cubit.load();
    expect(cubit.state.selectedId, cubit.state.snapshot!.primarySubjectId);
  });
  test('two overlapping refreshes retain selection and only the newest result', () async {
    await cubit.load();
    final selected = cubit.state.snapshot!.subjects[1].id;
    cubit.select(selected);
    final one = Completer<MultiBirdReadResult>(), two = Completer<MultiBirdReadResult>();
    repo.next = () => one.future;
    final first = cubit.load();
    repo.next = () => two.future;
    final second = cubit.load();
    two.complete(repo.value);
    await second;
    expect(cubit.state.selectedId, selected);
    one.complete(const MultiBirdReadResult(source: MultiBirdReadSource.unsupported));
    await first;
    expect(cubit.state.phase, MultiBirdDetailPhase.ready);
  });
  test('filtered objects may be viewed but never mutate into primary or a candidate', () async {
    await cubit.load();
    final primary = cubit.state.snapshot!.primarySubjectId;
    cubit.select(cubit.state.snapshot!.subjects.last.id);
    expect(cubit.state.selected!.classification.canEditSpecies, isFalse);
    expect(cubit.state.selected!.classification.candidates, isEmpty);
    expect(cubit.state.snapshot!.primarySubjectId, primary);
  });
  test('missing selection falls back to primary and box controls survive refresh', () async {
    await cubit.load();
    cubit.select(cubit.state.snapshot!.subjects[1].id);
    cubit.setBoxes(false);
    repo.value = MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: testSnapshot(count: 1));
    await cubit.load();
    expect(cubit.state.selectedId, cubit.state.snapshot!.primarySubjectId);
    expect(cubit.state.showBoxes, isFalse);
  });
  test('unsupported and offline missing remain distinct from no birds', () async {
    repo.value = const MultiBirdReadResult(source: MultiBirdReadSource.unsupported);
    await cubit.load();
    expect(cubit.state.phase, MultiBirdDetailPhase.unsupported);
    repo.value = const MultiBirdReadResult(source: MultiBirdReadSource.offlineUnavailable);
    await cubit.load();
    expect(cubit.state.phase, MultiBirdDetailPhase.unavailable);
    expect(cubit.state.snapshot, isNull);
  });
  test('read errors clear displayed current bird facts', () async {
    await cubit.load();
    repo.next = () async => throw const ApiException(message: 'fixture', statusCode: 503);
    await cubit.load();
    expect(cubit.state.phase, MultiBirdDetailPhase.failed);
    expect(cubit.state.snapshot, isNull);
  });
  test('photo version refresh retains selection for the same revision', () async {
    await cubit.load();
    final id = cubit.state.snapshot!.subjects[1].id;
    cubit.select(id);
    final complete = Completer<MultiBirdReadResult>();
    repo.next = () => complete.future;
    cubit.updatePhotoVersion(13);
    complete.complete(MultiBirdReadResult(source: MultiBirdReadSource.remote, snapshot: testSnapshot(photoVersion: 13, snapshotVersion: 2, projectVersion: 31)));
    await Future<void>.delayed(Duration.zero);
    expect(repo.requestedVersion, 13);
    expect(cubit.state.selectedId, id);
  });
  test('a device A-B-A stream invalidates the page instead of opening matching IDs on another box', () async {
    await cubit.close();
    final devices = StreamController<String?>.broadcast(sync: true);
    cubit = MultiBirdDetailCubit(repo, projectId: 'p', fileId: 'f', photoVersion: 12, ownerDeviceId: 'A', devices: devices.stream);
    await cubit.load();
    devices.add('B');
    devices.add('A');
    await cubit.load();
    expect(cubit.state.phase, MultiBirdDetailPhase.sessionChanged);
    expect(cubit.state.snapshot, isNull);
    expect(repo.reads, 1);
    await devices.close();
  });
  test('late completion after page closure is ignored', () async {
    final response = Completer<MultiBirdReadResult>();
    repo.next = () => response.future;
    final task = cubit.load();
    await cubit.close();
    response.complete(repo.value);
    await task;
    expect(cubit.isClosed, isTrue);
  });
  test('project refresh signals are filtered by owner and project', () async {
    await cubit.close();
    final changes = StreamController<AppDataChange>.broadcast(sync: true);
    cubit = MultiBirdDetailCubit(repo, projectId: 'p', fileId: 'f', photoVersion: 12, ownerDeviceId: 'A', changes: changes.stream);
    await cubit.load();
    changes.add(const ProjectFilesChanged(deviceId: 'B', projectId: 'p', version: 2));
    changes.add(const ProjectFilesChanged(deviceId: 'A', projectId: 'other', version: 2));
    expect(repo.reads, 1);
    changes.add(const ProjectFilesChanged(deviceId: 'A', projectId: 'p', version: 2));
    await Future<void>.delayed(Duration.zero);
    expect(repo.reads, 2);
    await changes.close();
  });

  for (final source in const [Size(6000, 4000), Size(4000, 6000), Size(3000, 3000), Size(10000, 200)]) {
    test('contain geometry is shared by boxes and hits for $source', () {
      final snapshot = testSnapshot();
      final geometry = MultiBirdGeometry(source: source, viewport: const Size(360, 300));
      expect(geometry.imageRect.left, greaterThanOrEqualTo(0));
      expect(geometry.imageRect.top, greaterThanOrEqualTo(0));
      expect(geometry.imageRect.right, lessThanOrEqualTo(360));
      expect(geometry.imageRect.bottom, lessThanOrEqualTo(300));
      final subject = snapshot.subjects[1];
      final frame = geometry.subjectRect(subject.box);
      expect(geometry.hit(frame.center, snapshot.subjects)!.id, subject.id);
      if (geometry.imageRect.top > 0) expect(geometry.hit(const Offset(180, 0), snapshot.subjects), isNull);
      final smallBird = snapshot.subjects.last.box;
      final focused = MultiBirdGeometry(source: source, viewport: const Size(360, 300), focus: smallBird);
      final cropFrame = focused.subjectRect(smallBird);
      expect(cropFrame.width, greaterThan(geometry.subjectRect(smallBird).width));
      expect(cropFrame.left, greaterThanOrEqualTo(0));
      expect(cropFrame.top, greaterThanOrEqualTo(0));
      expect(cropFrame.right, lessThanOrEqualTo(360));
      expect(cropFrame.bottom, lessThanOrEqualTo(300));
    });
  }
}
