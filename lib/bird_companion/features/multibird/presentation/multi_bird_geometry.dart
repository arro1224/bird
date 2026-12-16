import 'dart:math' as math;

import 'package:flutter/painting.dart';
import '../domain/multi_bird_models.dart';

/// One contain transform for image placement, frames and pointer hit testing.
class MultiBirdGeometry {
  MultiBirdGeometry({required Size source, required Size viewport, MultiBirdBox? focus}) {
    final fitted = applyBoxFit(BoxFit.contain, source, viewport);
    final original = Alignment.center.inscribe(fitted.destination, Offset.zero & viewport);
    if (focus == null) {
      imageRect = original;
      return;
    }
    final target = _subjectRect(original, focus);
    final scale = math.min(viewport.width * .85 / target.width, viewport.height * .85 / target.height).clamp(1.0, 12.0);
    final size = original.size * scale;
    final centerInImage = (target.center - original.topLeft) * scale;

    double origin(double available, double extent, double center) => extent <= available ? (available - extent) / 2 : (available / 2 - center).clamp(available - extent, 0.0);

    imageRect = Offset(origin(viewport.width, size.width, centerInImage.dx), origin(viewport.height, size.height, centerInImage.dy)) & size;
  }

  static bool isAligned(Size? decoded, MultiBirdSourceImage? source) => decoded != null && source != null && ((decoded.aspectRatio / (source.width / source.height)) - 1).abs() < .01;

  late final Rect imageRect;
  Rect subjectRect(MultiBirdBox box) => _subjectRect(imageRect, box);

  static Rect _subjectRect(Rect image, MultiBirdBox box) => Rect.fromLTWH(
    image.left + box.x * image.width,
    image.top + box.y * image.height,
    box.width * image.width,
    box.height * image.height,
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
