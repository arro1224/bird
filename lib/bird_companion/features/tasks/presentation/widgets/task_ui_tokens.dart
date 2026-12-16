import 'package:flutter/material.dart';

/// 任务 / 挑片模块 V5（V3 正式视觉基线）令牌规格（适老化 + 1.35× 弹性大字）。
///
/// 只作用于任务与挑片模块，**不改全局主题**——不连带相册、设备、设置页。
/// 依据 `doc/任务/10_UI设计/1215_任务模块V5_方案/00_V5设计架构与唯一账本.md`：
/// 纯白通栏去卡片化（`#FFFFFF` + 柔灰带 `#F6F6F2` + 1px 缩进细线 `#EAEAE4`），
/// 最小字号 ≥ 14，主按钮 52，最小触控区 ≥ 48，全线对比度达 WCAG AA/AAA。
abstract final class TaskUi {
  // V5（V3 基线）浅色去卡片化画布与分隔
  static const Color canvas = Color(0xFFFFFFFF);
  static const Color band = Color(0xFFF6F6F2);
  static const Color sep = Color(0xFFEAEAE4);
  static const Color sepBand = Color(0xFFF3F3EE);
  static const Color ink = Color(0xFF161B18);
  static const Color ink2 = Color(0xFF4A504C);
  static const Color ink3 = Color(0xFF59605B);
  static const Color brand = Color(0xFF1C5C36);
  static const Color brandInk = Color(0xFF164F2E);
  static const Color brandSoft = Color(0xFFEBF4EE);
  static const Color brandBorder = Color(0xFFBBD7C4);
  static const Color amber = Color(0xFF8C4B00);
  static const Color amberBand = Color(0xFFFFF8EB);
  static const Color danger = Color(0xFFA62A1E);
  static const Color dangerBand = Color(0xFFFFF2F0);
  static const Color dangerBorder = Color(0xFFEBC3BE);
  static const Color disabledBg = Color(0xFFECEDE9);
  static const Color disabledInk = Color(0xFF4F5651);

  // V5 暗室画布（供二期审片复用）
  static const Color darkBg = Color(0xFF0D0F0E);
  static const Color darkBtn = Color(0xFF222724);
  static const Color darkSep = Color(0x1FFFFFFF);
  static const Color darkInk = Color(0xFFF5F4EF);
  static const Color darkInk2 = Color(0xFFB8C0BA);

  // V4B 向下兼容色值（供尚未迁移的子页继续编译与显示）
  static const Color stage = Color(0xFF172721);
  static const Color stageDone = Color(0xFF133824);
  static const Color stageDark = darkBg;
  static const Color stageText = Color(0xFFF6F2E9);
  static const Color stageSub = Color(0xFFC6D2C9);
  static const Color stageGold = Color(0xFFF6C873);
  static const Color stageMint = Color(0xFF9ED6B0);
  static const Color stageRose = Color(0xFFF6B3A4);
  static const Color stageLine = Color(0x29F6F2E9);
  static const Color offlineBanner = Color(0xFF7B2416);

  static const Color paper = canvas;
  static const Color surface = canvas;
  static const Color paperDeep = band;
  static const Color hair = sep;
  static const Color line = Color(0xFFD5D7D0);
  static const Color forest = brand;
  static const Color forestSoft = brandSoft;
  static const Color forestBorder = brandBorder;
  static const Color amberSoft = amberBand;
  static const Color dangerSoft = dangerBand;
  static const Color muted = ink2;

  // V5 适老化大字号（去小字说明，主文字放大，正文底线 ≥ 16.5）
  static const double pageTitle = 28;
  static const double heroNumber = 42;
  static const double sectionTitle = 17;
  static const double cardTitle = 20;
  static const double numberLarge = 34;
  static const double body = 18;
  static const double bodySmall = 17;
  static const double caption = 16.5;

  // 统一 16px 栅格与轻量圆角
  static const double gutter = 16;
  static const double sectionGap = 16;
  static const double cardGap = 10;
  static const double cardPadding = 16;
  static const double cardRadius = 12;
  static const double tileRadius = 10;
  static const double rowMinHeight = 64;

  // 触控
  static const double minTouch = 48;
  static const double primaryButtonHeight = 58;
  static const double secondaryButtonHeight = 54;
  static const double buttonRadius = 12;

  // 向下兼容旧别名
  static const Color bodyInk = ink;
  static const Color secondaryInk = ink2;
  static const Color tertiaryInk = ink3;
  static const Color cardBorder = sep;

  static const TextStyle sectionLabel = TextStyle(
    fontSize: sectionTitle,
    fontWeight: FontWeight.w600,
    color: ink3,
  );

  static const TextStyle headline = TextStyle(
    fontSize: cardTitle,
    fontWeight: FontWeight.w700,
    color: ink,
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
    height: 1.4,
  );

  static const BoxDecoration cardDecoration = BoxDecoration(
    color: canvas,
    border: Border(
      top: BorderSide(color: sep, width: 1),
      bottom: BorderSide(color: sep, width: 1),
    ),
  );
}
