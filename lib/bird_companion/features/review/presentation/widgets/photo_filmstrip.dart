import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:flutter/material.dart';

/// The settings sample and the photo viewer use the same slots, even for short bursts.
class PhotoFilmstrip extends StatelessWidget {
  const PhotoFilmstrip({
    super.key,
    required this.thumbnailSize,
    required this.itemCount,
    required this.currentIndex,
    required this.itemBuilder,
  });

  final String thumbnailSize;
  final int itemCount;
  final int currentIndex;
  final Widget Function(BuildContext context, int index, double height) itemBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 5.0;
      final height = switch (thumbnailSize) {
        'small' => 40.0,
        'large' => 66.0,
        _ => 48.0,
      };
      final available = constraints.maxWidth + spacing;
      final maxSlots = (available / (48 + spacing)).floor().clamp(1, 10);
      final slots = (available / (height * 4 / 3 + spacing)).round().clamp(1, maxSlots);
      final width = available / slots - spacing;
      final count = itemCount.clamp(0, slots);
      final first = (currentIndex - (count - 1) ~/ 2).clamp(0, itemCount - count);
      return SizedBox(
        height: height < 48 ? 48 : height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(width: spacing),
              SizedBox(width: width, child: itemBuilder(context, first + i, height)),
            ],
          ],
        ),
      );
    },
  );
}

class PhotoFilmstripFrame extends StatelessWidget {
  const PhotoFilmstripFrame({
    super.key,
    required this.active,
    required this.recommended,
    required this.child,
    this.keepState,
  });

  final bool active;
  final bool recommended;
  final KeepState? keepState;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final badge = switch (keepState) {
      KeepState.keep || KeepState.featured => ('留', AppColors.brand, AppColors.cream),
      KeepState.discard => ('弃', AppColors.paperStrong, AppColors.ink),
      _ => null,
    };
    return Container(
      decoration: BoxDecoration(
        color: AppColors.brandLight,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: active ? AppColors.brand : AppColors.outline,
          width: active ? 2.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (recommended)
            Positioned(
              left: 3,
              top: 3,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.brandLight,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: const Text(
                  '荐',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.brandDark,
                    height: 1.1,
                  ),
                ),
              ),
            ),
          if (badge != null)
            Positioned(
              right: 3,
              bottom: 3,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: badge.$2,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  badge.$1,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: badge.$3,
                    height: 1.1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
