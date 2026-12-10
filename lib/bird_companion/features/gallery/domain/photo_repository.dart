import 'dart:async';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/scene_models.dart';
import 'package:aves/bird_companion/core/models/batch_tag_action.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';

enum PhotoCacheScope { none, complete, partial }

class PhotoQueryProgress {
  const PhotoQueryProgress({
    required this.scannedCount,
    required this.matchedCount,
    this.complete = false,
    this.fromCache = false,
    this.previewItems,
    this.projectVersion,
    this.multiBirdCount,
    this.unknownBirdCount,
    this.multiBirdMessage,
  });

  final int scannedCount;
  final int matchedCount;
  final bool complete;
  final bool fromCache;
  final int? projectVersion;

  final int? multiBirdCount, unknownBirdCount;
  final String? multiBirdMessage;

  /// The first visible batch of matches, before the remaining pages finish.
  final List<PhotoSummary>? previewItems;
}

class PhotoQueryCancellationToken {
  PhotoQueryCancellationToken({this.isCurrent});

  final bool Function()? isCurrent;
  final _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted || isCurrent?.call() == false;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  void throwIfCancelled() {
    if (isCancelled) throw const PhotoQueryCancelled();
  }
}

class PhotoQueryCancelled implements Exception {
  const PhotoQueryCancelled();
}

/// A scan/page cannot be merged with a different project snapshot. The caller
/// may retry from the first page, retaining the greatest observed version.
class PhotoSnapshotChanged implements Exception {
  const PhotoSnapshotChanged(this.requiredVersion, {this.receivedVersion});
  final int? requiredVersion, receivedVersion;
  @override
  String toString() => '照片列表已变化，请重新读取。';
}

/// Explicit refresh/reconnect must bypass a completed local candidate scan,
/// while keeping ordinary filter switching and shared reads reusable.
abstract interface class PhotoFreshQueryRepository {
  Future<PhotoPage> freshPage(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken});
}

typedef PhotoQueryProgressCallback = void Function(PhotoQueryProgress progress);

class PhotoPage {
  const PhotoPage({
    required this.items,
    required this.hasMore,
    this.nextCursor,
    this.fromCache = false,
    this.cachedAt,
    this.resultComplete = true,
    this.cacheScope = PhotoCacheScope.none,
    this.scannedCount = 0,
    this.matchedCount,
    this.cachedCounts,
    this.projectVersion,
    this.multiBirdCount,
    this.unknownBirdCount,
    this.multiBirdMessage,
  });
  final List<PhotoSummary> items;
  final bool hasMore;
  final String? nextCursor;
  final bool fromCache;
  final DateTime? cachedAt;
  final bool resultComplete;
  final PhotoCacheScope cacheScope;
  final int scannedCount;
  final int? matchedCount;
  final PhotoCachedCounts? cachedCounts;
  final int? projectVersion;
  final int? multiBirdCount, unknownBirdCount;
  final String? multiBirdMessage;
}

/// Counts of known cached photos, never authoritative whole-project totals.
class PhotoCachedCounts {
  const PhotoCachedCounts({required this.recognized, required this.needsReview, required this.filtered, required this.kept, required this.discarded});
  final int recognized, needsReview, filtered, kept, discarded;
}

abstract interface class PhotoCachedQueryRepository {
  PhotoPage? cachedPage(String projectId, PhotoQuery query);
}

class BatchOperationOutcome {
  const BatchOperationOutcome({required this.succeededIds, this.failed = const {}, this.queued = false, this.projectVersion, this.conflict = false, this.currentProjectVersion, this.errorCode});
  final List<String> succeededIds;
  final Map<String, String> failed;
  final bool queued;
  final int? projectVersion;
  final bool conflict;
  final int? currentProjectVersion;
  final String? errorCode;

  factory BatchOperationOutcome.fromResponse(List<String> ids, Map<String, dynamic> response) {
    final version = ProtocolValidation.optionalNonNegativeInt(response, 'version');
    if (version == null) throw const ProtocolCompatibilityException('version', '批量回包缺少项目版本');
    final result = BatchTagActionResult.fromResponse(ids, response);
    return BatchOperationOutcome(succeededIds: result.succeededIds, failed: result.failed, projectVersion: version);
  }

  Map<String, dynamic> toReceipt() => {
    'version': projectVersion,
    'succeeded_ids': succeededIds,
    'failed': [
      for (final entry in failed.entries) {'file_id': entry.key, 'reason': entry.value},
    ],
  };
}

/// Captures device identity across the project read and its batch mutation.
abstract interface class ProjectBatchReviewRepository {
  Future<int> readProjectVersion(String projectId);
  Future<BatchOperationOutcome> reviewBatch(String projectId, List<String> ids, String operation, {Object? value});
}

abstract interface class PhotoRepository {
  Future<PhotoPage> page(String batchId, PhotoQuery query);
  Future<List<SceneSummary>> scenes(String batchId);
  Future<List<SpeciesCandidate>> searchSpecies(String query);

  /// [version] is the project CAS; it must never come from PhotoSummary.version.
  Future<BatchOperationOutcome> batchOperation(
    String batchId,
    List<String> ids,
    String operation, {
    required int version,
    Object? value,
  });
}

/// Optional App-internal capability for long-running local gallery queries.
/// This does not add to or change the birdbox-v1 network contract.
abstract interface class PhotoQueryExecutionRepository {
  Future<PhotoPage> pageWithProgress(
    String batchId,
    PhotoQuery query, {
    PhotoQueryProgressCallback? onProgress,
    PhotoQueryCancellationToken? cancellationToken,
  });

  Future<void> invalidateLocalQueries(String batchId, {Iterable<AppDataChange> changes = const []});
}
