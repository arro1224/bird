import 'dart:math' as math;
import 'package:flutter/widgets.dart';

/// Bounds a shared photo decode, not one bitmap per detected subject.
Size multiBirdDecodeSize(Size original, double requestedWidth, {int maxEdge = 2048, int maxPixels = 4 * 1024 * 1024}) {
  if (original.isEmpty || !original.width.isFinite || !original.height.isFinite || !requestedWidth.isFinite || requestedWidth <= 0 || maxEdge < 1 || maxPixels < 1) throw ArgumentError('无效的多鸟图像解码尺寸');
  final scale = [1.0, requestedWidth / original.width, maxEdge / original.longestSide, math.sqrt(maxPixels / (original.width * original.height))].reduce(math.min);
  return Size(math.max(1, (original.width * scale).floor()).toDouble(), math.max(1, (original.height * scale).floor()).toDouble());
}
