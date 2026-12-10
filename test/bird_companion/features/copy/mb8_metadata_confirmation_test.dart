import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/features/copy/presentation/copy_metadata_page.dart';
import 'package:flutter_test/flutter_test.dart';
import '../smart_follow/finish/metadata_fixtures.dart' show MetadataStore;

class MetadataApi extends ApiClient {
  Map<String, dynamic> shown = {
    'preview_id': 'preview',
    'preview_token': 'token',
    'expires_at': '2099-01-01T00:00:00Z',
    'target_media_id': 'target',
    'target_display_name': '摄影备份盘',
    'state': 'ready',
    'child_job_count': 1,
    'updatable_asset_count': 1,
    'updatable_file_count': 2,
    'unchanged_count': 0,
    'blocked_count': 0,
    'conflict_count': 0,
    'estimated_bytes': 200,
    'write_mode': 'xmp_csv',
    'requires_partial_confirmation': false,
    'blocked_reasons': <String>[],
  };
  Map<String, dynamic>? latest;
  final creates = <Object?>[];
  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? queryParameters, Map<String, String>? headers}) async {
    if (path.endsWith('copy-capabilities')) return {'metadata_export_ready': true};
    if (path.endsWith('metadata-update-context')) return {'context_type': 'copy_job', 'copy_job_id': 'copy'};
    if (path.endsWith('metadata-update-availability')) return {'available': true, 'updatable_asset_count': 1};
    return latest ?? shown;
  }

  @override
  Future<Map<String, dynamic>> post(String path, {Object? data, String? idempotencyKey, Map<String, String>? headers}) async {
    if (path.endsWith('/preview')) return shown;
    creates.add(data);
    return {'update_id': 'update', 'state': 'queued'};
  }
}

void main() {
  late MetadataApi api;
  late CopyMetadataController controller;
  setUp(() {
    api = MetadataApi();
    controller = CopyMetadataController(client: api, storage: MetadataStore(), copyJobId: 'copy', deviceKey: 'box', currentKey: () => 'box', expectedTargetMediaId: 'target');
  });
  tearDown(() async {
    controller.dispose();
    await api.dispose();
  });
  Future<void> prepare() async {
    await controller.refresh();
    await controller.prepare();
  }

  test('reading, recognizing and previewing never silently create a metadata update', () async {
    await prepare();
    expect(controller.canConfirm, true);
    expect(api.creates, isEmpty);
    await controller.refresh();
    expect(api.creates, isEmpty);
    await controller.confirm();
    expect(api.creates, hasLength(1));
    expect((api.creates.single as Map)['export_options'], CopyMetadataController.exportOptions);
    expect((api.creates.single as Map)['explicit_export_opt_in'], true);
    expect((api.creates.single as Map).containsKey('subjects'), false);
  });
  for (final entry in <String, Object?>{
    'write_mode': 'embed',
    'updatable_asset_count': 2,
    'child_job_count': 2,
    'conflict_count': 1,
    'unchanged_count': 1,
    'requires_partial_confirmation': true,
    'target_media_id': 'other',
    'target_display_name': '另一块盘',
    'estimated_bytes': 300,
    'blocked_reasons': <String>['新阻止原因'],
    'state': 'failed',
  }.entries) {
    test('changed ${entry.key} needs a fresh explicit preview even if file count and token are unchanged', () async {
      await prepare();
      api.latest = {...api.shown, entry.key: entry.value};
      await controller.confirm();
      expect(api.creates, isEmpty);
      expect(controller.preview, isNull);
      expect(controller.partialConsent, false);
    });
  }
  test('missing expiry or non-ready state cannot be confirmed', () async {
    api.shown.remove('expires_at');
    await prepare();
    expect(controller.canConfirm, false);
    api.shown['expires_at'] = '2099-01-01T00:00:00Z';
    api.shown['state'] = 'building';
    await controller.prepare();
    expect(controller.canConfirm, false);
  });
  test('preview target must match the known copied target', () async {
    api.shown['target_media_id'] = 'other';
    await prepare();
    expect(controller.canConfirm, false);
    await controller.confirm();
    expect(api.creates, isEmpty);
  });
  test('same-key address ABA invalidates the old metadata confirmation controller', () async {
    await prepare();
    api.configure(Uri.parse('http://other.local'));
    api.configure(Uri.parse('http://original.local'));
    expect(controller.canConfirm, false);
    await controller.confirm();
    expect(api.creates, isEmpty);
  });
}
