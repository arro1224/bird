import 'dart:convert';
import 'dart:io';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/features/gallery/data/multibird_gallery_api.dart';
import 'package:aves/bird_companion/features/gallery/domain/multibird_gallery_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> map(Object? raw) => Map<String, dynamic>.from(raw! as Map);
Map<String, dynamic> clone(Object? raw) => map(jsonDecode(jsonEncode(raw)));

void main() {
  final fixture = map(jsonDecode(File('test/contracts/multibird-gallery-v1/fixtures.json').readAsStringSync()));
  final cases = (fixture['cases'] as List).map(map).toList();
  Map<String, dynamic> example(String id) => clone(cases.firstWhere((e) => e['id'] == id));
  final caps = MultibirdGalleryCapabilities.parse(map(map(example('page_first')['context'])['capabilities'])['data'] as Map<String, dynamic>);

  for (final c in cases.where((e) => e['schema'] == 'CapabilitiesResponse')) {
    test('MGC2 runtime capability ${c['id']}', () {
      MultibirdGalleryCapabilities action() => MultibirdGalleryCapabilities.parse(map(map(c['value'])['data']));
      if (c['valid'] == true) {
        expect(action, returnsNormally);
      } else {
        expect(action, throwsA(isA<ProtocolCompatibilityException>()));
      }
    });
  }
  for (final c in cases.where((e) => e['schema'] == 'GalleryPageResponse' && e['valid'] == true && map(map(map(e['context'])['request'])['query'])['bird_count_min'] == 2)) {
    test('MGC2 runtime response ${c['id']}', () {
      final ctx = map(c['context']), request = map(map(c['context'])['request']);
      final query = PhotoQuery.fromJson(map(request['query']));
      final capabilities = MultibirdGalleryCapabilities.parse(map(map(ctx['capabilities'])['data']));
      final page = parseMultibirdGalleryPage(
        map(map(c['value'])['data']),
        device: 'test-box-a',
        project: 'test-project',
        query: query,
        capabilities: capabilities,
        version: map(request['query'])['expected_project_version'] as int?,
        alreadyLoaded: (ctx['seen_file_ids'] as List? ?? []).length,
      );
      expect(page.projectVersion, 50);
    });
  }

  test('MGC2 real HTTP uses the explicit opt-in header, stable version, and repeated tag keys', () async {
    final dio = Dio();
    final requests = <RequestOptions>[];
    final data = clone(map(example('page_empty_complete')['value'])['data']);
    (data['multibird_gallery'] as Map)['applied_filter'] = multibirdGalleryFilter(const PhotoQuery(multiBirdOnly: true, tags: [' 湿地 ', 'A']));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'data': data}));
        },
      ),
    );
    final client = ApiClient(dio: dio)
      ..configure(Uri.parse('http://synthetic-box.local'))
      ..setSession(accessToken: 'synthetic-session');
    addTearDown(client.dispose);
    final api = MultibirdGalleryApi(client);
    await api.page(
      'test-project',
      const PhotoQuery(multiBirdOnly: true, tags: [' 湿地 ', 'A']),
      device: 'test-box-a',
      capabilities: caps,
      version: 50,
    );
    final request = requests.single;
    expect(request.headers['X-BirdBox-Multibird-Gallery'], multibirdGalleryVersion);
    expect(request.headers['X-Api-Version'], 'v1');
    expect(request.headers['Authorization'], 'Bearer synthetic-session');
    expect(request.uri.queryParametersAll['tags'], ['a', '湿地']);
    expect(request.uri.queryParameters['expected_project_version'], '50');
    expect(request.data, isNull);
  });

  for (final field in ['version', 'items', 'has_more', 'next_cursor', 'multibird_gallery']) {
    test('MGC2 missing response $field is never silently defaulted', () {
      final data = clone(map(example('page_first')['value'])['data'])..remove(field);
      expect(() => parseMultibirdGalleryPage(data, device: 'test-box-a', project: 'test-project', query: const PhotoQuery(multiBirdOnly: true, pageSize: 2), capabilities: caps), throwsA(isA<ProtocolCompatibilityException>()));
    });
  }
  for (final field in ['project_photo_count', 'no_bird_photo_count', 'single_bird_photo_count', 'multibird_photo_count', 'unknown_photo_count']) {
    test('MGC2 missing statistic $field cannot become zero', () {
      final data = clone(map(example('page_first')['value'])['data']);
      ((data['multibird_gallery'] as Map)['project_counts'] as Map).remove(field);
      expect(() => parseMultibirdGalleryPage(data, device: 'test-box-a', project: 'test-project', query: const PhotoQuery(multiBirdOnly: true, pageSize: 2), capabilities: caps), throwsA(isA<ProtocolCompatibilityException>()));
    });
  }
  test('MGC2 a continuation from another project version is rejected', () {
    final data = clone(map(example('page_first')['value'])['data']);
    expect(() => parseMultibirdGalleryPage(data, device: 'test-box-a', project: 'test-project', query: const PhotoQuery(multiBirdOnly: true, pageSize: 2), capabilities: caps, version: 49), throwsA(isA<PhotoSnapshotChanged>()));
  });
}
