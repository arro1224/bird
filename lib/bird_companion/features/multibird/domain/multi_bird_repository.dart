import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'multi_bird_models.dart';

enum MultiBirdReadSource { remote, cache, unsupported, offlineUnavailable }

class MultiBirdReadResult {
  const MultiBirdReadResult({required this.source, this.snapshot, this.capabilities, this.cachedAt, this.refreshError, this.cachePersisted = false});
  final MultiBirdReadSource source;
  final MultiBirdSnapshot? snapshot;
  final MultiBirdCapabilities? capabilities;
  final DateTime? cachedAt;
  final ApiException? refreshError;
  final bool cachePersisted;
  bool get isStale => source == MultiBirdReadSource.cache;
  bool get isConfirmedNoBird => source == MultiBirdReadSource.remote && snapshot?.isNoBird == true;
}

class MultiBirdSessionChanged implements Exception {
  const MultiBirdSessionChanged();
}

class MultiBirdSessionUnavailable implements Exception {
  const MultiBirdSessionUnavailable();
}

class MultiBirdStaleSnapshot implements Exception {
  const MultiBirdStaleSnapshot();
}

class MultiBirdPhotoVersionChanged implements Exception {
  const MultiBirdPhotoVersionChanged(this.expected, this.actual);
  final int expected, actual;
}

abstract interface class MultiBirdRepository {
  Future<MultiBirdCapabilities> capabilities({bool forceRefresh = false});
  Future<MultiBirdReadResult> read(String projectId, String fileId, {bool forceRefresh = false, int? expectedPhotoVersion});
  Future<void> invalidateProject(String deviceId, String projectId, {int? minimumProjectVersion});
  void resetForSessionChange();
  Future<void> dispose();
}
