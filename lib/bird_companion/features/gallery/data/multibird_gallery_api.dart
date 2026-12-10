import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_endpoints.dart';
import 'package:aves/bird_companion/features/gallery/domain/multibird_gallery_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';

class MultibirdGalleryApi {
  MultibirdGalleryApi(this.client);
  final ApiClient client;
  int get generation => client.sessionGeneration;
  Future<MultibirdGalleryCapabilities> capabilities() async => MultibirdGalleryCapabilities.parse(await client.get(ApiEndpoints.recognitionCapabilities));

  Future<PhotoPage> page(String project, PhotoQuery query, {required String device, required MultibirdGalleryCapabilities capabilities, String? cursor, int? version, int alreadyLoaded = 0}) async {
    final filter = multibirdGalleryFilter(query);
    final data = await client.get(
      ApiEndpoints.photos.replaceFirst('{batchId}', Uri.encodeComponent(project)),
      headers: {'X-BirdBox-Multibird-Gallery': multibirdGalleryVersion},
      queryParameters: {
        for (final e in filter.entries)
          if (e.value != null && !(e.value is List && (e.value as List).isEmpty) && e.value != false) e.key: e.value,
        'page_size': query.pageSize,
        'sort': query.sort,
        'cursor': ?cursor,
        'expected_project_version': ?version,
      },
    );
    return parseMultibirdGalleryPage(data, device: device, project: project, query: query, capabilities: capabilities, version: version, alreadyLoaded: alreadyLoaded);
  }
}
