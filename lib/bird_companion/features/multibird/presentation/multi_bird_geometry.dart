import 'package:flutter/painting.dart';
import '../domain/multi_bird_models.dart';

/// One contain transform for image placement, frames and pointer hit testing.
class MultiBirdGeometry {
  MultiBirdGeometry({required Size source, required Size viewport}) {
    final fitted = applyBoxFit(BoxFit.contain, source, viewport);
    imageRect = Alignment.center.inscribe(fitted.destination, Offset.zero & viewport);
  }
  late final Rect imageRect;
  Rect subjectRect(MultiBirdBox box) => Rect.fromLTWH(
    imageRect.left + box.x * imageRect.width,
    imageRect.top + box.y * imageRect.height,
    box.width * imageRect.width,
    box.height * imageRect.height,
  );
  MultiBirdSubject? hit(Offset point, List<MultiBirdSubject> subjects) {
    if (!imageRect.contains(point)) return null;
    var matches = subjects.where((s) => subjectRect(s.box).contains(point)).toList();
    if (matches.isEmpty) {
      matches = subjects.where((s) {
        final rect = subjectRect(s.box);
        return Rect.fromCenter(center: rect.center, width: rect.width.clamp(44, double.infinity), height: rect.height.clamp(44, double.infinity)).contains(point);
      }).toList();
    }
    matches.sort((a, b) {
      final comparison = (a.box.width * a.box.height).compareTo(b.box.width * b.box.height);
      return comparison == 0 ? a.ordinal.compareTo(b.ordinal) : comparison;
    });
    return matches.firstOrNull;
  }
}
