import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_summaries.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../nov18_navigation_test_support.dart';
import 'mb6_support.dart';

class MB6GalleryDependencies extends B4Dependencies {
  final _photos = MB6GalleryPhotos();
  final _summaries = MB6GallerySummaries();
  @override
  MB6GalleryPhotos get photoRepository => _photos;
  @override
  MB6GallerySummaries get multiBirdRepository => _summaries;
}

class MB6GalleryPhotos extends B4Photos {
  List<PhotoSummary> items = [
    for (var i = 0; i < 3; i++)
      PhotoSummary(id: 'photo-$i', filename: 'DSC_$i.jpg', format: 'JPEG', preview: const PreviewRef(), analysisState: AnalysisState.completed, keepState: 'pending', version: 12, rating: const RatingResult(totalScore: 4.7)),
  ];
  bool hasMore = false;
  @override
  Future<PhotoPage> page(String batchId, PhotoQuery query) async => PhotoPage(items: items, hasMore: hasMore, nextCursor: hasMore ? 'next' : null, projectVersion: 30);
}

class MB6GallerySummaries extends Fake implements MultiBirdRepository, MultiBirdSummaries {
  bool supported = true, fail = false;
  MultiBirdReadSource source = MultiBirdReadSource.remote;
  MultiBirdSummary Function(String file, int version)? item;
  @override
  Future<bool?> summarySupport() async => supported;
  @override
  Future<MultiBirdSummaryResult> summaries(String projectId, {required int expectedProjectVersion, required Map<String, int> photoVersions, bool forceRefresh = false}) async {
    if (fail) throw StateError('synthetic unavailable');
    return MultiBirdSummaryResult(
      source: source,
      items: {
        for (final e in photoVersions.entries)
          e.key:
              item?.call(e.key, e.value) ??
              summaryFor(
                e.key,
                e.value,
                count: e.key == 'photo-0'
                    ? 4
                    : e.key == 'photo-2'
                    ? 0
                    : 1,
              ),
      },
    );
  }
}
