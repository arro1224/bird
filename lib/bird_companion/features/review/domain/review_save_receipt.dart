import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/domain/review_undo_entry.dart';

/// App-only result for callers that need the authoritative photo version
/// returned by the frozen decision POST. The wire contract is unchanged.
class ReviewSaveReceipt {
  const ReviewSaveReceipt({
    this.result = const ReviewSaveResult(),
    this.authoritativeDecision,
    this.authoritativePhoto,
  });

  final ReviewSaveResult result;
  final UserDecision? authoritativeDecision;
  final PhotoSummary? authoritativePhoto;

  bool get queued => result.queued;
  bool get conflict => result.conflict;
  String? get message => result.message;

  factory ReviewSaveReceipt.fromLegacy(ReviewSaveResult result) => ReviewSaveReceipt(result: result);
}

/// Additive capability. Existing ReviewRepository.save callers remain valid.
abstract interface class AuthoritativeReviewWriter {
  Future<ReviewSaveReceipt> saveAuthoritative(
    UserDecision value, {
    String? projectId,
  });
}

abstract interface class AiSpeciesRestorer {
  Future<ReviewSaveReceipt> restoreAiSpecies(UserDecision current, {String? projectId});
}

abstract interface class PhotoUndoWriter {
  Future<int?> currentPhotoVersion(String fileId);
  ReviewUndoEntry? recentPhotoUndo(String fileId, {String? projectId});
  bool hasPendingPhotoWrites(String fileId, {String? projectId});
  Future<ReviewSaveReceipt> undoConfirmedReview(ReviewUndoEntry entry, {String? projectId});
}

/// Receives a frozen PhotoResponse after an offline decision replay succeeds.
abstract interface class SyncedReviewReceiptConsumer {
  Future<void> acceptSyncedPhoto(PhotoSummary photo);
}
