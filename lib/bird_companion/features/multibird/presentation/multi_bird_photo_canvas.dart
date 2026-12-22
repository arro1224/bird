import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../domain/multi_bird_models.dart';
import 'multi_bird_geometry.dart';
import 'multi_bird_decode_budget.dart';

typedef MultiBirdImageBuilder = Widget Function(BoxFit fit, VoidCallback onFirstFrame);

class MultiBirdPhotoCanvas extends StatefulWidget {
  static const maxPaintedSubjects = 96;
  const MultiBirdPhotoCanvas({
    super.key,
    required this.photo,
    this.snapshot,
    this.selectedId,
    required this.onSelect,
    this.showBoxes = true,
    this.media = const ReviewMediaContext(),
    this.imageBuilder,
    this.onPrevious,
    this.onNext,
    this.onEnlarge,
    this.cueText,
    this.eyeZoomed = false,
    this.onToggleEyeZoom,
    this.height,
    this.maxHeight,
    this.navigationEnabled = true,
  });
  final PhotoDetail photo;
  final MultiBirdSnapshot? snapshot;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final bool showBoxes, navigationEnabled, eyeZoomed;
  final ReviewMediaContext media;
  final MultiBirdImageBuilder? imageBuilder;
  final VoidCallback? onPrevious, onNext, onEnlarge, onToggleEyeZoom;
  final String? cueText;
  final double? height;
  final double? maxHeight;
  @override
  State<MultiBirdPhotoCanvas> createState() => _MultiBirdPhotoCanvasState();
}

