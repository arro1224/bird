import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_controls.dart' show BirdChevron, BirdSettingsDropdownFrame;
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';

class BirdSettingsRow extends StatelessWidget {
  const BirdSettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.showDivider = true,
    this.minHeight = 60,
    this.titleFontSize,
    this.subtitleFontSize,
    this.titleColor,
    this.titleFontWeight,
    this.leadingSize = 44,
    this.leadingGap = AppSpacing.sm,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showDivider;
  final double minHeight;
  final double? titleFontSize;
  final double? subtitleFontSize;
  final Color? titleColor;
  final FontWeight? titleFontWeight;
  final double leadingSize;
  final double leadingGap;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: SettingsTypography.item.copyWith(color: titleColor, fontWeight: titleFontWeight, fontSize: titleFontSize),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            style: SettingsTypography.caption.copyWith(fontSize: subtitleFontSize),
          ),
        ],
      ],
    );
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSmall),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight.clamp(48.0, double.infinity)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final largeText = MediaQuery.textScalerOf(context).scale(16) > 18;
                  final stack = trailing != null && trailing is! Icon && trailing is! BirdChevron && trailing is! Switch && trailing is! Flexible && (largeText || bounds.maxWidth < 295 || (trailing is SizedBox || trailing is BirdSettingsDropdownFrame) && bounds.maxWidth < 355);
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (leading != null) ...[
                            SizedBox.square(
                              dimension: leadingSize,
                              child: Center(child: leading),
                            ),
                            SizedBox(width: leadingGap),
                          ],
                          Expanded(child: text),
                          if (!stack && trailing != null) ...[const SizedBox(width: AppSpacing.sm), trailing!],
                        ],
                      ),
                      if (stack) ...[const SizedBox(height: 5), Align(alignment: Alignment.centerRight, child: trailing)],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        if (showDivider) const Divider(height: 1, color: AppColors.divider),
      ],
    );
  }
}
