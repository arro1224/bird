import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/features/copy/data/copy_api.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_job_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ApiClient client;
  late CopyApi api;
  late List<RequestOptions> calls;
  late Map<String, dynamic> payload;

  setUp(() {
    calls = [];
    payload = {};
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          calls.add(request);
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: request.method == 'DELETE' ? 204 : 200,
              data: request.method == 'DELETE' ? null : {'data': payload},
            ),
          );
        },
      ),
    );
    client = ApiClient(dio: dio)..configure(Uri.parse('http://fixture.local'));
    api = CopyApi(client);
  });
  tearDown(() => client.dispose());

  test('target summary preserves unknown capacity and an absent target', () async {
    payload = {
      'default_target_storage': {
        'media_id': 'disk',
        'label': '三星 T7',
        'online': true,
        'available_bytes': null,
      },
    };
    final storage = await api.defaultTargetStorage();
    expect(storage?.mediaId, 'disk');
    expect(storage?.label, '三星 T7');
    expect(storage?.availableBytes, isNull);
    expect(calls.single.path, '/api/v1/storage/default-target');
    payload = {'default_target_storage': null};
    expect(await api.defaultTargetStorage(), isNull);
  });

  test('safe removal requires matching success for both roles', () async {
    final hold = DateTime.now().toUtc().add(const Duration(minutes: 1));
    final devices = <String, dynamic>{
      'source': {'media_id': 'card', 'state': 'already_absent', 'safe_to_remove': true, 'keep_until': null},
      'target': {'media_id': 'disk', 'state': 'unmounted', 'safe_to_remove': true, 'keep_until': hold.toIso8601String()},
    };
    payload = {'copy_job_id': 'test', 'safe_to_remove': true, 'devices': devices};
    final result = await api.safeRemoveCompletedJob('test');
    expect(result.safeToRemove, isTrue);
    expect(result.keepUntil, hold);
    expect(calls.single.path, '/api/v1/copy-jobs/test/safe-remove');
    await expectLater(api.safeRemoveCompletedJob('another'), throwsA(isA<ProtocolCompatibilityException>()));
    devices.remove('target');
    await expectLater(api.safeRemoveCompletedJob('test'), throwsA(isA<ProtocolCompatibilityException>()));
  });

  test('copy history dismissal accepts empty 204 and keeps the copy header', () async {
    await api.hideCopyHistory('test');
    expect(calls.single.method, 'DELETE');
    expect(calls.single.path, '/api/v1/copy-jobs/test');
    expect(calls.single.headers['X-BirdBox-Protocol'], 'birdbox-copy-v1');
  });

  test('copy report allows missing fields and rejects absolute folders', () {
    final report = CopyReport.fromJson({
      'skipped_files': 5,
      'skipped_duplicate_count': 2,
      'target_device_label': '三星 T7',
      'target_folder_path': '2026/12/10',
      'estimated_copy_bytes': 120,
    });
    expect(report.skippedFiles, 5);
    expect(report.skippedDuplicateCount, 2);
    expect(report.targetDeviceLabel, '三星 T7');
    expect(report.targetFolderPath, '2026/12/10');
    expect(report.estimatedCopyBytes, 120);
    expect(CopyReport.fromJson({'target_folder_path': '/mnt/USB'}).targetFolderPath, isNull);
    expect(CopyReport.fromJson({}).skippedDuplicateCount, isNull);
  });
}
