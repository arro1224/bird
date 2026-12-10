import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../contracts/multibird_gallery_contract_validator.dart';

/// Read-only endpoint verification. Token is read from the environment only.
/// This cannot attest physical hardware, model correctness or target disk writes.
Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf(name);
    return i < 0 || i + 1 >= args.length ? null : args[i + 1];
  }

  final url = option('--url'), project = option('--project'), device = option('--device'), report = option('--report');
  final token = Platform.environment['BIRDBOX_ACCEPTANCE_TOKEN'];
  if (url == null || project == null || device == null || report == null || token == null || token.isEmpty) {
    stderr.writeln('Required: --url --project --device --report and BIRDBOX_ACCEPTANCE_TOKEN (never put a real token on the command line).');
    exitCode = 64;
    return;
  }
  final base = Uri.tryParse(url);
  if (base == null || !['http', 'https'].contains(base.scheme) || base.host.isEmpty || base.userInfo.isNotEmpty || base.hasQuery || base.hasFragment) {
    stderr.writeln('Invalid base URL');
    exitCode = 64;
    return;
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  final checks = <String>[], errors = <String>[];
  var origin = 'provided_endpoint_not_hardware_attested';
  var observed = 0;
  int? version, globalCount;
  final ids = <String>[];
  try {
    Future<Map<String, dynamic>> request(String method, String path, {Map<String, dynamic>? body, Map<String, dynamic>? query, bool extended = false}) async {
      final target = base.resolve(path).replace(queryParameters: query?.map((k, v) => MapEntry(k, v.toString())));
      final r = await client.openUrl(method, target).timeout(const Duration(seconds: 15));
      r.followRedirects = false;
      r.headers.set('Authorization', 'Bearer $token');
      r.headers.set('X-Api-Version', 'v1');
      if (extended) r.headers.set('X-BirdBox-Multibird-Gallery', galleryContractVersion);
      if (body != null) {
        r.headers.contentType = ContentType.json;
        r.write(jsonEncode(body));
      }
      final response = await r.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw HttpException('HTTP ${response.statusCode}');
      }
      final text = await utf8.decoder.bind(response).join().timeout(const Duration(seconds: 15));
      if (text.length > 16000000) throw const FormatException('Response exceeds acceptance budget');
      return Map<String, dynamic>.from(jsonDecode(text) as Map);
    }

    final health = await request('GET', '/health');
    if ((health['data'] as Map?)?['data_origin'] == 'synthetic_contract_lab') origin = 'synthetic_loopback_http_not_real_box';
    final validator = MultiBirdGalleryContractValidator(Directory.current);
    final caps = await request('GET', '/api/v1/recognition-capabilities');
    final capErrors = validator.validate('CapabilitiesResponse', caps);
    if (capErrors.isNotEmpty) throw const FormatException('Invalid capabilities');
    final data = Map<String, dynamic>.from(caps['data'] as Map);
    final extension = data['multibird_gallery'] as Map?;
    if (extension?['contract_version'] != galleryContractVersion || extension?['list_filter'] != true) throw const FormatException('Server list filter is not advertised; use App N3 scan acceptance');
    checks.add('capability_and_independent_extension');
    String? cursor;
    Map<String, dynamic>? originMeta;
    final cursors = <String>{};
    for (var page = 0; page < 1000; page++) {
      final query = <String, dynamic>{'bird_count_min': 2, 'page_size': 60, 'sort': 'captured_at_desc', 'cursor': ?cursor, 'expected_project_version': ?version};
      final response = await request('GET', '/api/v1/projects/${Uri.encodeComponent(project)}/files', query: query, extended: true);
      final context = <String, dynamic>{
        'capabilities': caps,
        'request': {
          'project_id': project,
          'headers': {'X-Api-Version': 'v1', galleryContractHeader: galleryContractVersion},
          'query': query,
        },
        'seen_file_ids': List.of(ids),
        if (cursor != null) 'cursor_origin': originMeta,
      };
      final invalid = validator.validate('GalleryPageResponse', response, context: context);
      if (invalid.isNotEmpty) throw const FormatException('Invalid list scope/count/pagination');
      final result = Map<String, dynamic>.from(response['data'] as Map), meta = Map<String, dynamic>.from(result['multibird_gallery'] as Map);
      if (meta['device_id'] != device) throw const FormatException('Device identity mismatch');
      version ??= result['version'] as int;
      originMeta ??= meta;
      final rows = (result['items'] as List).cast<Map>();
      if (rows.isNotEmpty) {
        final summaries = await request('POST', '/api/v1/projects/${Uri.encodeComponent(project)}/bird-recognition-summaries/query', body: {'file_ids': rows.map((p) => p['file_id']).toList(), 'expected_project_version': version});
        final summary = Map<String, dynamic>.from(summaries['data'] as Map);
        if (summary['device_id'] != device || summary['project_id'] != project || summary['project_version'] != version) throw const FormatException('N3 scope mismatch');
        final items = (summary['items'] as List).cast<Map>();
        if (items.length != rows.length || items.map((s) => s['file_id']).toSet().length != rows.length) throw const FormatException('N3 membership mismatch');
        for (final photo in rows) {
          final s = Map<String, dynamic>.from(items.singleWhere((s) => s['file_id'] == photo['file_id']));
          if (s['photo_version'] != photo['version'] || validator.classify(s) != 'multi') throw const FormatException('N3 version or classification mismatch');
        }
      }
      ids.addAll(rows.map((p) => p['file_id'] as String));
      observed = ids.length;
      globalCount = (meta['project_counts'] as Map?)?['multibird_photo_count'] as int?;
      if (result['has_more'] != true) {
        checks.addAll(['complete_filtered_enumeration', 'N3_membership_and_versions', 'snapshot_pagination_and_photo_counts']);
        break;
      }
      cursor = result['next_cursor'] as String;
      if (!cursors.add(cursor)) throw const FormatException('Repeated cursor');
      if (page == 999) throw const FormatException('Enumeration budget exceeded');
    }
  } catch (e) {
    errors.add('HTTP acceptance failed (${e.runtimeType}); inspect the device without sharing credentials.');
  } finally {
    client.close(force: true);
  }
  final value = {
    'schema_version': 1,
    'data_origin': origin,
    'http_read_checks_passed': errors.isEmpty,
    'real_hardware_verified': false,
    'model_accuracy_verified': false,
    'target_disk_verified': false,
    'copy_jobs_created': 0,
    'project_version': version,
    'filtered_photo_count': observed,
    'project_multibird_photo_count': globalCount,
    'photo_ids_sha256': sha256.convert(utf8.encode(jsonEncode(ids..sort()))).toString(),
    'checks': checks,
    'errors': errors,
  };
  final file = File(report);
  await file.parent.create(recursive: true);
  await file.writeAsString('${const JsonEncoder.withIndent('  ').convert(value)}\n');
  stdout.writeln(jsonEncode({'passed': errors.isEmpty, 'origin': origin, 'photos': observed, 'real_hardware_verified': false}));
  if (errors.isNotEmpty) exitCode = 1;
}
