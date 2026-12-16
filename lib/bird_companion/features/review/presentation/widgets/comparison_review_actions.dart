import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:flutter/material.dart';

class ComparisonReviewActions extends StatelessWidget {
  const ComparisonReviewActions({
    super.key,
    required this.selectedState,
    required this.itemCount,
    required this.busy,
    required this.onDiscardSelected,
    required this.onKeepSelected,
    required this.onKeepAll,
    required this.onFeatureSelected,
  });

  final KeepState selectedState;
  final int itemCount;
  final bool busy;
  final VoidCallback onDiscardSelected;
  final VoidCallback onKeepSelected;
  final VoidCallback onKeepAll;
  final VoidCallback onFeatureSelected;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: _ComparisonActionButton(
              label: '这张不用',
              icon: Icons.delete_outline_rounded,
              fg: const Color(0xFFF6AEA3),
              bg: const Color(0xFF2B1E1E),
              selectedBg: const Color(0xFF5A2525),
              selected: selectedState == KeepState.discard,
              onPressed: busy ? null : onDiscardSelected,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _ComparisonActionButton(
              label: '保留当前',
              icon: Icons.check_circle_outline_rounded,
              fg: Colors.white,
              bg: const Color(0xFF1F6E40),
              selectedBg: const Color(0xFF28844E),
              selected: selectedState == KeepState.keep,
              onPressed: busy ? null : onKeepSelected,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _ComparisonActionButton(
              label: '设为精选',
              icon: Icons.star_outline_rounded,
              fg: const Color(0xFFF6C873),
              bg: const Color(0xFF262219),
              selectedBg: const Color(0xFF4D3D1A),
              selected: selectedState == KeepState.featured,
              onPressed: busy ? null : onFeatureSelected,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      SizedBox(
        width: double.infinity,
        child: _ComparisonActionButton(
          label: '保留全部 $itemCount 张',
          icon: Icons.library_add_check_outlined,
          fg: const Color(0xFF8AD4A4),
          bg: const Color(0xFF1A1E1C),
          selectedBg: const Color(0xFF1F6E40),
          selected: false,
          onPressed: busy ? null : onKeepAll,
        ),
      ),
    ],
  );
}

class _ComparisonActionButton extends StatelessWidget {
  const _ComparisonActionButton({
    required this.label,
    required this.icon,
    required this.fg,
    required this.bg,
    required this.selectedBg,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Color fg;
  final Color bg;
  final Color selectedBg;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      foregroundColor: fg,
      backgroundColor: selected ? selectedBg : bg,
      side: BorderSide(
        color: selected ? fg.withValues(alpha: .65) : const Color(0x1FFFFFFF),
        width: selected ? 1.4 : 1,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      minimumSize: const Size.fromHeight(52),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    ),
    icon: Icon(icon, size: 19),
    label: Text(
      selected ? '$label（已选）' : label,
      maxLines: 2,
      textAlign: TextAlign.center,
    ),
  );
}
