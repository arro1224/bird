import 'dart:async';
import 'dart:io';

import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_config_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_copy_environment.dart';

Future<CopyConfigCubit> ready(FakeCopyEnvironment repository, {Stream<void>? sessions, bool Function()? available, Duration poll = Duration.zero, Future<void> Function(CopyJobSummary)? onCreated}) async {
  final cubit = CopyConfigCubit(repository, batchId: 'batch', scope: CopyScope.batchAllAssets, sessionChanges: sessions, canUseDevice: available, pollInterval: poll, onJobCreated: onCreated);
  addTearDown(cubit.close);
  await cubit.initialize();
  cubit.selectTarget('target');
  cubit.setConflictStrategy(ConflictStrategy.skip);
  expect(await cubit.fetchPreview(), true);
  return cubit;
}

Future<void> until(bool Function() predicate) async {
  for (var i = 0; i < 100; i++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('State did not settle');
}

void main() {
  test('B2 storage 503 retains choices and cached devices, invalidates preflight and exports request context', () async {
    final repository = FakeCopyEnvironment();
    final records = <Map<String, dynamic>>[];
    final cubit = CopyConfigCubit(repository, batchId: 'b2-batch', scope: CopyScope.batchAllAssets, pollInterval: Duration.zero, diagnostic: records.add);
    addTearDown(cubit.close);
    await cubit.initialize();
    cubit.selectTarget('target');
    cubit.setConflictStrategy(ConflictStrategy.skip);
    expect(await cubit.fetchPreview(), true);
    final previous = List.of(cubit.state.devices);
    records.clear();
    repository.readDevices = () async => throw const ApiException(message: 'private storage path', code: 'STORAGE_UNAVAILABLE', statusCode: 503, details: {'request_id': 'b2-storage-request', 'device_state': 'unknown'});
    expect(await cubit.refreshDevices(), false);
    expect(cubit.state.devices, previous);
    expect(cubit.state.sourceMediaId, 'source');
    expect(cubit.state.targetMediaId, 'target');
    expect(cubit.state.devicesFresh, false);
    expect(cubit.state.preview, isNull);
    expect(await cubit.submit(), false);
    expect(repository.createCalls, 0);
    final request = records.singleWhere((r) => r['event'] == 'copy_request_result' && r['route'] == '/api/v1/storage/devices');
    expect(request['http_status'], 503);
    expect(request['request_id'], 'b2-storage-request');
    expect(request['device_state'], 'unknown');
    expect(request['generation'], isA<int>());
    expect(request['elapsed_ms'], isNonNegative);
    expect(records.toString(), isNot(contains('private storage path')));
    repository.readDevices = null;
    expect(await cubit.refreshDevices(), true);
    expect(cubit.state.devicesFresh, true);
    expect(await cubit.fetchPreview(), true);
  });

  test('预检记录实际复制范围，便于与盒端候选集/排除原因对账', () async {
    final repository = FakeCopyEnvironment();
    final records = <Map<String, dynamic>>[];
    final cubit = CopyConfigCubit(
      repository,
      batchId: 'b4-scope-batch',
      scope: CopyScope.filteredAssets,
      filter: const {'filter_schema_version': 'gallery-filter-v1', 'keep_state': 'keep'},
      pollInterval: Duration.zero,
      diagnostic: records.add,
    );
    addTearDown(cubit.close);
    await cubit.initialize();
    cubit.selectTarget('target');
    cubit.setConflictStrategy(ConflictStrategy.skip);
    expect(await cubit.fetchPreview(), true);

    final scope = records.singleWhere((record) => record['event'] == 'copy_preflight_scope');
    expect(scope['scope'], 'filtered_assets');
    expect(scope['selection_present'], isFalse);
    expect(scope['filter_field_count'], greaterThan(0));
    expect(scope['project_id'], 'b4-scope-batch');
  });
  test('a preflight for another source never enables Start', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    repository.storage.add(b3Device('different-source', source: true, target: false));
    repository.makePreview = (draft) async =>
        repository.previewFor(CopyRequestDraft(batchId: draft.batchId, scope: draft.scope, sourceMediaId: 'different-source', targetMediaId: draft.targetMediaId, conflictStrategy: draft.conflictStrategy, reviewExport: draft.reviewExport));
    expect(await cubit.fetchPreview(), false);
    expect(cubit.state.invalidationReason, CopyPreflightInvalidation.planInconsistent);
    expect(await cubit.submit(), false);
    expect(repository.createCalls, 0);
  });

  test('preflight read-only target evidence blocks creation even when the last device list allowed it', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    repository.makePreview = (draft) async {
      final previous = repository.storage[1];
      repository.storage[1] = b3Device('target', target: false, reasons: ['COPY_TARGET_READ_ONLY']);
      final result = repository.previewFor(draft);
      repository.storage[1] = previous;
      return result;
    };
    expect(await cubit.submit(), false);
    expect(cubit.state.invalidationReason, CopyPreflightInvalidation.targetUnavailable);
    expect(repository.createCalls, 0);
  });

  test('confirmed source failure invalidates promptly while the parallel device read is pending', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    final slow = Completer<CopyDeviceList>();
    repository.readDevices = () => slow.future;
    repository.readSource = () async => throw const ApiException(message: '', code: 'COPY_SOURCE_NOT_PRESENT', statusCode: 409);
    expect(await cubit.refreshDevices(), false);
    expect(cubit.state.invalidationReason, CopyPreflightInvalidation.sourceOffline);
    expect(cubit.state.preview, isNull);
    slow.complete(CopyDeviceList(devices: repository.storage));
  });

  test('disconnect during metadata read is detected even before the session signal arrives', () async {
    final repository = FakeCopyEnvironment();
    var available = true;
    final cubit = await ready(repository, available: () => available);
    final slow = Completer<CopyDeviceList>();
    repository.readDevices = () => slow.future;
    final refresh = cubit.refreshDevices();
    available = false;
    slow.complete(CopyDeviceList(devices: repository.storage));
    expect(await refresh, false);
    expect(cubit.state.sessionAvailable, false);
    expect(cubit.state.preview, isNull);
    expect(await cubit.submit(), false);
  });

  test('routine token issuance cannot mix a different binding into a confirmed preview or POST', () async {
    final repository = FakeCopyEnvironment();
    var issued = 0;
    repository.readSource = () async => SourceBinding(sourceMediaId: 'source', displayName: 'source', token: 'issued-${++issued}', expiresAt: DateTime.now().add(const Duration(minutes: 2)), verifiedReadOnly: true);
    final cubit = await ready(repository);
    final confirmed = cubit.state.sourceBindingToken;
    await cubit.refreshDevices();
    expect(cubit.state.sourceBindingToken, confirmed);
    expect(cubit.state.preflightStatus, CopyPreflightStatus.valid);
    expect(await cubit.submit(), true);
    expect(repository.createdDraft!.sourceBindingToken, confirmed);
    expect(repository.drafts.last.sourceBindingToken, confirmed);
    expect(repository.createCalls, 1);
    expect(issued, greaterThan(3));
  });

  test('background during initialization detaches old reads and resumes initialization', () async {
    final repository = FakeCopyEnvironment();
    final gate = Completer<CopyDeviceList>();
    repository.readDevices = () => gate.future;
    final cubit = CopyConfigCubit(repository, batchId: 'b', scope: CopyScope.batchAllAssets, pollInterval: Duration.zero);
    addTearDown(cubit.close);
    final old = cubit.initialize();
    await until(() => repository.deviceCalls == 1);
    cubit.setPageActive(false);
    repository.readDevices = null;
    cubit.setPageActive(true);
    await until(() => cubit.state.copyReady);
    gate.complete(const CopyDeviceList(devices: []));
    await old;
    expect(cubit.state.devices, isNotEmpty);
    expect(cubit.state.loadingDevices, false);
  });

  test('authoritative preference version drift invalidates a confirmed token', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    repository.preferenceVersion++;
    await cubit.refreshDevices();
    expect(cubit.state.preview, isNull);
    expect(cubit.state.invalidationReason, CopyPreflightInvalidation.configurationChanged);
    expect(await cubit.submit(), false);
    expect(await cubit.fetchPreview(), true);
    expect(cubit.state.preferencesVersion, 2);
  });

  test('external copy preferences signal invalidates the current configuration', () async {
    final repository = FakeCopyEnvironment(), bus = AppDataChangeBus();
    final cubit = CopyConfigCubit(repository, batchId: 'b', scope: CopyScope.batchAllAssets, dataChanges: bus, pollInterval: Duration.zero);
    addTearDown(cubit.close);
    addTearDown(bus.dispose);
    await cubit.initialize();
    cubit.selectTarget('target');
    cubit.setConflictStrategy(ConflictStrategy.skip);
    await cubit.fetchPreview();
    bus.publish({AppDataResource.copyPreferences});
    await until(() => cubit.state.preview == null);
    expect(cubit.state.invalidationReason, CopyPreflightInvalidation.configurationChanged);
    expect(await cubit.submit(), false);
  });

  test('刷新采纳服务端偏好后创建不再重复保存一次(v10 问题 7)', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    repository.preferenceVersion = 2;
    repository.preferencePolicy = PairPolicy.jpegOnly;
    await cubit.refreshDevices();
    expect(cubit.state.pairPolicy, PairPolicy.jpegOnly);
    expect(cubit.state.preferencesVersion, 2);
    expect(cubit.state.preview, isNull, reason: '偏好变化应使旧预检失效');

    expect(await cubit.fetchPreview(), true);
    expect(await cubit.submit(), true);
    expect(repository.savedVersions, isEmpty, reason: '采纳的是服务端已知值，创建时不得重复写偏好');
  });

  test('diagnostic failure cannot bypass invalidation and does not receive raw exception text', () async {
    final repository = FakeCopyEnvironment();
    final entries = <Map<String, dynamic>>[];
    final cubit = CopyConfigCubit(
      repository,
      batchId: 'b',
      scope: CopyScope.batchAllAssets,
      pollInterval: Duration.zero,
      diagnostic: (entry) {
        entries.add(entry);
        throw StateError('diagnostic disk full');
      },
    );
    addTearDown(cubit.close);
    await cubit.initialize();
    cubit.selectTarget('target');
    cubit.setConflictStrategy(ConflictStrategy.skip);
    await cubit.fetchPreview();
    repository.makePreview = (_) async => throw const ApiException(message: 'private payload', code: 'COPY_TARGET_NOT_PRESENT', statusCode: 409);
    expect(await cubit.submit(), false);
    expect(entries.toString(), contains('COPY_TARGET_NOT_PRESENT'));
    expect(entries.toString(), isNot(contains('private payload')));
    expect(cubit.state.preview, isNull);
    expect(repository.createCalls, 0);
  });

  test('an old second-preview completion cannot release a newer POST latch', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    final gate = Completer<CopyPreview>(), response = repository.previewFor(cubit.state.draft);
    repository.makePreview = (_) => gate.future;
    final old = cubit.submit();
    await until(() => repository.previewCalls == 2);
    cubit.selectTarget('other-target');
    repository.makePreview = null;
    expect(await cubit.fetchPreview(), true);
    repository.pendingCreate = Completer<CopyJobSummary>();
    final current = cubit.submit();
    await until(() => repository.createCalls == 1);
    gate.complete(response);
    expect(await old, false);
    expect(cubit.state.submitting, true);
    expect(await cubit.submit(), false);
    repository.pendingCreate!.complete(const CopyJobSummary(copyJobId: 'current-job', state: 'queued', eventSeq: 0));
    expect(await current, true);
    expect(repository.createCalls, 1);
  });

  test('draft pair policy choice never hits the server; only a created job persists it (v10 问题 7)', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    // 草稿期选择：立即生效于本地状态，不触发任何写盘。
    cubit.setPairPolicy(PairPolicy.jpegOnly);
    expect(cubit.state.pairPolicy, PairPolicy.jpegOnly);
    expect(repository.savedVersions, isEmpty, reason: '退出/预检/取消预检都不得保存持久偏好');
    expect(cubit.state.canFetchPreview, true, reason: '草稿选择不阻塞重新预检');
    expect(cubit.state.preview, isNull, reason: '配置变化使旧预检失效');

    // 重新预检后创建成功 → 以草稿最新选择原子保存一次。
    expect(await cubit.fetchPreview(), true);
    expect(await cubit.submit(), true);
    expect(repository.createCalls, 1);
    expect(repository.savedVersions, [1], reason: '只在创建成功后保存一次');
    expect(repository.createdDraft?.pairPolicy, PairPolicy.jpegOnly);
    expect(cubit.state.preferencesVersion, 2);
    expect(cubit.state.pairPolicy, PairPolicy.jpegOnly);
  });

  test('创建失败时不保存持久偏好', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    repository.makePreview = (_) async => throw const ApiException(message: 'COPY_PREVIEW_EXPIRED', code: 'COPY_PREVIEW_EXPIRED', statusCode: 409);
    cubit.setPairPolicy(PairPolicy.both);
    expect(await cubit.fetchPreview(), false, reason: '预检失败即无法创建');
    expect(await cubit.submit(), false);
    expect(repository.createCalls, 0);
    expect(repository.savedVersions, isEmpty, reason: '创建未成功不得保存偏好');
    expect(cubit.state.pairPolicy, PairPolicy.both, reason: '草稿选择保留在本地状态');
  });

  test('创建后偏好保存失败不影响任务创建结果，草稿选择保留', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    cubit.setPairPolicy(PairPolicy.both);
    repository.savePolicy = (value, version) async => throw const ApiException(message: '网络连接失败', code: 'NETWORK_UNREACHABLE', statusCode: 0);
    expect(await cubit.fetchPreview(), true);
    expect(await cubit.submit(), true);
    expect(repository.createCalls, 1);
    expect(cubit.state.submitted, true);
    expect(cubit.state.createdJob, isNotNull);
    expect(cubit.state.pairPolicy, PairPolicy.both, reason: '草稿选择不因保存失败被回滚');
    expect(cubit.state.error, isNull, reason: '偏好是便利设置，失败不当作任务错误');
  });

  test('re-preflight cancels the expiry of the discarded preview', () async {
    final repository = FakeCopyEnvironment()..previewLifetime = const Duration(milliseconds: 100);
    final cubit = await ready(repository);
    repository.previewLifetime = const Duration(minutes: 1);
    final fresh = repository.previewFor(cubit.state.draft), gate = Completer<CopyPreview>();
    repository.makePreview = (_) => gate.future;
    final fetching = cubit.fetchPreview();
    await until(() => repository.previewCalls == 2);
    await Future<void>.delayed(const Duration(milliseconds: 140));
    gate.complete(fresh);
    expect(await fetching, true);
    expect(cubit.state.preflightStatus, CopyPreflightStatus.valid);
  });

  test('a source binding not verified read-only cannot authorize a preview', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    repository.verifiedReadOnly = false;
    await cubit.refreshDevices();
    expect(cubit.state.canFetchPreview, false);
    expect(await cubit.submit(), false);
    expect(cubit.state.invalidationReason, CopyPreflightInvalidation.bindingChanged);
    expect(repository.createCalls, 0);
  });

  for (final source in [true, false]) {
    test('authoritative ${source ? 'source' : 'target'} unplug invalidates preview and blocks POST', () async {
      final repository = FakeCopyEnvironment();
      final cubit = await ready(repository);
      repository.storage[source ? 0 : 1] = b3Device(source ? 'source' : 'target', source: source, target: !source, online: false);
      await cubit.refreshDevices();
      expect(cubit.state.preview, isNull);
      expect(cubit.state.preflightStatus, CopyPreflightStatus.invalidated);
      expect(cubit.state.submissionBlockReason, contains(source ? '相机卡已断开' : '目标 U 盘已断开'));
      expect(await cubit.submit(), false);
      expect(repository.createCalls, 0);
      expect(cubit.state.targetMediaId, 'target');
      repository.storage[source ? 0 : 1] = b3Device(source ? 'source' : 'target', source: source, target: !source);
      await cubit.refreshDevices();
      expect(cubit.state.preflightStatus, CopyPreflightStatus.needsRecheck);
      expect(cubit.state.preflightNotice, '设备已恢复，请重新预检后开始复制。');
      expect(await cubit.submit(), false);
      expect(await cubit.fetchPreview(), true);
      expect(await cubit.submit(), true);
      expect(repository.createCalls, 1);
    });
  }

  test('missing selected target is not silently replaced by another available disk', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    repository.storage.removeAt(1);
    await cubit.refreshDevices();
    expect(cubit.state.targetMediaId, 'target');
    expect(cubit.state.submissionBlockReason, contains('目标 U 盘已断开'));
    expect(await cubit.submit(), false);
    expect(repository.createCalls, 0);
  });

  test('network failure marks device data stale, never fabricates an unplug', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    repository.readDevices = () async => throw const SocketException('network');
    expect(await cubit.refreshDevices(), false);
    expect(cubit.state.devicesFresh, false);
    expect(cubit.state.devices.every((d) => d.online), true);
    expect(cubit.state.preflightNotice, contains('状态暂时无法确认'));
    expect(cubit.state.preflightNotice, isNot(contains('拔')));
    expect(await cubit.submit(), false);
    repository.readDevices = null;
    await cubit.refreshDevices();
    expect(cubit.state.preview, isNull);
    expect(cubit.state.preflightStatus, CopyPreflightStatus.needsRecheck);
  });

  for (final code in ['COPY_SOURCE_NOT_PRESENT', 'COPY_TARGET_NOT_PRESENT', 'COPY_TARGET_READ_ONLY', 'UNKNOWN_CONFLICT']) {
    test('submit failure $code clears old token instead of leaving Start enabled', () async {
      final repository = FakeCopyEnvironment();
      final cubit = await ready(repository);
      repository.makePreview = (_) async => throw ApiException(message: code, code: code, statusCode: 409);
      expect(await cubit.submit(), false);
      expect(cubit.state.preview, isNull);
      expect(cubit.state.submissionBlockReason, isNotNull);
      expect(repository.createCalls, 0);
      repository.makePreview = null;
      await cubit.refreshDevices();
      expect(cubit.state.preview, isNull);
      expect(await cubit.fetchPreview(), true);
      expect(cubit.state.error, isNull);
    });
  }

  for (final change in ['conflict', 'target', 'scope', 'review', 'embed', 'pair']) {
    test('$change change rejects an already in-flight preview', () async {
      final repository = FakeCopyEnvironment();
      final cubit = await ready(repository);
      final response = repository.previewFor(cubit.state.draft);
      final gate = Completer<CopyPreview>();
      repository.makePreview = (_) => gate.future;
      final loading = cubit.fetchPreview();
      await until(() => repository.previewCalls == 2);
      switch (change) {
        case 'conflict':
          cubit.setConflictStrategy(ConflictStrategy.keepBoth);
        case 'target':
          cubit.selectTarget('other-target');
        case 'scope':
          cubit.setScope(CopyScope.recognizedAssets);
        case 'review':
          cubit.setReviewExportEnabled(true);
        case 'embed':
          cubit.setEmbedReviewMetadata(false);
        case 'pair':
          cubit.setPairPolicy(PairPolicy.both);
      }
      gate.complete(response);
      expect(await loading, false);
      expect(cubit.state.preview, isNull);
      expect(await cubit.submit(), false);
      expect(repository.createCalls, 0);
    });
  }

  test('binding changes during the second preview cannot submit the old draft', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    final response = repository.previewFor(cubit.state.draft), gate = Completer<CopyPreview>();
    repository.makePreview = (_) => gate.future;
    final submitting = cubit.submit();
    await until(() => repository.previewCalls == 2);
    repository.storage.add(b3Device('new-source', source: true, target: false));
    repository.sourceId = 'new-source';
    repository.bindingToken = 'binding-new';
    await cubit.refreshDevices();
    gate.complete(response);
    expect(await submitting, false);
    expect(cubit.state.invalidationReason, CopyPreflightInvalidation.bindingChanged);
    expect(cubit.state.preview, isNull);
    expect(repository.createCalls, 0);
  });

  test('final device read detects unplug while the second preflight was running', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository);
    final response = repository.previewFor(cubit.state.draft), gate = Completer<CopyPreview>();
    repository.makePreview = (_) => gate.future;
    final submitting = cubit.submit();
    await until(() => repository.previewCalls == 2);
    repository.storage[1] = b3Device('target', online: false);
    gate.complete(response);
    expect(await submitting, false);
    expect(repository.createCalls, 0);
    expect(cubit.state.submissionBlockReason, contains('目标 U 盘已断开'));
  });

  test('refresh requests coalesce and stale old-session reads cannot overwrite recovery', () async {
    final repository = FakeCopyEnvironment(), sessions = StreamController<void>.broadcast(sync: true);
    var available = true;
    final cubit = await ready(repository, sessions: sessions.stream, available: () => available);
    addTearDown(sessions.close);
    final gate = Completer<CopyDeviceList>();
    repository.readDevices = () => gate.future;
    final before = repository.deviceCalls;
    final first = cubit.refreshDevices(), second = cubit.refreshDevices();
    expect(identical(first, second), true);
    expect(repository.deviceCalls, before + 1);
    available = false;
    sessions.add(null);
    expect(cubit.state.preview, isNull);
    final blockedCalls = repository.deviceCalls;
    await cubit.refreshDevices();
    expect(repository.deviceCalls, blockedCalls);
    repository.readDevices = null;
    available = true;
    sessions.add(null);
    await until(() => cubit.state.devicesFresh);
    gate.complete(CopyDeviceList(devices: [b3Device('source', source: true, target: false)]));
    expect(await first, false);
    expect(cubit.state.targetDevice?.online, true);
    expect(cubit.state.preflightStatus, CopyPreflightStatus.needsRecheck);
  });

  test('preview expiry fires without another tap and auto rechecks', () async {
    final repository = FakeCopyEnvironment()..previewLifetime = const Duration(milliseconds: 70);
    final cubit = await ready(repository);
    final oldToken = cubit.state.preview!.previewToken;
    repository.previewLifetime = const Duration(minutes: 1);
    await until(() => cubit.state.preview?.previewToken != oldToken && cubit.state.preflightStatus == CopyPreflightStatus.valid);
    expect(cubit.state.preflightStatus, CopyPreflightStatus.valid);
    expect(cubit.state.preview, isNotNull);
    expect(await cubit.submit(), true);
    expect(repository.createCalls, 1);
  });

  test('visible polling stops in background and requires a new preview after returning', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository, poll: const Duration(milliseconds: 20));
    final initial = repository.deviceCalls;
    await until(() => repository.deviceCalls > initial);
    cubit.setPageActive(false);
    final paused = repository.deviceCalls;
    await Future<void>.delayed(const Duration(milliseconds: 65));
    expect(repository.deviceCalls, paused);
    expect(cubit.state.preview, isNull);
    cubit.setPageActive(true);
    await until(() => repository.deviceCalls > paused && cubit.state.devicesFresh);
    expect(cubit.state.preflightStatus, CopyPreflightStatus.needsRecheck);
    expect(await cubit.submit(), false);
  });

  test('successful POST arriving after disconnect remains a single persisted job', () async {
    final repository = FakeCopyEnvironment()..pendingCreate = Completer<CopyJobSummary>();
    final saved = <String>[];
    var available = true;
    final cubit = await ready(repository, available: () => available, onCreated: (job) async => saved.add(job.copyJobId));
    final submitting = cubit.submit();
    await until(() => repository.createCalls == 1);
    available = false;
    cubit.sessionChanged();
    repository.pendingCreate!.complete(const CopyJobSummary(copyJobId: 'posted-job', state: 'queued', eventSeq: 0));
    expect(await submitting, true);
    expect(saved, ['posted-job']);
    expect(cubit.state.submitted, true);
    expect(await cubit.submit(), false);
    expect(repository.createCalls, 1);
  });

  test('后台轮询静默刷新不再翻转 refreshingDevices（2026-11-17 按钮闪烁）', () async {
    final repository = FakeCopyEnvironment();
    final cubit = await ready(repository, poll: const Duration(milliseconds: 10));
    final before = repository.deviceCalls;
    await until(() => repository.deviceCalls > before);
    expect(cubit.state.refreshingDevices, false, reason: '后台轮询不得让「重新检测设备」按钮每轮灰一下并切换文案');

    // 手动刷新仍然给即时反馈；与在途读合并时也点亮标志。
    final gate = Completer<CopyDeviceList>();
    repository.readDevices = () => gate.future;
    final manual = cubit.refreshDevices();
    await until(() => cubit.state.refreshingDevices);
    gate.complete(CopyDeviceList(devices: List.of(repository.storage)));
    expect(await manual, true);
    expect(cubit.state.refreshingDevices, false);
    expect(cubit.state.preview, isNotNull, reason: '无变化的静默刷新不得销毁有效预检');
  });

  test('空间不足的预检结论不被周期设备刷新静默洗掉（现场演示反馈）', () async {
    final repository = FakeCopyEnvironment();
    var failWithSpace = true;
    repository.makePreview = (draft) async {
      if (failWithSpace) {
        throw const ApiException(message: 'insufficient', code: 'COPY_INSUFFICIENT_SPACE', statusCode: 422);
      }
      return repository.previewFor(draft);
    };
    final cubit = CopyConfigCubit(repository, batchId: 'batch', scope: CopyScope.batchAllAssets, pollInterval: const Duration(milliseconds: 5), canUseDevice: () => true);
    addTearDown(cubit.close);
    await cubit.initialize();
    cubit.selectTarget('target');
    cubit.setConflictStrategy(ConflictStrategy.skip);
    expect(await cubit.fetchPreview(), false);
    expect(cubit.state.invalidationReason, CopyPreflightInvalidation.insufficientSpace);
    expect(cubit.state.preflightNotice, contains('空间不足'));

    // 允许周期设备刷新跑几轮：空间不足不在豁免清除列表，提示必须原样保留。
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(repository.deviceCalls, greaterThan(0));
    expect(cubit.state.invalidationReason, CopyPreflightInvalidation.insufficientSpace, reason: '盘还是那块盘，刷新不能把空间不足结论冲成「设备已恢复」');
    expect(cubit.state.preflightNotice, contains('空间不足'));

    // 用户换小批次后重新预检成功，提示才消失。
    failWithSpace = false;
    expect(await cubit.fetchPreview(), true);
    expect(cubit.state.invalidationReason, isNull);
    expect(cubit.state.preflightNotice, isNull);
  });
}
