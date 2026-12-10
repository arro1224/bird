import 'multi_bird_models.dart';
import 'multi_bird_repository.dart';

class MultiBirdSummaryResult {
  MultiBirdSummaryResult({required this.source, Map<String, MultiBirdSummary> items = const {}}) : items = Map.unmodifiable(items);
  final MultiBirdReadSource source;

  /// Offline reads may contain only the matching cached subset.
  final Map<String, MultiBirdSummary> items;
}

class MultiBirdSummarySnapshotChanged implements Exception {
  const MultiBirdSummarySnapshotChanged(this.projectVersion);
  final int? projectVersion;
}

/// Optional read capability; legacy repositories/fakes need not implement N3.
abstract interface class MultiBirdSummaries {
  /// null means the current offline device has no verified capability cache.
  Future<bool?> summarySupport();
  Future<MultiBirdSummaryResult> summaries(String projectId, {required int expectedProjectVersion, required Map<String, int> photoVersions, bool forceRefresh = false});
}
