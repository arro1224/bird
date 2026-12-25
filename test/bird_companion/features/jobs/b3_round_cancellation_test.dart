import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aves/bird_companion/core/models/job_models.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/storage/diagnostic_storage.dart';
import 'package:aves/bird_companion/features/jobs/data/job_api.dart';
import 'package:aves/bird_companion/features/jobs/data/job_repository_impl.dart';
import 'package:aves/bird_companion/features/jobs/presentation/job_center_cubit.dart';
import 'package:aves/bird_companion/features/jobs/presentation/job_detail_cubit.dart';
import 'package:aves/bird_companion/core/network/event_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

const id = 'analysis-b3';
Map<String, dynamic> summary({String jobId = id, String state = 'cancelled', int version = 4}) => {
  'job_id': jobId,
  'job_type': 'analysis',
  'job_state': state,
  'workflow_stage': 'analyzing',
  'source_project_id': 'project-b3',
  'progress': .3,
  'total_count': 10,
  'finished_count': 3,
  'failed_count': 0,
  'skipped_count': 0,
  'version': version,
  'available_actions': state == 'running' ? ['cancel'] : ['delete'],
};
Map<String, dynamic> receipt({String state = 'cancelled'}) => {
  'contract_version': 'round-cancellation-v1',
  'analysis_job_id': id,
  'import_job_id': 'import-b3',
  'state': state,
  'safe_boundary_required': true,
  'pending_worker_job_ids': [],
  'pending_follow_session_ids': [],
  'pending_copy_job_ids': [],
  'in_flight_follow_files': 0,
};

