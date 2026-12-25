import 'dart:ui' as ui;

import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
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
    this.onSelect,
    this.showBoxes = true,
    this.media = const ReviewMediaContext(),
    this.imageBuilder,
    this.onPrevious,
    this.onNext,
    this.onEnlarge,
    this.onToggleBoxes,
    this.height,
    this.navigationEnabled = true,
    this.inspection = false,
    this.focusSelected = false,
    this.onDecodedSize,
    this.onDecodedImage,
  });
  final PhotoDetail photo;
  final MultiBirdSnapshot? snapshot;
  final String? selectedId;
  final ValueChanged<String>? onSelect;
  final bool showBoxes, navigationEnabled, inspection, focusSelected;
  final ValueChanged<Size>? onDecodedSize;

  /// Borrowed from the preview. Clone before retaining for a subject thumbnail.
  final ValueChanged<ui.Image>? onDecodedImage;
  final ReviewMediaContext media;
  final MultiBirdImageBuilder? imageBuilder;
  final VoidCallback? onPrevious, onNext, onEnlarge, onToggleBoxes;
  final double? height;
  @override
  State<MultiBirdPhotoCanvas> createState() => _MultiBirdPhotoCanvasState();
}

class _MultiBirdPhotoCanvasState extends State<MultiBirdPhotoCanvas> {
  final _imageKey = GlobalKey();
  Size? _decodedSize;
  @override
  void didUpdateWidget(MultiBirdPhotoCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo.summary.id != widget.photo.summary.id || oldWidget.photo.summary.preview != widget.photo.summary.preview || oldWidget.media.deviceNamespace != widget.media.deviceNamespace) _decodedSize = null;
  }

  Widget _imageAction(Key key, IconData icon, String title, VoidCallback tap, {required bool primary}) {
    final useIcon = MediaQuery.textScalerOf(context).scale(16) <= 19 && MediaQuery.sizeOf(context).width >= 355;
    return FilledButton(
      key: key,
      onPressed: tap,
      style: FilledButton.styleFrom(
        backgroundColor: primary ? AppColors.forestPrimary : AppColors.paperStrong,
        foregroundColor: primary ? Colors.white : Colors.black,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (useIcon) ...[Icon(icon, size: 20), const SizedBox(width: 6)],
            Text(title, maxLines: 1),
          ],
        ),
      ),
    );
  }

  void _readDecodedSize() {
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
    widget.onDecodedImage?.call(image);
    final size = Size(image.width.toDouble(), image.height.toDouble());
    if (size != _decodedSize) {
      setState(() => _decodedSize = size);
      widget.onDecodedSize?.call(size);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final snapshot = widget.snapshot;
      final expected = snapshot == null ? null : Size(snapshot.sourceImage.width.toDouble(), snapshot.sourceImage.height.toDouble());
      final source = _decodedSize ?? expected ?? const Size(3, 2);
      final height = constraints.constrainHeight(widget.height ?? (constraints.maxWidth / source.aspectRatio).clamp(200.0, 360.0));
      final viewport = Size(constraints.maxWidth, height);
      if (viewport.isEmpty) return const SizedBox.shrink();
      final selected = snapshot?.subject(widget.selectedId ?? '');
      final aligned = MultiBirdGeometry.isAligned(_decodedSize, snapshot?.sourceImage);
      final focus = widget.focusSelected && aligned ? selected?.box : null;
      final geometry = MultiBirdGeometry(source: source, viewport: viewport, focus: focus);
      final allSubjects = <MultiBirdSubject>[
        if (widget.showBoxes && aligned && focus == null)
          if (!widget.inspection) ...snapshot!.subjects else ?selected,
      ];
      final showOrdinals = (snapshot?.candidateCount ?? 0) > 1;
      final limitedFrames = allSubjects.length > MultiBirdPhotoCanvas.maxPaintedSubjects;
      final subjects = limitedFrames ? allSubjects.take(MultiBirdPhotoCanvas.maxPaintedSubjects - 1).toList() : allSubjects;
      if (limitedFrames) {
        if (selected != null && !subjects.any((s) => s.id == selected.id)) subjects.add(selected);
      }
      subjects.sort(
        (a, b) => a.id == widget.selectedId
            ? 1
            : b.id == widget.selectedId
            ? -1
            : a.ordinal.compareTo(b.ordinal),
      );
      final requestedWidth = widget.inspection ? 2048.0 : constraints.maxWidth * MediaQuery.devicePixelRatioOf(context);
      final decodeBounds = expected == null ? null : multiBirdDecodeSize(expected, requestedWidth);
      final fallbackEdge = requestedWidth.ceil().clamp(320, 2048);
      final image =
          widget.imageBuilder?.call(BoxFit.fill, _readDecodedSize) ??
          ProgressivePhotoImage(
            photo: widget.photo.summary,
            kind: MediaAssetKind.preview,
            loader: widget.media.loader,
            coordinator: widget.media.coordinator,
            deviceNamespace: widget.media.deviceNamespace,
            allowNetworkFallback: widget.media.allowNetworkFallback,
            fallbackToThumbnail: widget.inspection,
            fit: BoxFit.fill,
            onDecodedFrame: _readDecodedSize,
            cacheWidth: decodeBounds?.width.toInt() ?? fallbackEdge,
            cacheHeight: decodeBounds?.height.toInt() ?? fallbackEdge,
            preserveDecodeAspectRatio: true,
            missingBuilder: (_) => const ColoredBox(
              color: AppColors.mist,
              child: Center(child: Icon(Icons.image_not_supported_outlined)),
            ),
            placeholderBuilder: (_) => const ColoredBox(
              color: AppColors.mist,
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          );
      return ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: height,
          child: GestureDetector(
            key: const ValueKey('multibird-photo-hit-area'),
            behavior: HitTestBehavior.opaque,
            onTapUp: subjects.isEmpty || widget.onSelect == null
                ? null
                : (details) {
                    final subject = geometry.hit(details.localPosition, subjects);
                    if (subject != null) widget.onSelect!(subject.id);
                  },
            child: Stack(
              children: [
                const Positioned.fill(child: ColoredBox(color: Color(0xffe2e6dc))),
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
                  if (showOrdinals)
                    Positioned(
                      left: geometry.subjectRect(subject.box).left.clamp(geometry.imageRect.left, (geometry.imageRect.right - 72).clamp(geometry.imageRect.left, double.infinity)),
                      top: (geometry.subjectRect(subject.box).top - 24).clamp(geometry.imageRect.top, (geometry.imageRect.bottom - 24).clamp(geometry.imageRect.top, double.infinity)),
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(color: subject.id == widget.selectedId ? AppColors.brand : AppColors.paperStrong.withValues(alpha: .92), borderRadius: BorderRadius.circular(5)),
                          child: Text(
                            subject.ordinal.toString(),
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: subject.id == widget.selectedId ? Colors.white : AppColors.ink),
                          ),
                        ),
                      ),
                    ),
                ],
                if (limitedFrames)
                  const Positioned(
                    left: 12,
                    right: 12,
                    bottom: 8,
                    child: IgnorePointer(
                      child: Text(
                        '目标较多，仅显示部分框；用下方编号查看全部。',
                        style: TextStyle(backgroundColor: AppColors.paperStrong, color: AppColors.ink, fontSize: 11),
                      ),
                    ),
                  ),
                if (_decodedSize != null && expected != null && !aligned && (!widget.inspection || selected != null))
                  const Positioned(
                    left: 12,
                    right: 12,
                    top: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: AppColors.paperStrong, borderRadius: BorderRadius.all(Radius.circular(10))),
                      child: Padding(
                        padding: EdgeInsets.all(10),
                        child: Text('预览与识别画面不一致，当前显示原图。', key: ValueKey('multibird-image-mismatch')),
                      ),
                    ),
                  ),
                if (widget.onPrevious != null)
                  Positioned(
                    left: 0,
                    top: height / 2 - 26,
                    child: IconButton.filledTonal(key: const ValueKey('photo-previous-button'), tooltip: '上一张', onPressed: widget.navigationEnabled ? widget.onPrevious : null, icon: const Icon(Icons.chevron_left_rounded)),
                  ),
                if (widget.onNext != null)
                  Positioned(
                    right: 0,
                    top: height / 2 - 26,
                    child: IconButton.filledTonal(key: const ValueKey('photo-next-button'), tooltip: '下一张', onPressed: widget.navigationEnabled ? widget.onNext : null, icon: const Icon(Icons.chevron_right_rounded)),
                  ),
                if (widget.onToggleBoxes != null || widget.onEnlarge != null)
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 6,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (widget.onToggleBoxes != null)
                          Flexible(
                            child: _imageAction(
                              const ValueKey('multibird-box-toggle'),
                              widget.showBoxes ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                              widget.showBoxes ? '隐藏鸟框' : '显示鸟框',
                              widget.onToggleBoxes!,
                              primary: false,
                            ),
                          )
                        else
                          const Spacer(),
                        const SizedBox(width: 8),
                        if (widget.onEnlarge != null)
                          Flexible(
                            child: _imageAction(
                              const ValueKey('multibird-enlarge'),
                              Icons.fullscreen,
                              '查看大图',
                              widget.onEnlarge!,
                              primary: true,
                            ),
                          ),
                      ],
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
      ..color = selected ? AppColors.brand : Colors.white.withValues(alpha: .85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 3 : 1.2;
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
