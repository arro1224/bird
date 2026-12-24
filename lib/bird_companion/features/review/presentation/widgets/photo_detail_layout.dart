import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Keep the preview outside the information viewport, including while editing
/// a bird or expanding a section. A new photo gets its own scroll position.
class PhotoDetailLayout extends StatefulWidget {
  const PhotoDetailLayout({super.key, required this.photo, required this.children, this.caption, this.horizontalPadding = 0});

  final Widget photo;
  final Widget? caption;
  final double horizontalPadding;
  final List<Widget> children;

  PhotoDetailLayout withNotice(Widget notice) => PhotoDetailLayout(
    key: key,
    photo: photo,
    caption: caption,
    horizontalPadding: horizontalPadding,
    children: [notice, ...children],
  );

  @override
  State<PhotoDetailLayout> createState() => _PhotoDetailLayoutState();
}

class _PhotoDetailLayoutState extends State<PhotoDetailLayout> {
  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.paper,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On short screens, let the caption scroll so it cannot crowd out the image.
          final pinCaption = constraints.maxHeight >= 440 && MediaQuery.textScalerOf(context).scale(14) <= 24;
          final info = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!pinCaption) ?widget.caption,
              ...widget.children,
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (pinCaption) ?widget.caption,
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: constraints.maxHeight * .48),
                child: widget.photo,
              ),
              if (constraints.hasBoundedHeight)
                Expanded(
                  child: SingleChildScrollView(
                    key: const ValueKey('photo-detail-info-scroll'),
                    controller: _scroll,
                    padding: EdgeInsets.only(bottom: 20 + MediaQuery.paddingOf(context).bottom),
                    child: info,
                  ),
                )
              else
                info,
            ],
          );
        },
      ),
    ),
  );
}