void main() {
  test('B3 old capability 404 remains pending, disables deletion and never probes the missing round endpoint', () async {
    final client = Client()..capError = const ApiException(message: 'old board', statusCode: 404);
    addTearDown(client.dispose);
    final api = JobApi(client);
    for (var i = 0; i < 3; i++) {
      final job = await api.detail(id);
      expect(job.pendingCancellation, true);
      expect(job.roundCancellationState, RoundCancellationState.unsupported);
      expect(job.cancellationPollable, false);
      expect(job.canDelete, false);
    }
    expect(client.capReads, 1);
    expect(client.roundReads, 0);
  });

  test('B3 explicit no capability support remains unsupported', () async {
    final client = Client()..capability = {'round_cancellation': false};
    addTearDown(client.dispose);
    expect((await JobApi(client).detail(id)).roundCancellationState, RoundCancellationState.unsupported);
  });

  test('B3 actual data=null envelope is no record, not proof of a safe stop', () async {
    final dio = Dio()..httpClientAdapter = _EnvelopeAdapter();
    final client = ApiClient(dio: dio)..configure(Uri.parse('http://127.0.0.1:8080'));
    addTearDown(client.dispose);
    final job = await JobApi(client).detail(id);
    expect(job.pendingCancellation, true);
    expect(job.roundCancellationState, RoundCancellationState.noRecord);
    expect(job.cancellationPollable, false);
  });

  test('B3 stopping and a later explicit safe boundary converge even at the same job version', () async {
    final client = Client()..round = receipt(state: 'stopping');
    addTearDown(client.dispose);
    final api = JobApi(client);
    final stopping = await api.detail(id);
    expect(stopping.roundStopping, true);
    expect(stopping.pendingCancellation, true);
    expect(stopping.canDelete, false);
    client.round = receipt();
    final stopped = await api.detail(id);
    expect(stopped.roundCancellationState, RoundCancellationState.confirmed);
    expect(stopped.pendingCancellation, false);
    expect(stopped.canDelete, true);
    expect(stopped.canReplace(stopping), true);
    await api.detail(id);
    expect(client.roundReads, 2, reason: 'Only confirmed evidence may be cached.');
  });

  for (final field in ['pending_worker_job_ids', 'pending_follow_session_ids', 'pending_copy_job_ids', 'in_flight_follow_files', 'safe_boundary_required', 'analysis_job_id', 'contract_version']) {
    test('B3 invalid or still-active $field prevents a safe-stop claim', () async {
      final value = switch (field) {
        'in_flight_follow_files' => 1,
        'safe_boundary_required' => false,
        'analysis_job_id' => 'another-round',
        'contract_version' => 'unknown-contract',
        _ => ['still-active'],
      };
      final client = Client()..round = {...receipt(), field: value};
      addTearDown(client.dispose);
      final job = await JobApi(client).detail(id);
      expect(job.pendingCancellation, true);
      expect(job.roundCancellationState, RoundCancellationState.unconfirmed);
    });
  }

  test('B3 incomplete cancelled receipt cannot confirm workers stopped', () async {
    final client = Client()..round = {'analysis_job_id': id, 'contract_version': 'round-cancellation-v1', 'state': 'cancelled'};
    addTearDown(client.dispose);
    expect((await JobApi(client).detail(id)).pendingCancellation, true);
  });

  test('B3 round endpoint 404 stops repeated probing while preserving manual confirmation', () async {
    final client = Client()..roundError = const ApiException(message: '', statusCode: 404);
    addTearDown(client.dispose);
    final api = JobApi(client);
    expect((await api.detail(id)).roundCancellationState, RoundCancellationState.unsupported);
    expect((await api.detail(id)).pendingCancellation, true);
    expect(client.roundReads, 1);
  });

  test('B3 temporary read failure remains pending and can recover', () async {
    final client = Client()..roundError = const ApiException(message: '', statusCode: 503);
    addTearDown(client.dispose);
    final api = JobApi(client);
    expect((await api.detail(id)).roundCancellationState, RoundCancellationState.unconfirmed);
    client.roundError = null;
    expect((await api.detail(id)).roundCancellationState, RoundCancellationState.confirmed);
  });

  test('B3 an unknown capability contract cannot grant safe-stop support', () async {
    final client = Client()..capability = {'round_cancellation': true, 'contract_version': 'future-unknown'};
    addTearDown(client.dispose);
    final job = await JobApi(client).detail(id);
    expect(job.roundCancellationState, RoundCancellationState.unconfirmed);
    expect(client.roundReads, 0);
  });

  for (final phase in ['summary', 'round']) {
    test('B3 a late $phase response from the previous device session is rejected', () async {
      final gate = Completer<void>(), entered = Completer<void>();
      final client = Client()..configure(Uri.parse('http://192.0.2.1:8080'));
      addTearDown(client.dispose);
      client.beforeRead = (path) async {
        if (phase == 'summary' ? path.endsWith('/$id') : path.endsWith('round-cancellation')) {
          entered.complete();
          await gate.future;
        }
      };
      final api = JobApi(client);
      final old = api.detail(id);
      final rejected = expectLater(old, throwsA(isA<ApiException>().having((e) => e.code, 'code', 'JOB_SESSION_CHANGED')));
      await entered.future;
      client.configure(Uri.parse('http://192.0.2.2:8080'));
      gate.complete();
      await rejected;
      client.beforeRead = null;
      client.round = receipt(state: 'stopping');
      expect((await api.detail(id)).pendingCancellation, true);
    });
  }

  test('B3 lost cancellation result keeps original body/key across repository reopen and newer progress', () async {
    final disk = Disk();
    final client = Client()
      ..job = summary(state: 'running')
      ..postError = const ApiException(message: 'response lost');
    addTearDown(client.dispose);
    var api = JobApi(client, controlStorage: disk, currentDeviceId: () => 'box-a');
    await expectLater(api.control(id, 'cancel', version: 4), throwsA(isA<ApiException>()));
    expect((await api.detail(id)).pendingCancellation, true);
    api = JobApi(client, controlStorage: disk, currentDeviceId: () => 'box-a');
    client.postError = null;
    client.job = summary();
    expect((await api.control(id, 'cancel', version: 99)).pendingCancellation, false);
    expect(client.posts.map((p) => (p.$1, p.$2['version'])).toList(), [('cancel-$id-4', 4), ('cancel-$id-4', 4)]);
    expect(disk.values, isEmpty);
  });

  test('B3 an explicit 409 retires only the refused key before a newly confirmed version', () async {
    final client = Client()..postError = const ApiException(message: '', statusCode: 409);
    addTearDown(client.dispose);
    final api = JobApi(client);
    await expectLater(api.control(id, 'cancel', version: 4), throwsA(isA<ApiException>()));
    client.postError = null;
    await api.control(id, 'cancel', version: 5);
    expect(client.posts.map((p) => p.$2['version']), [4, 5]);
  });

  test('B3 failed durable write prevents any control POST', () async {
    final client = Client();
    addTearDown(client.dispose);
    final api = JobApi(client, controlStorage: Disk()..failWrite = true, currentDeviceId: () => 'box-a');
    await expectLater(api.control(id, 'cancel', version: 4), throwsStateError);
    expect(client.posts, isEmpty);
  });

  test('B3 a control response for another job cannot acknowledge the original intent', () async {
    final client = Client()..job = summary(jobId: 'wrong-job');
    addTearDown(client.dispose);
    await expectLater(JobApi(client).control(id, 'cancel', version: 4), throwsA(isA<Exception>()));
    expect(client.roundReads, 0);
  });

  test('B3 deletion is blocked before sending DELETE while the round remains pending', () async {
    final client = Client()..round = receipt(state: 'stopping');
    addTearDown(client.dispose);
    final api = JobApi(client);
    await expectLater(api.delete(id), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'job_worker_still_stopping')));
    expect(client.deletes, 0);
    client.round = receipt();
    await api.delete(id);
    expect(client.deletes, 1);
  });

  test('B3 paged jobs use the same round evidence rules as detail', () async {
    final client = Client()..round = {};
    addTearDown(client.dispose);
    final page = await JobApi(client).page();
    expect(page.items.single.pendingCancellation, true);
    expect(page.items.single.roundCancellationState, RoundCancellationState.noRecord);
  });

  test('B3 a stale terminal summary cannot retire a newer unknown cancellation intent', () async {
    final gate = Completer<void>(), entered = Completer<void>();
    final disk = Disk();
    final client = Client()..job = summary(state: 'completed', version: 4);
    addTearDown(client.dispose);
    client.beforeRead = (_) async {
      entered.complete();
      await gate.future;
    };
    final api = JobApi(client, controlStorage: disk, currentDeviceId: () => 'box-a');
    final old = api.detail(id);
    await entered.future;
    client.postError = const ApiException(message: 'lost receipt');
    await expectLater(api.control(id, 'cancel', version: 5), throwsA(isA<ApiException>()));
    gate.complete();
    expect((await old).pendingCancellation, true);
    expect(disk.values.values.single, containsPair('version', 5));
  });

  test('B3 terminal pending cancel buttons in both job controllers only query; neither POST nor DELETE is sent', () async {
    final client = Client()..capError = const ApiException(message: '', statusCode: 404);
    addTearDown(client.dispose);
    final repository = JobRepositoryImpl(JobApi(client));
    final events = EventClient();
    final detail = JobDetailCubit(repository, events, id);
    final center = JobCenterCubit(repository);
    addTearDown(() async {
      await detail.close();
      await center.close();
      await events.dispose();
    });
    await detail.load();
    await detail.control('cancel');
    expect(await detail.delete(), false);
    await center.load();
    await center.control(id, 'cancel');
    await center.delete(id);
    expect(client.posts, isEmpty);
    expect(client.deletes, 0);
    expect(detail.state.job!.pendingCancellation, true);
    expect(center.state.jobs.single.pendingCancellation, true);
  });

  test('B3 lost non-managed cancellation immediately exposes the durable pending state to presentation', () async {
    final client = Client()
      ..job = summary(state: 'running')
      ..postError = const ApiException(message: 'ACK unknown');
    addTearDown(client.dispose);
    final repository = JobRepositoryImpl(JobApi(client));
    final events = EventClient();
    final detail = JobDetailCubit(repository, events, id);
    addTearDown(() async {
      await detail.close();
      await events.dispose();
    });
    await detail.load();
    await detail.control('cancel');
    expect(repository.cancellationPending(id), true);
    expect(detail.state.job!.pendingCancellation, true);
    expect(client.posts, hasLength(1));
  });

  test('B3 concurrent cancellations share the original POST and key', () async {
    final client = Client();
    addTearDown(client.dispose);
    final api = JobApi(client);
    final results = await Future.wait(List.generate(10, (_) => api.control(id, 'cancel', version: 4)));
    expect(results.every((job) => !job.pendingCancellation), true);
    expect(client.posts, hasLength(1));
  });

  test('B3 durable unknown intents are isolated by device even when job IDs collide', () async {
    final disk = Disk();
    final client = Client()..postError = const ApiException(message: 'unknown');
    addTearDown(client.dispose);
    var device = 'box-a';
    final api = JobApi(client, controlStorage: disk, currentDeviceId: () => device);
    await expectLater(api.control(id, 'cancel', version: 4), throwsA(isA<ApiException>()));
    device = 'box-b';
    expect(api.cancellationPending(id), false);
    await expectLater(api.control(id, 'cancel', version: 9), throwsA(isA<ApiException>()));
    expect(client.posts.map((p) => p.$2['version']), [4, 9]);
    device = 'box-a';
    expect(api.cancellationPending(id), true);
  });

  test('B3 real HTTP retains the original action identity and waits for Worker/file boundary evidence', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var workerActive = true;
    var job = summary(state: 'running');
    final actions = <(String?, Map<String, dynamic>)>[];
    final subscription = server.listen((request) async {
      Map<String, dynamic> data;
      if (request.uri.path.endsWith('feedback-capabilities')) {
        data = {'contract_version': 'feedback-20261203-v1', 'round_cancellation': true};
      } else if (request.uri.path.endsWith('round-cancellation')) {
        data = {
          ...receipt(state: workerActive ? 'stopping' : 'cancelled'),
          'pending_worker_job_ids': workerActive ? [id] : [],
          'in_flight_follow_files': workerActive ? 1 : 0,
        };
      } else if (request.method == 'POST') {
        final body = Map<String, dynamic>.from(jsonDecode(await utf8.decoder.bind(request).join()) as Map);
        actions.add((request.headers.value('X-Idempotency-Key'), body));
        job = summary(version: 5);
        data = job;
      } else {
        data = job;
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'data': data}));
      await request.response.close();
    });
    final client = ApiClient()..configure(Uri.parse('http://127.0.0.1:${server.port}'));
    addTearDown(() async {
      await client.dispose();
      await subscription.cancel();
      await server.close(force: true);
    });
    final api = JobApi(client);
    final stopping = await api.control(id, 'cancel', version: 4);
    expect(stopping.pendingCancellation, true);
    expect(stopping.roundCancellationState, RoundCancellationState.stopping);
    expect(api.cancellationPending(id), true);
    expect(actions.single.$1, 'cancel-$id-4');
    expect(actions.single.$2, {'action': 'cancel', 'version': 4});
    workerActive = false;
    final confirmed = await api.detail(id);
    expect(confirmed.roundCancellationState, RoundCancellationState.confirmed);
    expect(api.cancellationPending(id), false);
    expect(actions, hasLength(1));
  });
}

