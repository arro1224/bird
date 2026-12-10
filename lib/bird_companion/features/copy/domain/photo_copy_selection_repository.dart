import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'copy_models.dart';

/// Resolves photo identities through a versioned manifest before freezing assets.
abstract interface class PhotoCopySelectionRepository {
  Future<CopySelectionSnapshot> createPhotoSelection(String projectId, List<PhotoSummary> photos, {required int projectVersion, required bool Function() isCurrent});
}