class _MultiBirdPhotoCanvasState extends State<MultiBirdPhotoCanvas> {
  final _imageKey = GlobalKey();
  Size? _decodedSize;
  @override
  void didUpdateWidget(MultiBirdPhotoCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo.summary.id != widget.photo.summary.id || oldWidget.photo.summary.preview != widget.photo.summary.preview) _decodedSize = null;
  }

  void _firstFrame() {
    RenderImage? find(RenderObject? root) {
      if (root is RenderImage && root.image != null) return root;
      RenderImage? found;
      root?.visitChildren((child) {
        found ??= find(child);
      });
      return found;
    }

    if (!mounted) return;
    final image = find(_imageKey.currentContext?.findRenderObject())?.image;
    if (image == null) return;
    final size = Size(image.width.toDouble(), image.height.toDouble());
    if (size != _decodedSize) setState(() => _decodedSize = size);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final snapshot = widget.snapshot;
      final expected = snapshot == null ? null : Size(snapshot.sourceImage.width.toDouble(), snapshot.sourceImage.height.toDouble());
      final source = _decodedSize ?? expected ?? const Size(3, 2);
      final upperHeight = (widget.maxHeight ?? 360.0).clamp(160.0, 360.0);
      final lowerHeight = upperHeight < 200.0 ? upperHeight : 200.0;
      final height = widget.height ?? (constraints.maxWidth / source.aspectRatio).clamp(lowerHeight, upperHeight);
      final geometry = MultiBirdGeometry(source: source, viewport: Size(constraints.maxWidth, height));
      final aligned = _decodedSize != null && expected != null && ((_decodedSize!.aspectRatio / expected.aspectRatio) - 1).abs() < .01;
      final allSubjects = widget.showBoxes && aligned ? [...snapshot!.subjects] : <MultiBirdSubject>[];
      final limitedFrames = allSubjects.length > MultiBirdPhotoCanvas.maxPaintedSubjects;
      final subjects = limitedFrames ? allSubjects.take(MultiBirdPhotoCanvas.maxPaintedSubjects - 1).toList() : allSubjects;
      if (limitedFrames) {
        final selected = snapshot?.subject(widget.selectedId ?? '');
        if (selected != null && !subjects.any((s) => s.id == selected.id)) subjects.add(selected);
      }
      subjects.sort(
        (a, b) => a.id == widget.selectedId
            ? 1
            : b.id == widget.selectedId
            ? -1
            : a.ordinal.compareTo(b.ordinal),
      );
      final decodeSize = expected == null ? null : multiBirdDecodeSize(expected, constraints.maxWidth * MediaQuery.devicePixelRatioOf(context));
      final image =
          widget.imageBuilder?.call(BoxFit.fill, _firstFrame) ??
          ProgressivePhotoImage(
            photo: widget.photo.summary,
            kind: MediaAssetKind.preview,
            loader: widget.media.loader,
            coordinator: widget.media.coordinator,
            deviceNamespace: widget.media.deviceNamespace,
            allowNetworkFallback: widget.media.allowNetworkFallback,
            fit: BoxFit.fill,
            onFirstFrame: _firstFrame,
            cacheWidth: decodeSize?.width.toInt() ?? (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(320, 1800),
            cacheHeight: decodeSize?.height.toInt(),
            missingBuilder: (_) => const ColoredBox(
              color: Color(0xFF151917),
              child: Center(child: Icon(Icons.image_not_supported_outlined, color: TaskUi.darkInk2)),
            ),
            placeholderBuilder: (_) => const ColoredBox(
              color: Color(0xFF151917),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF7EE0A3))),
            ),
          );
      final selectedSubject = snapshot?.subject(widget.selectedId ?? '') ?? snapshot?.primarySubject ?? snapshot?.subjects.firstOrNull;
      final zoomTarget = selectedSubject?.box;
      final viewport = Size(constraints.maxWidth, height);
      Matrix4? zoomMatrix;
      if (widget.eyeZoomed) {
        const scale = 2.35;
        final focusX = zoomTarget == null
            ? viewport.width / 2
            : geometry.imageRect.left + (zoomTarget.x + zoomTarget.width * 0.5) * geometry.imageRect.width;
        final focusY = zoomTarget == null
            ? viewport.height * 0.42
            : geometry.imageRect.top + (zoomTarget.y + zoomTarget.height * 0.36) * geometry.imageRect.height;
        final dx = (viewport.width / 2 - focusX * scale).clamp(viewport.width * (1 - scale), 0.0);
        final dy = (viewport.height / 2 - focusY * scale).clamp(viewport.height * (1 - scale), 0.0);
        zoomMatrix = Matrix4.identity()
          ..translateByDouble(dx, dy, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1);
      }
      final imageLayer = Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: TaskUi.darkBg)),
          Positioned.fromRect(
            rect: geometry.imageRect,
            child: KeyedSubtree(key: _imageKey, child: image),
          ),
          for (final subject in subjects) ...[
            Positioned.fromRect(
              rect: geometry.subjectRect(subject.box),
              child: IgnorePointer(
                child: CustomPaint(
                  key: ValueKey('multibird-box-${subject.id}'),
                  painter: _FramePainter(
                    selected: subject.id == widget.selectedId,
                    filtered: !subject.classification.canEditSpecies,
                  ),
                ),
              ),
            ),
            Positioned(
              left: geometry.subjectRect(subject.box).left.clamp(geometry.imageRect.left, (geometry.imageRect.right - 72).clamp(geometry.imageRect.left, double.infinity)),
              top: (geometry.subjectRect(subject.box).top - 24).clamp(geometry.imageRect.top, (geometry.imageRect.bottom - 24).clamp(geometry.imageRect.top, double.infinity)),
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: subject.id == widget.selectedId ? TaskUi.brand : const Color(0xCC0D0F0E),
                    borderRadius: BorderRadius.circular(5),
                    border: subject.id == widget.selectedId ? null : Border.all(color: const Color(0x4DFFFFFF), width: 0.8),
                  ),
                  child: Text(
                    '${subject.ordinal}${subject.id == snapshot!.primarySubjectId ? ' 主鸟' : ''}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ),
            ),
          ],
        ],
      );
      return SizedBox(
        height: height,
        child: ClipRect(
          child: GestureDetector(
            key: const ValueKey('multibird-photo-hit-area'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              if (!widget.eyeZoomed && subjects.isNotEmpty) {
                final subject = geometry.hit(details.localPosition, subjects);
                if (subject != null && subject.id != widget.selectedId) {
                  widget.onSelect(subject.id);
                  return;
                }
              }
              widget.onEnlarge?.call();
            },
            onHorizontalDragEnd: widget.onEnlarge != null && !widget.eyeZoomed && widget.navigationEnabled && (widget.onPrevious != null || widget.onNext != null)
                ? (details) {
                    final velocity = details.primaryVelocity ?? 0;
                    if (velocity < -220) {
                      widget.onNext?.call();
                    } else if (velocity > 220) {
                      widget.onPrevious?.call();
                    }
                  }
                : null,
            child: Stack(
              children: [
                Positioned.fill(
                  child: zoomMatrix == null
                      ? imageLayer
                      : Transform(
                          transform: zoomMatrix,
                          child: imageLayer,
                        ),
                ),
                if (limitedFrames)
                  const Positioned(
                    left: 12,
                    right: 12,
                    top: 10,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Color(0xCC0D0F0E), borderRadius: BorderRadius.all(Radius.circular(8))),
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          child: Text(
                            '目标较多，仅显示部分框；用下方编号查看全部。',
                            style: TextStyle(color: TaskUi.darkInk, fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_decodedSize != null && expected != null && !aligned)
                  const Positioned(
                    left: 12,
                    right: 12,
                    top: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Color(0xD90D0F0E), borderRadius: BorderRadius.all(Radius.circular(10))),
                      child: Padding(
                        padding: EdgeInsets.all(10),
                        child: Text(
                          '预览与识别画面不一致，请重新加载照片。',
                          key: ValueKey('multibird-image-mismatch'),
                          style: TextStyle(color: TaskUi.darkInk),
                        ),
                      ),
                    ),
                  ),
                if (widget.onPrevious != null)
                  Positioned(
                    left: 8,
                    top: height / 2 - 22,
                    child: IconButton(
                      key: const ValueKey('photo-previous-button'),
                      tooltip: '上一张',
                      onPressed: widget.navigationEnabled ? widget.onPrevious : null,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0x8C0D0F0E),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0x400D0F0E),
                        disabledForegroundColor: const Color(0x66FFFFFF),
                      ),
                      icon: const Icon(Icons.chevron_left_rounded, size: 26),
                    ),
                  ),
                if (widget.onNext != null)
                  Positioned(
                    right: 8,
                    top: height / 2 - 22,
                    child: IconButton(
                      key: const ValueKey('photo-next-button'),
                      tooltip: '下一张',
                      onPressed: widget.navigationEnabled ? widget.onNext : null,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0x8C0D0F0E),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0x400D0F0E),
                        disabledForegroundColor: const Color(0x66FFFFFF),
                      ),
                      icon: const Icon(Icons.chevron_right_rounded, size: 26),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 24, 14, 10),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Color(0xD90D0F0E), Color(0x000D0F0E)],
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xA30D0F0E),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              widget.cueText?.trim().isNotEmpty == true ? widget.cueText!.trim() : widget.photo.summary.filename,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFFEBF5EE),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (widget.onToggleEyeZoom != null)
                          Material(
                            color: widget.eyeZoomed ? const Color(0xD91F6E40) : const Color(0xAD0D0F0E),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(
                                color: widget.eyeZoomed ? const Color(0xFF7EE0A3) : const Color(0x38FFFFFF),
                                width: 1,
                              ),
                            ),
                            child: InkWell(
                              key: const Key('photo-detail-eye-zoom'),
                              onTap: widget.onToggleEyeZoom,
                              borderRadius: BorderRadius.circular(10),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 44),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        widget.eyeZoomed ? Icons.zoom_out_rounded : Icons.center_focus_strong_outlined,
                                        size: 19,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        widget.eyeZoomed ? '恢复全图' : '眼部放大',
                                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          )
                        else if (widget.onEnlarge != null)
                          Material(
                            color: const Color(0xAD0D0F0E),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: const BorderSide(color: Color(0x38FFFFFF), width: 1),
                            ),
                            child: InkWell(
                              key: const ValueKey('multibird-enlarge'),
                              onTap: widget.onEnlarge,
                              borderRadius: BorderRadius.circular(10),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 44),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.fullscreen_rounded, size: 19, color: Colors.white),
                                      SizedBox(width: 5),
                                      Text('查看大图', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _FramePainter extends CustomPainter {
  const _FramePainter({required this.selected, required this.filtered});
  final bool selected, filtered;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = selected ? const Color(0xFF7EE0A3) : Colors.white.withValues(alpha: .72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 2.5 : 1.2;
    final rect = (Offset.zero & size).deflate(1.5);
    if (!filtered) {
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3)), paint);
      return;
    }
    final path = Path()..addRect(rect);
    for (final metric in path.computeMetrics()) {
      for (double start = 0; start < metric.length; start += 9) {
        canvas.drawPath(metric.extractPath(start, (start + 5).clamp(0, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_FramePainter oldDelegate) => oldDelegate.selected != selected || oldDelegate.filtered != filtered;
}
