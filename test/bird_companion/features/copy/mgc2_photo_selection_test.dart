import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/features/copy/data/copy_api.dart';
import 'package:aves/bird_companion/features/copy/data/copy_repository_impl.dart';
import 'package:aves/bird_companion/features/gallery/domain/gallery_copy_scope.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import '../gallery/mgc2_support.dart';

void main() {
  late ApiClient client;
  late CopyApi api;
  late MgcEnvironment env;
  final requests = <RequestOptions>[];
  final sentAssets = <String>{};
  int projectVersion = 50, manifestReads = 0;
  bool current = true, missing = false, duplicate = false, stalePhoto = false, changedManifest = false;
  void Function()? afterManifest;
  setUp(() {
    env = MgcEnvironment();
    projectVersion = 50;
    manifestReads = 0;
    current = true;
    missing = duplicate = stalePhoto = changedManifest = false;
    afterManifest = null;
    requests.clear();
    sentAssets.clear();
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          Map<String, dynamic> data;
          if (options.path.endsWith('/current')) {
            data = {'project_id': 'project', 'created_at': '2026-12-10T08:00:00+08:00', 'version': projectVersion};
          } else if (options.path.endsWith('/copy-assets')) {
            manifestReads++;
            data = {
              'batch_id': 'project',
              'manifest_revision': changedManifest && manifestReads > 1 ? 8 : 7,
              'items': [
                {'file_id': 'pair', 'asset_id': 'shared-raw-jpeg', 'photo_version': stalePhoto ? 13 : 12},
                if (!missing) {'file_id': duplicate ? 'pair' : 'truncated', 'asset_id': 'shared-raw-jpeg', 'photo_version': 12},
              ],
              'next_cursor': null,
            };
            afterManifest?.call();
          } else if (options.path.endsWith('/chunks')) {
            sentAssets.addAll(((options.data as Map)['asset_ids'] as List).cast<String>());
            data = {};
          } else if (options.path.endsWith('/seal')) {
            data = {'selection_id': 'frozen', 'asset_count': sentAssets.length};
          } else {
            data = {'session_id': 'session'};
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
    await env.close();
  });

  test('MGC2 full multi copy freezes manifest-mapped unique assets and disables continuous expansion', () async {
    final args = await galleryCopyArgsForQuery(batchId: 'project', query: const PhotoQuery(multiBirdOnly: true), photos: env.repo, copies: CopyRepositoryImpl(api), isCurrent: () => current, deviceId: 'box-a', enableSmartFollow: true);
    expect(args.scope, 'selected_assets');
    expect(args.selectionId, 'frozen');
    expect(args.selectionPhotoCount, 1);
    expect(args.filter, isNull);
    expect(args.enableSmartFollow, isFalse);
    expect(sentAssets, {'shared-raw-jpeg'});
    expect(requests.where((r) => r.method == 'POST').every((r) => !r.path.contains('copy-jobs')), isTrue);
  });

  test('MGC2 an explicit partial choice resolves only those photos and never adds other matches', () async {
    final result = await api.createPhotoSelection('project', [mgcPhoto('pair')], projectVersion: 50, isCurrent: () => current);
    expect(result.assetCount, 1);
    expect(sentAssets, {'shared-raw-jpeg'});
  });

  for (final failure in ['missing', 'duplicate', 'photo-version', 'manifest-version', 'project-version', 'scope']) {
    test('MGC2 $failure during manifest verification cannot create a copy selection', () async {
      switch (failure) {
        case 'missing':
          missing = true;
        case 'duplicate':
          duplicate = true;
        case 'photo-version':
          stalePhoto = true;
        case 'manifest-version':
          changedManifest = true;
        case 'project-version':
          afterManifest = () => projectVersion = 51;
        case 'scope':
          afterManifest = () => current = false;
      }
      await expectLater(api.createPhotoSelection('project', [mgcPhoto('pair'), mgcPhoto('truncated')], projectVersion: 50, isCurrent: () => current), throwsA(isA<StateError>()));
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
    });
  }

  test('MGC2 incomplete/cached enumeration cannot authorize copying all multi photos', () async {
    env.photos.load = (_) async => PhotoPage(items: [mgcPhoto('pair')], hasMore: false, projectVersion: 50, fromCache: true, resultComplete: false);
    await expectLater(
      galleryCopyArgsForQuery(batchId: 'project', query: const PhotoQuery(multiBirdOnly: true), photos: env.repo, copies: CopyRepositoryImpl(api), isCurrent: () => current),
      throwsA(anyOf(isA<StateError>(), isA<PhotoSnapshotChanged>())),
    );
    expect(requests, isEmpty);
  });

  test('MGC2 multi cannot be serialized as gallery-filter-v1', () {
    expect(() => const PhotoQuery(multiBirdOnly: true).toCopyFilterV1(), throwsStateError);
    expect(const PhotoQuery().parameters.containsKey('bird_count_min'), isFalse);
    expect(const PhotoQuery(multiBirdOnly: true).parameters.containsKey('bird_count_min'), isFalse);
  });
}
