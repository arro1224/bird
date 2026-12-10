import 'dart:convert';
import 'dart:io';
import '../contracts/multibird_gallery_contract_validator.dart';
import 'verify_multibird_gallery_http.dart' as probe;

Map<String, dynamic> labMap(Object? value) => Map<String, dynamic>.from(value! as Map);
Map<String, dynamic> labClone(Object? value) => labMap(jsonDecode(jsonEncode(value)));

/// Explicitly synthetic loopback HTTP lab. Never a model or physical box.
class MultibirdGalleryLabServer {
  MultibirdGalleryLabServer({this.mode = 'server'}) {
    final fixtures = labMap(jsonDecode(File('$galleryFixtureDirectory/fixtures.json').readAsStringSync()));
    final example = (fixtures['cases'] as List).map(labMap).firstWhere((e) => e['id'] == 'page_multi');
    final context = labMap(example['context']);
    dataset = labClone(context['dataset']);
    capabilities = labClone(labMap(context['capabilities'])['data']);
    final rows = (dataset['rows'] as List);
    for (var i = 0; i < 115; i++) {
      final row = labClone(rows[4]);
      (row['photo'] as Map<String, dynamic>).addAll({'file_id': 'single-$i', 'filename': 'SINGLE_$i.JPG', 'captured_at': '2026-12-11T08:00:00+08:00'});
      (row['summary'] as Map)['file_id'] = 'single-$i';
      rows.add(row);
    }
    for (final row in rows.map(labMap)) {
      final photo = labMap(row['photo']);
      // Media is deliberately absent: dataset states do not claim bird photos.
      (row['photo'] as Map<String, dynamic>).addAll({'thumb_ref': null, 'preview_ref': null});
      assets[photo['file_id'] as String] = ['multi-same', 'multi-filtered'].contains(photo['file_id']) ? 'shared-raw-jpeg' : 'manifest-${photo['file_id']}';
    }
  }
  static const token = 'synthetic-lab-session';
  String mode;
  late final Map<String, dynamic> dataset, capabilities;
  final validator = MultiBirdGalleryContractValidator(Directory.current);
  final assets = <String, String>{};
  final audit = <Map<String, dynamic>>[];
  final selectedAssets = <String>{};
  final _windows = <String, ({String signature, int version, int offset})>{};
  HttpServer? _server;
  int _cursor = 0;
  int? nextListStatus;
  int get version => dataset['project_version'] as int;
  Uri get uri => Uri.parse('http://127.0.0.1:${_server!.port}');
  Future<void> start({int port = 0}) async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server!.listen((request) async {
      try {
        await _handle(request);
      } catch (_) {
        await _reply(request, 500, {'error_code': 'INTERNAL_ERROR', 'error_message': 'Synthetic lab failure'});
      }
    });
  }

  Future<void> close() async => _server?.close(force: true);
  Future<void> _reply(HttpRequest request, int status, Map<String, dynamic> value) async {
    audit.add({'method': request.method, 'path': request.uri.path, 'status': status, 'project_version': version});
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(status == 200 || status == 201 ? {'data': value} : value));
    await request.response.close();
  }

  Future<void> _error(HttpRequest r, int status, String code) => _reply(r, status, {
    'error_code': code,
    'error_message': 'Synthetic $code',
    if (status == 409) 'details': {'current_project_version': version},
  });
  void reanalyze(String file, {required int count}) {
    final row = (dataset['rows'] as List).map(labMap).firstWhere((r) => labMap(r['photo'])['file_id'] == file);
    final p = row['photo'] as Map<String, dynamic>, s = row['summary'] as Map<String, dynamic>;
    dataset['project_version'] = version + 1;
    p['version'] = (p['version'] as int) + 1;
    s.addAll({'photo_version': p['version'], 'recognition_revision': 'lab-revision-$version', 'candidate_count': count, 'total_detected_count': count, 'truncated': false});
  }

  Future<void> _handle(HttpRequest r) async {
    final path = r.uri.path;
    if (path == '/health') return _reply(r, 200, {'data_origin': 'synthetic_contract_lab', 'real_box': false});
    if (r.headers.value('authorization') != 'Bearer $token') return _error(r, 401, 'AUTH_REQUIRED');
    if (path == '/api/v1/recognition-capabilities') {
      return _reply(
        r,
        200,
        mode == 'legacy'
            ? {'multibird': null}
            : {
                for (final e in capabilities.entries)
                  if (mode != 'n3' || e.key != 'multibird_gallery') e.key: e.value,
              },
      );
    }
    if (path == '/api/v1/projects/current') return _reply(r, 200, {'project_id': 'test-project', 'name': '合成多鸟验收项目', 'created_at': '2026-12-10T08:00:00+08:00', 'version': version, 'total_files': (dataset['rows'] as List).length});
    if (path == '/api/v1/species') return _reply(r, 200, {'items': []});
    if (path.endsWith('/files')) return _list(r);
    if (path.endsWith('/bird-recognition-summaries/query')) {
      if (mode == 'legacy') return _error(r, 404, 'MULTIBIRD_GALLERY_UNSUPPORTED');
      final body = labMap(jsonDecode(await utf8.decoder.bind(r).join()));
      if (body['expected_project_version'] != version) return _error(r, 409, 'PROJECT_SNAPSHOT_CHANGED');
      final ids = (body['file_ids'] as List).cast<String>();
      if (ids.isEmpty || ids.length > 60 || ids.toSet().length != ids.length) return _error(r, 400, 'INVALID_REQUEST');
      final rows = (dataset['rows'] as List).map(labMap).toList();
      return _reply(r, 200, {
        'device_id': dataset['device_id'],
        'project_id': 'test-project',
        'project_version': version,
        'items': [for (final id in ids) rows.firstWhere((row) => labMap(row['photo'])['file_id'] == id)['summary']],
      });
    }
    if (path.endsWith('/copy-assets')) {
      return _reply(r, 200, {
        'batch_id': 'test-project',
        'manifest_revision': version,
        'items': [
          for (final row in (dataset['rows'] as List).map(labMap)) {'file_id': labMap(row['photo'])['file_id'], 'asset_id': assets[labMap(row['photo'])['file_id']], 'photo_version': labMap(row['photo'])['version']},
        ],
        'next_cursor': null,
      });
    }
    if (path.endsWith('/copy-selection-sessions')) {
      final body = labMap(jsonDecode(await utf8.decoder.bind(r).join()));
      if (body['manifest_revision'] != version) return _error(r, 409, 'PROJECT_SNAPSHOT_CHANGED');
      selectedAssets.clear();
      return _reply(r, 201, {'session_id': 'lab-selection'});
    }
    if (path.endsWith('/chunks')) {
      final body = labMap(jsonDecode(await utf8.decoder.bind(r).join()));
      selectedAssets.addAll((body['asset_ids'] as List).cast<String>());
      return _reply(r, 200, {});
    }
    if (path.endsWith('/seal')) return _reply(r, 200, {'selection_id': 'lab-sealed', 'asset_count': selectedAssets.length});
    return _error(r, 404, 'PROJECT_NOT_FOUND');
  }

  Future<void> _list(HttpRequest r) async {
    if (nextListStatus != null) {
      final status = nextListStatus!;
      nextListStatus = null;
      return _error(r, status, status == 503 ? 'GALLERY_INDEX_NOT_READY' : 'FORBIDDEN');
    }
    final q = <String, dynamic>{};
    for (final e in r.uri.queryParametersAll.entries) {
      q[e.key] = switch (e.key) {
        'tags' => e.value,
        'page_size' || 'expected_project_version' || 'bird_count_min' => int.parse(e.value.single),
        'min_score' || 'min_confidence' => double.parse(e.value.single),
        'recommended_only' => e.value.single == 'true',
        _ => e.value.single,
      };
    }
    final extended = r.headers.value('X-BirdBox-Multibird-Gallery') == galleryContractVersion;
    if (extended && mode != 'server') return _error(r, 422, 'GALLERY_FILTER_UNSUPPORTED');
    final filter = validator.normalizeFilter(q);
    final signature = jsonEncode([filter, q['sort'] ?? 'captured_at_desc', q['page_size'] ?? 60]);
    var offset = 0;
    if (q['expected_project_version'] != null && q['expected_project_version'] != version) return _error(r, 409, 'PROJECT_SNAPSHOT_CHANGED');
    if (q['cursor'] != null) {
      final window = _windows[q['cursor']];
      if (window == null) return _error(r, 410, 'GALLERY_CURSOR_EXPIRED');
      if (window.version != version) return _error(r, 409, 'PROJECT_SNAPSHOT_CHANGED');
      if (window.signature != signature) return _error(r, 400, 'CURSOR_QUERY_MISMATCH');
      offset = window.offset;
    }
    final rows = validator.matchingRows(dataset, q), size = q['page_size'] as int? ?? 60;
    final page = rows.skip(offset).take(size).map((r) => r['photo']).toList();
    final more = offset + page.length < rows.length;
    String? next;
    if (more) {
      next = 'lab-${++_cursor}';
      _windows[next] = (signature: signature, version: version, offset: offset + page.length);
    }
    return _reply(r, 200, {
      'items': page,
      'version': version,
      'has_more': more,
      'next_cursor': next,
      if (extended)
        'multibird_gallery': {
          'contract_version': galleryContractVersion,
          'classification_rule': galleryClassificationRule,
          'device_id': dataset['device_id'],
          'project_id': 'test-project',
          'project_version': version,
          'applied_filter': filter,
          'sort': q['sort'] ?? 'captured_at_desc',
          'page_size': size,
          'project_counts': validator.projectCounts(dataset),
          'matched_photo_count': rows.length,
        },
    });
  }
}

Future<void> main(List<String> args) async {
  final server = MultibirdGalleryLabServer(
    mode: args.contains('--n3-only')
        ? 'n3'
        : args.contains('--legacy')
        ? 'legacy'
        : 'server',
  );
  final index = args.indexOf('--port');
  await server.start(port: index < 0 ? 0 : int.parse(args[index + 1]));
  stdout.writeln(jsonEncode({'origin': 'synthetic_contract_lab', 'real_box': false, 'url': server.uri.toString(), 'device': server.dataset['device_id'], 'project': 'test-project', 'mode': server.mode}));
  if (args.contains('--self-check')) {
    await probe.main(['--url', server.uri.toString(), '--project', 'test-project', '--device', 'test-box-a', '--report', 'outputs/多鸟分类_补充3_验收_20261210/readonly-probe.json']);
    await server.close();
  }
  // Synthetic lab token is documented; real credentials are never consumed.
}
