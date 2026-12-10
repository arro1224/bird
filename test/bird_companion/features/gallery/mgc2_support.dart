import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/features/gallery/data/multibird_gallery_api.dart';
import 'package:aves/bird_companion/features/gallery/data/multibird_gallery_repository.dart';
import 'package:aves/bird_companion/features/gallery/domain/multibird_gallery_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_summaries.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../nov18_repair_test_support.dart';
import '../multibird/mb6_support.dart';

PhotoSummary mgcPhoto(String id, {int version = 12, String keep = 'pending'}) =>
    PhotoSummary(id: id, filename: '$id.JPG', format: 'JPEG', preview: const PreviewRef(), analysisState: AnalysisState.completed, version: version, keepState: keep, rating: const RatingResult(totalScore: 4.7));

class MgcPhotos extends Fake implements PhotoRepository, ProjectBatchReviewRepository {
  List<PhotoSummary> items = [mgcPhoto('single'), mgcPhoto('pair', keep: 'keep'), mgcPhoto('truncated', keep: 'featured')];
  final queries = <PhotoQuery>[];
  List<SpeciesCandidate> aliases = [];
  int version = 50;
  Future<PhotoPage> Function(PhotoQuery)? load;
  @override
  Future<PhotoPage> page(String batchId, PhotoQuery query) async {
    queries.add(query);
    if (load != null) return load!(query);
    final offset = int.tryParse(query.cursor ?? '') ?? 0;
    final next = offset + query.pageSize;
    return PhotoPage(items: items.skip(offset).take(query.pageSize).toList(), hasMore: next < items.length, nextCursor: next < items.length ? '$next' : null, projectVersion: version);
  }

  @override
  Future<List<SpeciesCandidate>> searchSpecies(String query) async => aliases;
  @override
  Future<int> readProjectVersion(String projectId) async => version;
}

class MgcSummaries extends Fake implements MultiBirdRepository, MultiBirdSummaries {
  final requests = <Map<String, int>>[];
  final counts = <String, int>{'single': 1, 'pair': 2, 'truncated': 1};
  final unknown = <String, MultiBirdSummaryAvailability>{};
  bool support = true;
  MultiBirdReadSource source = MultiBirdReadSource.remote;
  Future<void> Function(Map<String, int>)? beforeRead;
  @override
  Future<bool?> summarySupport() async => support;
  @override
  Future<MultiBirdSummaryResult> summaries(String projectId, {required int expectedProjectVersion, required Map<String, int> photoVersions, bool forceRefresh = false}) async {
    requests.add(Map.of(photoVersions));
    await beforeRead?.call(photoVersions);
    return MultiBirdSummaryResult(source: source, items: {for (final e in photoVersions.entries) e.key: summary(e.key, e.value)});
  }

  MultiBirdSummary summary(String id, int version) {
    final s = summaryFor(id, version, count: counts[id] ?? 2, truncated: id == 'truncated');
    if (!unknown.containsKey(id)) return s;
    return MultiBirdSummary.fromJson({
      ...s.toJson(),
      'availability': unknown[id]!.wireValue,
      'photo_version': unknown[id] == MultiBirdSummaryAvailability.notFound ? null : version,
      for (final k in ['recognition_revision', 'snapshot_version', 'candidate_count', 'total_detected_count', 'truncated', 'primary_subject_id', 'primary_display_species']) k: null,
    });
  }
}

class MgcApi extends MultibirdGalleryApi {
  MgcApi(super.client);
  MultibirdGalleryCapabilities caps = const MultibirdGalleryCapabilities(summaries: true);
  Object? capabilityError;
  int capReads = 0;
  final cursors = <String?>[];
  Future<PhotoPage> Function(PhotoQuery, String?, int?, int)? load;
  @override
  Future<MultibirdGalleryCapabilities> capabilities() async {
    capReads++;
    if (capabilityError != null) throw capabilityError!;
    return caps;
  }

  @override
  Future<PhotoPage> page(String project, PhotoQuery query, {required String device, required MultibirdGalleryCapabilities capabilities, String? cursor, int? version, int alreadyLoaded = 0}) async {
    cursors.add(cursor);
    return load!(query, cursor, version, alreadyLoaded);
  }
}

class MgcEnvironment {
  final client = ApiClient()..configure(Uri.parse('http://synthetic-box.local'));
  final cache = RepairMemoryCache();
  final photos = MgcPhotos();
  final summaries = MgcSummaries();
  String device = 'box-a';
  bool connected = true;
  late final api = MgcApi(client);
  late final repo = MultibirdGalleryRepository(legacy: photos, summaries: summaries, api: api, cache: cache, deviceId: () => device, connected: () => connected);
  Future<void> close() => client.dispose();
}