class Client extends ApiClient {
  Map<String, dynamic> job = summary(), round = receipt(), capability = {'contract_version': 'feedback-20261203-v1', 'round_cancellation': true};
  Object? capError, roundError, postError;
  int capReads = 0, roundReads = 0, deletes = 0;
  final posts = <(String?, Map<String, dynamic>)>[];
  Future<void> Function(String)? beforeRead;
  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? queryParameters, Map<String, String>? headers}) async {
    await beforeRead?.call(path);
    if (path.endsWith('feedback-capabilities')) {
      capReads++;
      if (capError != null) throw capError!;
      return capability;
    }
    if (path.endsWith('round-cancellation')) {
      roundReads++;
      if (roundError != null) throw roundError!;
      return round;
    }
    if (path == '/api/v1/jobs') {
      return {
        'items': [job],
        'has_more': false,
      };
    }
    return job;
  }

  @override
  Future<Map<String, dynamic>> post(String path, {Object? data, Map<String, String>? headers, String? idempotencyKey}) async {
    posts.add((idempotencyKey, Map<String, dynamic>.from(data! as Map)));
    if (postError != null) throw postError!;
    return job;
  }

  @override
  Future<Map<String, dynamic>> delete(String path, {Map<String, dynamic>? headers}) async {
    deletes++;
    return {};
  }
}

class Disk implements DiagnosticStorage {
  final values = <String, Object?>{};
  bool failWrite = false;
  @override
  T? read<T>(String key) => values[key] as T?;
  @override
  Future<void> write(String key, Object? value) async {
    if (failWrite) {
      throw StateError('storage unavailable');
    }
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}

class _EnvelopeAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final data = options.path.endsWith('feedback-capabilities')
        ? {'contract_version': 'feedback-20261203-v1', 'round_cancellation': true}
        : options.path.endsWith('round-cancellation')
        ? null
        : summary();
    return ResponseBody.fromString(
      jsonEncode({'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
