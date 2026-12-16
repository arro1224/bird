import 'package:flutter/material.dart';

/// Local to settings and history. Android handles names outside the subset.
abstract final class SettingsTypography {
  static const family = 'NotoSansSCSettings';
  static const heading = Color(0xFF1C1C1E);
  static const ink = Color(0xFF202124);
  static const secondary = Color(0xFF4D5257);

  static const title = TextStyle(fontFamily: family, color: heading, fontSize: 24, fontWeight: FontWeight.w700, height: 1.25);
  static const item = TextStyle(fontFamily: family, color: ink, fontSize: 20, fontWeight: FontWeight.w500, height: 1.35);
  static const body = TextStyle(fontFamily: family, color: ink, fontSize: 18, fontWeight: FontWeight.w400, height: 1.42);
  static const caption = TextStyle(fontFamily: family, color: secondary, fontSize: 17, fontWeight: FontWeight.w400, height: 1.4);

  static Widget scope(BuildContext context, Widget child) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: family).copyWith(bodySmall: caption, bodyMedium: body, bodyLarge: body, titleMedium: item, labelLarge: item.copyWith(fontSize: 18), labelSmall: caption, labelMedium: caption),
      ),
      child: child,
    );
  }
}
