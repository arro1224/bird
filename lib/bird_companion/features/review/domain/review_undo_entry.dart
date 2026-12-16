import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:equatable/equatable.dart';

class ReviewUndoEntry extends Equatable {
  const ReviewUndoEntry({required this.before, required this.after, this.confirmed = false});
  final UserDecision before;
  final UserDecision after;
  final bool confirmed;

  bool matchesVersion(int version) => confirmed && before.fileId == after.fileId && before.version == version - 1 && after.version == version && UserDecisionPatch.diff(before, after).hasChanges;

  factory ReviewUndoEntry.fromJson(Map<String, dynamic> json) => ReviewUndoEntry(
    before: UserDecision.fromJson(Map<String, dynamic>.from(json['before'] as Map)),
    after: UserDecision.fromJson(Map<String, dynamic>.from(json['after'] as Map)),
    confirmed: json['confirmed'] == true,
  );

  Map<String, dynamic> toJson() => {'before': before.toJson(), 'after': after.toJson(), 'confirmed': confirmed};

  @override
  List<Object?> get props => [before, after, confirmed];
}

class ReviewUndoUnavailable implements Exception {
  const ReviewUndoUnavailable(this.message);
  final String message;
}
