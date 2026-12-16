import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';

class BirdSettingsCard extends StatelessWidget {
  const BirdSettingsCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(vertical: AppSpacing.sm),
    this.margin = EdgeInsets.zero,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    padding: borderColor == null ? padding : padding.add(const EdgeInsets.symmetric(horizontal: 12)),
    decoration: BoxDecoration(
      border: borderColor == null ? const Border(bottom: BorderSide(color: AppColors.divider)) : Border.all(color: borderColor!),
      borderRadius: borderColor == null ? null : BorderRadius.circular(10),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class BirdSettingsSectionLabel extends StatelessWidget {
  const BirdSettingsSectionLabel(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      label,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: SettingsTypography.heading,
        fontWeight: FontWeight.w700,
        fontSize: 22,
      ),
    ),
  );
}
