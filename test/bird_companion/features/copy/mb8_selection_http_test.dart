import 'dart:async';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/features/copy/data/copy_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ApiClient client;
  late CopyApi api;
  final requests = <RequestOptions>[];
  final assets = <String>{};
  Completer<void>? manifestGate;
  bool wrongCount = false;
  setUp(() {
    requests.clear();
    assets.clear();
    manifestGate = null;
    wrongCount = false;
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          requests.add(options);
          Map<String, dynamic> data;
          if (options.path.contains('copy-assets')) {
            await manifestGate?.future;
            data = {'manifest_revision': 7};
          } else if (options.path.endsWith('/chunks')) {
            assets.addAll(((options.data as Map)['asset_ids'] as List).cast<String>());
            data = {};
          } else if (options.path.endsWith('/seal')) {
            data = {'selection_id': 'selection', 'asset_count': wrongCount ? 99 : assets.length};
          } else {
            data = {'session_id': 'opaque/session?#'};
          }
          handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'data': data}));
        },
      ),
    );
    client = ApiClient(dio: dio)..configure(Uri.parse('http://synthetic-box.local'));
    api = CopyApi(client);
  });
  tearDown(() async {
    await client.dispose();
  });
  test('repeated photo asset IDs are sent once and never expanded into subject IDs', () async {
    final result = await api.createSelection('project', ['photo', 'photo', 'other'], clientRevision: 12);
    expect(result.assetCount, 2);
    expect(assets, {'photo', 'other'});
    expect((requests.last.data as Map)['expected_unique_count'], 2);
    expect(requests.where((r) => r.path.endsWith('/chunks')).single.data, {
      'chunk_index': 0,
      'asset_ids': ['photo', 'other'],
    });
  });
  test('selection input is immutable while the manifest read is pending', () async {
    manifestGate = Completer<void>();
    final ids = ['original'];
    final work = api.createSelection('project', ids, clientRevision: 1);
    await pumpEventQueue();
    ids
      ..clear()
      ..add('unexpected');
    manifestGate!.complete();
    await work;
    expect(assets, {'original'});
  });
  test('opaque project and session IDs are encoded as path segments', () async {
    await api.createSelection('project/? 中文', ['photo'], clientRevision: 1);
    expect(requests.first.path, contains(Uri.encodeComponent('project/? 中文')));
    expect(requests.last.path, contains(Uri.encodeComponent('opaque/session?#')));
  });
  test('address ABA during manifest read prevents mutation on the new session', () async {
    manifestGate = Completer<void>();
    final work = api.createSelection('project', ['photo'], clientRevision: 1);
    await pumpEventQueue();
    client.configure(Uri.parse('http://other.local'));
    client.configure(Uri.parse('http://synthetic-box.local'));
    final expectation = expectLater(work, throwsA(isA<ApiException>().having((e) => e.code, 'code', 'COPY_SESSION_CHANGED')));
    manifestGate!.complete();
    await expectation;
    expect(requests, hasLength(1));
  });
  test('sealed snapshot count must equal unique source asset count', () async {
    wrongCount = true;
    await expectLater(api.createSelection('project', ['photo'], clientRevision: 1), throwsA(isA<ProtocolCompatibilityException>()));
  });
  for (final ids in <List<String>>[
    [],
    [''],
    [' photo'],
  ]) {
    test('invalid selection IDs are rejected before HTTP: $ids', () async {
      await expectLater(api.createSelection('project', ids, clientRevision: 1), throwsArgumentError);
      expect(requests, isEmpty);
    });
  }
}
