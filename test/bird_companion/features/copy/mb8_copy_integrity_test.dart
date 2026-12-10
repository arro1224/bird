import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_plan_integrity.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_config_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'b4_copy_plan_integrity_test.dart' show preview, verify, onePage;
import 'fakes/fake_copy_environment.dart';

CopyJobItem file(String id, String path, {String asset = 'photo', String? target}) =>
    CopyJobItem(copyItemId: id, assetId: asset, sourceRelativePath: path, sourceSize: 100, targetRelativeDirectory: 'photos', targetFilename: target ?? path.split('/').last, planState: CopyPlanState.copy);
void main() {
  test('one four-target photo remains one logical asset with distinct RAW/JPEG file rows', () async {
    final result = await verify(preview(files: 2, bytes: 200, logical: 1), onePage([file('raw', 'DCIM/IMG.ARW'), file('jpeg', 'DCIM/IMG.JPG')]));
    expect(result.verified, true);
    expect(result.copyCount, 2);
    expect(result.items.map((v) => v.assetId).toSet(), {'photo'});
  });
  test('different target/subject IDs cannot make one source file copy twice', () async {
    final result = await verify(preview(files: 2, bytes: 200, logical: 2), onePage([file('subject-1', 'DCIM/IMG.JPG', asset: 'subject-1', target: 'bird1.JPG'), file('subject-2', 'DCIM/IMG.JPG', asset: 'subject-2', target: 'bird2.JPG')]));
    expect(result.status, CopyPlanIntegrityStatus.inconsistent);
  });
  test('different originals cannot overwrite the same destination path', () async {
    final result = await verify(preview(files: 2, bytes: 200, logical: 2), onePage([file('a', 'a/IMG.JPG', asset: 'a'), file('b', 'b/IMG.JPG', asset: 'b')]));
    expect(result.status, CopyPlanIntegrityStatus.inconsistent);
  });
  Future<CopyConfigCubit> setup(AppDataChangeBus bus, {CopyScope scope = CopyScope.batchAllAssets, int? selected}) async {
    final env = FakeCopyEnvironment();
    if (selected != null) env.makePreview = (_) async => preview(logical: 4);
    final cubit = CopyConfigCubit(
      env,
      batchId: 'project',
      scope: scope,
      selectionId: scope == CopyScope.selectedAssets ? 'selection' : null,
      selectionPhotoCount: selected,
      dataChanges: bus,
      ownerDeviceId: 'box-a',
      pollInterval: Duration.zero,
    );
    addTearDown(cubit.close);
    await cubit.initialize();
    cubit.selectTarget('target');
    cubit.setConflictStrategy(ConflictStrategy.keepBoth);
    await cubit.fetchPreview();
    return cubit;
  }

  test('selected logical-photo count cannot be inflated into a bird count', () async {
    final bus = AppDataChangeBus();
    addTearDown(bus.dispose);
    final cubit = await setup(bus, scope: CopyScope.selectedAssets, selected: 1);
    // The fixture preflight has several logical assets; one selected photo is
    // an authoritative upper bound even if it contains many subjects.
    expect(cubit.state.planIntegrity?.verified, false);
    expect(cubit.state.submissionBlockReason, isNotNull);
  });
  for (final event in <AppDataChange>[
    const MultiBirdDecisionApplied(deviceId: 'box-a', projectId: 'project', fileId: 'photo', photoVersion: 13, operationId: 'operation'),
    const RecognitionFactsChanged(deviceId: 'box-a', projectId: 'project', fileIds: {'photo'}),
    const ProjectFilesChanged(deviceId: 'box-a', projectId: 'project', version: 31),
  ]) {
    test('${event.runtimeType} invalidates a source preflight without creating a copy job', () async {
      final bus = AppDataChangeBus();
      addTearDown(bus.dispose);
      final cubit = await setup(bus);
      expect(cubit.state.preview, isNotNull);
      bus.publishChange(event);
      await pumpEventQueue();
      expect(cubit.state.preview, isNull);
      expect(cubit.state.invalidationReason, CopyPreflightInvalidation.sourceFactsChanged);
      expect(cubit.state.submitted, false);
    });
  }
  test('other-device and other-project changes do not disturb a confirmed source plan', () async {
    final bus = AppDataChangeBus();
    addTearDown(bus.dispose);
    final cubit = await setup(bus);
    final token = cubit.state.preview!.previewToken;
    bus.publishChange(const RecognitionFactsChanged(deviceId: 'box-b', projectId: 'project', fileIds: {'photo'}));
    bus.publishChange(const RecognitionFactsChanged(deviceId: 'box-a', projectId: 'other', fileIds: {'photo'}));
    await pumpEventQueue();
    expect(cubit.state.preview!.previewToken, token);
  });
}
