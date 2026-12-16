import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';

class ReviewDetail {
  const ReviewDetail({required this.photo, this.decision, this.history = const []});
  final PhotoDetail photo;
  final UserDecision? decision;
  final List<VersionHistory> history;

  List<String> get userTags => decision?.userTags ?? photo.summary.userTags;
}

class ReviewSaveResult {
  const ReviewSaveResult({this.queued = false, this.conflict = false, this.message});
  final bool queued;
  final bool conflict;
  final String? message;
}

abstract interface class ReviewRepository {
  Future<List<BirdGroup>> groups(String batchId, {String? sceneId});
  Future<ReviewDetail> detail(String fileId);
  Future<ReviewSaveResult> save(
    UserDecision value, {
    String? projectId,
  });
}

abstract interface class PhotoHistoryReader {
  Future<List<VersionHistory>> photoHistory(String fileId);
}

/// Optional capability for repositories that can discard a local review
/// conflict and restore the box-authoritative decision.
abstract interface class RemoteReviewConflictResolver {
  Future<void> acceptRemoteDecision(
    String fileId, {
    String? projectId,
  });
}
