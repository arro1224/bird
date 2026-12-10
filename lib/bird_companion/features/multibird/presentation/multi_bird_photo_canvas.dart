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
    required this.onSelect,
    this.showBoxes = true,
    this.media = const ReviewMediaContext(),
    this.imageBuilder,
    this.onPrevious,
    this.onNext,
    this.onEnlarge,
    this.height,
    this.navigationEnabled = true,
  });
  final PhotoDetail photo;
  final MultiBirdSnapshot? snapshot;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final bool showBoxes, navigationEnabled;
  final ReviewMediaContext media;
  final MultiBirdImageBuilder? imageBuilder;
  final VoidCallback? onPrevious, onNext, onEnlarge;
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
      final height = widget.height ?? (constraints.maxWidth / source.aspectRatio).clamp(200.0, 360.0);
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
            onTapUp: subjects.isEmpty
                ? null
                : (details) {
                    final subject = geometry.hit(details.localPosition, subjects);
                    if (subject != null) widget.onSelect(subject.id);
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
                  Positioned(
                    left: geometry.subjectRect(subject.box).left.clamp(geometry.imageRect.left, (geometry.imageRect.right - 72).clamp(geometry.imageRect.left, double.infinity)),
                    top: (geometry.subjectRect(subject.box).top - 24).clamp(geometry.imageRect.top, (geometry.imageRect.bottom - 24).clamp(geometry.imageRect.top, double.infinity)),
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(color: subject.id == widget.selectedId ? AppColors.brand : AppColors.paperStrong.withValues(alpha: .92), borderRadius: BorderRadius.circular(5)),
                        child: Text(
                          '${subject.ordinal}${subject.id == snapshot!.primarySubjectId ? ' 主鸟' : ''}',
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
                if (_decodedSize != null && expected != null && !aligned)
                  const Positioned(
                    left: 12,
                    right: 12,
                    top: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: AppColors.paperStrong, borderRadius: BorderRadius.all(Radius.circular(10))),
                      child: Padding(
                        padding: EdgeInsets.all(10),
                        child: Text('预览与识别画面不一致，请重新加载照片。', key: ValueKey('multibird-image-mismatch')),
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
                Positioned(
                  left: 10,
                  bottom: 10,
                  right: widget.onEnlarge == null ? 10 : 112,
                  child: Text(
                    widget.photo.summary.filename,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      shadows: [Shadow(blurRadius: 4, color: Colors.black)],
                    ),
                  ),
                ),
                if (widget.onEnlarge != null)
                  Positioned(
                    right: 8,
                    bottom: 6,
                    child: FilledButton.tonalIcon(key: const ValueKey('multibird-enlarge'), onPressed: widget.onEnlarge, icon: const Icon(Icons.fullscreen, size: 18), label: const Text('查看大图')),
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
