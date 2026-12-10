import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_endpoints.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_api.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';
import 'mb4_support.dart';

void main() {
  late Dio dio;
  late ApiClient client;
  late MultiBirdApi api;
  final requests = <RequestOptions>[];
  late Map<String, dynamic> body;
  late int status;
  setUp(() {
    requests.clear();
    body = {};
    status = 200;
    dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          final response = Response<Map<String, dynamic>>(requestOptions: options, statusCode: status, data: body);
          if (status >= 400) {
            handler.reject(DioException(requestOptions: options, response: response, type: DioExceptionType.badResponse));
          } else {
            handler.resolve(response);
          }
        },
      ),
    );
    client = ApiClient(dio: dio)
      ..configure(Uri.parse('http://fixture-box.local'))
      ..setSession(accessToken: 'synthetic-fixture-token');
    api = MultiBirdApi(client);
  });
  tearDown(() async {
    await client.dispose();
  });

  test('capabilities use the existing authenticated client and preserve unrelated fields', () async {
    body = fixtureValue('capabilities_supported');
    final result = await api.capabilities();
    expect(result.snapshot, isTrue);
    expect(requests.single.path, ApiEndpoints.recognitionCapabilities);
    expect(requests.single.headers['X-Api-Version'], 'v1');
    expect(requests.single.headers['Authorization'], 'Bearer synthetic-fixture-token');
  });
  test('only an R0 404 is translated to missing capability', () async {
    status = 404;
    body = {'error_code': 'NOT_FOUND', 'error_message': 'fixture missing route'};
    expect((await api.capabilities()).unsupportedReason, MultiBirdUnsupportedReason.endpointMissing);
  });
  for (final code in [401, 403, 503]) {
    test('R0 $code remains an error', () async {
      status = code;
      body = {'error_code': 'FIXTURE_ERROR', 'error_message': 'fixture'};
      await expectLater(api.capabilities(), throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', code)));
    });
  }
  test('N1 encodes the whole file ID as one path segment and unwraps its data', () async {
    body = {'data': fixtureValue('snapshot_four_targets')};
    final result = await api.snapshot('folder/name 照片?#%');
    expect(requests.single.path, '${ApiEndpoints.apiV1Prefix}/files/${Uri.encodeComponent('folder/name 照片?#%')}/bird-recognition');
    expect(result.subjects, hasLength(4));
    expect(requests.single.method, 'GET');
  });
  test('an N1 404 after advertised support is not an empty or unsupported snapshot', () async {
    status = 404;
    body = {'error_code': 'FILE_NOT_FOUND', 'error_message': 'fixture missing file'};
    await expectLater(api.snapshot('missing'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FILE_NOT_FOUND')));
  });
  test('an old one-result payload is rejected by N1 rather than expanded into multiple birds', () async {
    body = {
      'data': {'num_birds': 6, 'top5': []},
    };
    await expectLater(api.snapshot('legacy'), throwsA(isA<ProtocolCompatibilityException>()));
  });
  test('N3 is an authenticated read-only POST with an encoded project and exact snapshot body', () async {
    body = fixtureValue('summary_page_mixed');
    final page = await api.summaries('project/中文?#%', expectedProjectVersion: 30, fileIds: ['test-file', 'missing-file', 'old-file']);
    final request = requests.single;
    expect(request.path, '${ApiEndpoints.apiV1Prefix}/projects/${Uri.encodeComponent('project/中文?#%')}/bird-recognition-summaries/query');
    expect(request.method, 'POST');
    expect(request.data, {
      'file_ids': ['test-file', 'missing-file', 'old-file'],
      'expected_project_version': 30,
    });
    expect(request.headers['Authorization'], 'Bearer synthetic-fixture-token');
    expect(page.items, hasLength(3));
  });
  test('an N3 404 after advertised support remains an error', () async {
    status = 404;
    body = {'error_code': 'MULTIBIRD_UNSUPPORTED', 'error_message': 'fixture route missing'};
    await expectLater(api.summaries('project', expectedProjectVersion: 30, fileIds: ['photo']), throwsA(isA<ApiException>()));
  });
  test('N2 uses its own encoded subject path and identical idempotency aliases', () async {
    final request = intentFor();
    body = {'data': receiptFor(request).toJson()};
    await api.decide(request);
    await api.decide(request);
    expect(requests.first.path, ApiEndpoints.multiBirdDecision('test-file', request.subjectId));
    expect(ApiEndpoints.multiBirdDecision('file/?#', 'subject/?#'), contains('${Uri.encodeComponent('file/?#')}/bird-recognition/subjects/${Uri.encodeComponent('subject/?#')}'));
    expect(requests.first.headers['X-Idempotency-Key'], request.key);
    expect(requests.first.headers['Idempotency-Key'], request.key);
    expect(requests.last.data, request.body);
    expect(requests.last.headers['X-Idempotency-Key'], request.key);
  });
  test('N4 uses fixed history query and parses subject events', () async {
    body = fixtureValue('history_second_page');
    final page = await api.history('test-file', after: 1, through: 2, pageSize: 20);
    expect(page.items.single.ordinal, 2);
    expect(requests.single.queryParameters, {'after_event_seq': 1, 'through_event_seq': 2, 'page_size': 20});
  });
}
