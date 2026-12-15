import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// 任务 / 挑片模块 V4B 层次审美规格（适老化 + 1.35x 弹性大字）。
///
/// 只作用于任务与挑片模块，**不改全局主题**——不连带相册、设备、设置页。
/// 依据 `doc/任务/10_UI设计/1209_任务模块V4B_层次审美/README.md`：
/// 最小字号 ≥ 16，主按钮 58，触控区 ≥ 48，11 组主次对比度全过 WCAG AAA。
abstract final class TaskUi {
  // V4B 第一层：深墨松青主舞台 / 暗室
  static const Color stage = Color(0xFF172721);
  static const Color stageDone = Color(0xFF133824);
  static const Color stageDark = Color(0xFF121B17);
  static const Color stageText = Color(0xFFF6F2E9);
  static const Color stageSub = Color(0xFFC6D2C9);
  static const Color stageGold = Color(0xFFF6C873);
  static const Color stageMint = Color(0xFF9ED6B0);
  static const Color stageRose = Color(0xFFF6B3A4);
  static const Color stageLine = Color(0x29F6F2E9); // rgba(246,242,233,.16)
  static const Color offlineBanner = Color(0xFF7B2416);

  // V4B 第二层：宣纸底与跨层浮卡
  static const Color paper = Color(0xFFF5F1E7);
  static const Color surface = Color(0xFFFFFEFA);
  static const Color paperDeep = Color(0xFFEAE4D6);
  static const Color hair = Color(0xFFDED7C8);
  static const Color line = Color(0xFFCFC7B6);

  // V4B 语义与高对比墨色（AAA）
  static const Color ink = Color(0xFF14281C);
  static const Color forest = Color(0xFF17522C);
  static const Color forestSoft = Color(0xFFE4EFE6);
  static const Color forestBorder = Color(0xFFB6D2BD);
  static const Color amber = Color(0xFF824906);
  static const Color amberSoft = Color(0xFFF7E8C8);
  static const Color danger = Color(0xFF982C19);
  static const Color dangerSoft = Color(0xFFF9E5DE);
  static const Color dangerBorder = Color(0xFFE4B4A6);
  static const Color muted = Color(0xFF4B4841);

  // 字号（V4B 定稿：最小 16px）
  static const double pageTitle = 32;
  static const double heroNumber = 56;
  static const double sectionTitle = 17.5;
  static const double cardTitle = 19;
  static const double numberLarge = 26;
  static const double body = 17;
  static const double bodySmall = 16;
  static const double caption = 16;

  // 间距与圆角
  static const double gutter = 18;
  static const double sectionGap = 24;
  static const double cardGap = 12;
  static const double cardPadding = 16;
  static const double cardRadius = 22;
  static const double tileRadius = 18;
  static const double rowMinHeight = 64;

  // 触控
  static const double minTouch = 48;
  static const double primaryButtonHeight = 58;
  static const double secondaryButtonHeight = 52;
  static const double buttonRadius = 15;

  // 向下兼容旧别名
  static const Color bodyInk = ink;
  static const Color secondaryInk = muted;
  static const Color tertiaryInk = muted;
  static const Color cardBorder = line;

  static const TextStyle sectionLabel = TextStyle(
    fontSize: sectionTitle,
    fontWeight: FontWeight.w800,
    color: AppColors.forestDeep,
  );

  static const TextStyle headline = TextStyle(
    fontSize: cardTitle,
    fontWeight: FontWeight.w800,
    color: AppColors.forestDeep,
  );

  static const TextStyle bodyText = TextStyle(
    fontSize: body,
    color: bodyInk,
    height: 1.45,
  );

  static const TextStyle bodyTextSmall = TextStyle(
    fontSize: bodySmall,
    color: secondaryInk,
    height: 1.45,
  );

  static const TextStyle captionText = TextStyle(
    fontSize: caption,
    color: tertiaryInk,
    height: 1.45,
  );

  static const BoxDecoration cardDecoration = BoxDecoration(
    color: AppColors.surface,
    borderRadius: BorderRadius.all(Radius.circular(cardRadius)),
    border: Border.fromBorderSide(BorderSide(color: cardBorder, width: 1.5)),
    boxShadow: [
      BoxShadow(color: Color(0x0F0E351D), blurRadius: 16, offset: Offset(0, 5)),
    ],
  );
}
