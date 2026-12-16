import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/widgets/bird_navigation.dart';
import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_geometry.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_photo_canvas.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:flutter/material.dart';

Future<void> openPhotoViewer(BuildContext context, WidgetBuilder body) async {
  await guardBirdNavigation(
    context,
    () => Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: AppColors.paper,
          appBar: BirdSecondaryAppBar(title: '查看大图'),
          body: SafeArea(child: body(context)),
        ),
      ),
    ),
  );
}

class PhotoInspectionView extends StatefulWidget {
  const PhotoInspectionView({
    super.key,
    required this.photo,
    required this.media,
    required this.title,
    this.snapshot,
    this.subjectId,
    this.imageBuilder,
    this.showBoxes = true,
    this.allowFocus = true,
    this.initiallyFocused = true,
    this.zoomable = false,
    this.onEnlarge,
  });

  final PhotoDetail photo;
  final ReviewMediaContext media;
  final String title;
  final MultiBirdSnapshot? snapshot;
  final String? subjectId;
  final MultiBirdImageBuilder? imageBuilder;
  final bool showBoxes, allowFocus, initiallyFocused, zoomable;
  final ValueChanged<bool>? onEnlarge;

  @override
  State<PhotoInspectionView> createState() => _PhotoInspectionViewState();
}

class _PhotoInspectionViewState extends State<PhotoInspectionView> {
  late final TransformationController? _zoom = widget.zoomable ? TransformationController() : null;
  Size? _decodedSize;
  bool? _focusOverride, _boxesOverride;

  @override
  void didUpdateWidget(PhotoInspectionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo.summary.id != widget.photo.summary.id || oldWidget.photo.summary.preview != widget.photo.summary.preview || oldWidget.media.deviceNamespace != widget.media.deviceNamespace) {
      _decodedSize = null;
      _resetZoom();
    }
  }

  void _resetZoom() => _zoom?.value = Matrix4.identity();

  @override
  void dispose() {
    _zoom?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final subject = widget.subjectId == null ? null : widget.snapshot?.subject(widget.subjectId!);
    final aligned = subject != null && MultiBirdGeometry.isAligned(_decodedSize, widget.snapshot?.sourceImage);
    final canFocus = widget.allowFocus && aligned;
    final requestedFocus = _focusOverride ?? widget.initiallyFocused;
    final focused = canFocus && requestedFocus;
    final showBoxes = _boxesOverride ?? widget.showBoxes;
    final colors = Theme.of(context).colorScheme;
    final image = LayoutBuilder(
      builder: (context, constraints) {
        final height = widget.zoomable ? constraints.maxHeight : (constraints.maxWidth / 1.45).clamp(200.0, 330.0);
        final canvas = MultiBirdPhotoCanvas(
          photo: widget.photo,
          snapshot: widget.snapshot,
          selectedId: widget.subjectId,
          media: widget.media,
          showBoxes: showBoxes,
          inspection: true,
          focusSelected: focused,
          imageBuilder: widget.imageBuilder,
          onDecodedSize: (size) => setState(() => _decodedSize = size),
          height: height,
        );
        return widget.zoomable ? InteractiveViewer(transformationController: _zoom, minScale: 1, maxScale: 6, child: canvas) : canvas;
      },
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(
              widget.title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: AppColors.brandDark),
            ),
            if (widget.onEnlarge case final enlarge?) TextButton.icon(onPressed: () => enlarge(requestedFocus), icon: const Icon(Icons.fullscreen_rounded, size: 20), label: const Text('放大看')),
          ],
        ),
        const SizedBox(height: 10),
        if (widget.zoomable) Expanded(child: image) else image,
        if (canFocus) ...[
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              foregroundColor: colors.primary,
              selectedBackgroundColor: colors.primary,
              selectedForegroundColor: colors.onPrimary,
              side: BorderSide(color: colors.outlineVariant),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            segments: const [
              ButtonSegment(value: true, label: Text('看这只')),
              ButtonSegment(value: false, label: Text('看原图')),
            ],
            selected: {focused},
            onSelectionChanged: (values) {
              setState(() => _focusOverride = values.single);
              _resetZoom();
            },
          ),
        ],
        if (widget.zoomable && aligned && !focused)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() => _boxesOverride = !showBoxes),
              icon: Icon(showBoxes ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
              label: Text(showBoxes ? '隐藏鸟框' : '显示鸟框'),
            ),
          ),
      ],
    );
    return widget.zoomable ? Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), child: content) : content;
  }
}
