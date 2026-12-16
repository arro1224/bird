import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';

/// V5 顶栏：左侧页面标题 + 右侧无框文字帮助入口（零描边胶囊，触控 ≥ 48px）。
class TaskV5TopBar extends StatelessWidget {
  const TaskV5TopBar({
    super.key,
    required this.title,
    required this.onHelp,
    this.backgroundColor = TaskUi.canvas,
  });

  final String title;
  final VoidCallback onHelp;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    return Container(
      color: backgroundColor,
      padding: EdgeInsets.fromLTRB(TaskUi.gutter, topPad + 2, 6, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: TaskUi.pageTitle,
                fontWeight: FontWeight.w700,
                color: TaskUi.ink,
                height: 1.2,
                letterSpacing: -0.3,
              ),
            ),
          ),
          TextButton.icon(
            key: const Key('task-help-button'),
            onPressed: onHelp,
            icon: const Icon(Icons.help_outline_rounded, size: 21),
            label: const Text('帮助'),
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.ink2,
              minimumSize: const Size(0, TaskUi.minTouch),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// V5 屏 2 三方轻量状态细带（盒子连接 | 卡槽/批次 | 默认目标盘余量）。
class TaskV5TelemetryStrip extends StatelessWidget {
  const TaskV5TelemetryStrip({
    super.key,
    required this.connectedLabel,
    required this.connectedOk,
    this.middleText,
    this.storageText,
    this.storageAlert = false,
  });

  final String connectedLabel;
  final bool connectedOk;
  final String? middleText;
  final String? storageText;
  final bool storageAlert;

  @override
  Widget build(BuildContext context) {
    final statusColor = connectedOk ? TaskUi.brandInk : TaskUi.danger;
    final items = <Widget>[
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            connectedOk ? Icons.check_circle_outline_rounded : Icons.remove_circle_outline_rounded,
            size: 17,
            color: statusColor,
          ),
          const SizedBox(width: 4),
          Text(
            connectedLabel,
            key: const Key('task-connection-chip'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: statusColor),
          ),
        ],
      ),
      if (middleText != null && middleText!.isNotEmpty)
        Text(
          middleText!,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: TaskUi.ink,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      if (storageText != null && storageText!.isNotEmpty)
        Text(
          storageText!,
          key: const Key('task-v5-telemetry-storage'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: storageAlert ? TaskUi.danger : TaskUi.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
    ];
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Container(
      key: const Key('task-v5-telemetry-strip'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: TaskUi.gutter, vertical: 8),
      decoration: const BoxDecoration(
        color: TaskUi.band,
        border: Border(
          top: BorderSide(color: TaskUi.sep, width: 1),
          bottom: BorderSide(color: TaskUi.sep, width: 1),
        ),
      ),
      child: scale >= 1.25
          ? Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: items,
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i == items.length - 1 && items.length > 1)
                    Flexible(child: items[i])
                  else
                    items[i],
                  if (i != items.length - 1)
                    Container(
                      width: 1,
                      height: 13,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      color: const Color(0xFFD7D6CE),
                    ),
                ],
              ],
            ),
    );
  }
}

/// V5 盾牌安全锚点（高对比度，每屏最多出现 1 次，紧贴高顾虑动作）。
class TaskV5SafetyAnchor extends StatelessWidget {
  const TaskV5SafetyAnchor({
    super.key,
    required this.text,
    this.centered = false,
  });

  final String text;
  final bool centered;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      const Icon(Icons.verified_user_outlined, size: 18, color: TaskUi.ink2),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w400,
            color: TaskUi.ink2,
            height: 1.4,
          ),
        ),
      ),
    ],
  );
}

/// V5 区块轻分隔带（8px 柔灰通栏，替代卡片间距）。
class TaskV5BandGap extends StatelessWidget {
  const TaskV5BandGap({super.key});

  @override
  Widget build(BuildContext context) => Container(
    height: 8,
    color: TaskUi.sepBand,
  );
}

/// V5 纯白细线平铺行（支持主副文案、状态提示与右侧操作文字 + 箭头，热区 ≥ 56px）。
class TaskV5FlatRow extends StatelessWidget {
  const TaskV5FlatRow({
    super.key,
    required this.title,
    this.subtitle,
    this.statusText,
    this.statusColor,
    this.statusIcon,
    this.trailingText,
    this.leading,
    this.onTap,
    this.enabled = true,
    this.disabledBadge,
    this.showBottomDivider = true,
  });

  final String title;
  final String? subtitle;
  final String? statusText;
  final Color? statusColor;
  final IconData? statusIcon;
  final String? trailingText;
  final Widget? leading;
  final VoidCallback? onTap;
  final bool enabled;
  final String? disabledBadge;
  final bool showBottomDivider;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TaskUi.rowMinHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: TaskUi.gutter, vertical: 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: TaskUi.ink,
                          height: 1.3,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w400,
                            color: TaskUi.ink2,
                            height: 1.4,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                      if (statusText != null && statusText!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (statusIcon != null) ...[
                              Icon(statusIcon, size: 17, color: statusColor ?? TaskUi.ink2),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                statusText!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w500,
                                  color: statusColor ?? TaskUi.ink2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (!enabled && disabledBadge != null && disabledBadge!.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: TaskUi.band,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      disabledBadge!,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: TaskUi.ink2,
                      ),
                    ),
                  )
                else if (trailingText != null && trailingText!.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        trailingText!,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          color: enabled ? TaskUi.brandInk : TaskUi.ink3,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 21,
                        color: enabled ? TaskUi.brandInk : TaskUi.ink3,
                      ),
                    ],
                  )
                else
                  const Icon(Icons.chevron_right_rounded, size: 20, color: TaskUi.ink3),
              ],
            ),
          ),
        ),
      ),
      if (showBottomDivider)
        const Padding(
          padding: EdgeInsets.only(left: TaskUi.gutter),
          child: Divider(height: 1, thickness: 1, color: TaskUi.sep),
        ),
    ],
  );
}

/// V5 屏 2 1+3 真实鸟片画廊（仅在有真实缩略图时渲染，点任意鸟片直达暗室放大精挑）。
class TaskV5PhotoMosaic extends StatelessWidget {
  const TaskV5PhotoMosaic({
    super.key,
    required this.photos,
    this.totalCount,
    this.onTapPhoto,
    this.onTapMore,
  });

  final List<PhotoSummary> photos;
  final int? totalCount;
  final ValueChanged<PhotoSummary>? onTapPhoto;
  final VoidCallback? onTapMore;

  @override
  Widget build(BuildContext context) {
    final withThumbs = photos
        .where((p) => p.preview.thumbnailUri != null && p.preview.thumbnailUri.toString().isNotEmpty)
        .take(4)
        .toList(growable: false);
    if (withThumbs.isEmpty) return const SizedBox.shrink();

    final deps = BirdCompanionScope.maybeOf(context);
    final deviceNamespace = deps?.deviceSessionCubit.state.device?.id;
    final remaining = totalCount != null && totalCount! > withThumbs.length
        ? totalCount! - withThumbs.length
        : 0;

    Widget tile(
      PhotoSummary photo, {
      bool showHintPill = false,
      int moreCount = 0,
    }) {
      final speciesLabel = photo.displaySpecies?.trim();
      final img = ProgressivePhotoImage(
        photo: photo,
        kind: MediaAssetKind.thumbnail,
        loader: deps?.mediaAssetService,
        coordinator: deps?.mediaAssetCoordinator,
        deviceNamespace: deviceNamespace,
        fit: BoxFit.cover,
        legacyCacheVariant: 'task-home-thumb',
        placeholderBuilder: (_) => Container(color: TaskUi.band),
        failureBuilder: (_, _, _) => Container(
          color: TaskUi.band,
          alignment: Alignment.center,
          child: const Icon(Icons.photo_outlined, size: 22, color: TaskUi.ink3),
        ),
      );
      return Semantics(
        button: onTapPhoto != null,
        label: speciesLabel != null && speciesLabel.isNotEmpty
            ? '放大查看并挑片：$speciesLabel'
            : '放大查看并挑片',
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              key: Key('task-v5-mosaic-tile-${photo.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: onTapPhoto == null ? null : () => onTapPhoto!(photo),
              child: img,
            ),
            if (showHintPill && onTapPhoto != null)
              Positioned(
                left: 8,
                bottom: 8,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xA60D0F0E),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.zoom_in_rounded, size: 15, color: Colors.white),
                        SizedBox(width: 4),
                        Text(
                          '点图精挑',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: Colors.white,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (moreCount > 0 && onTapMore != null)
              Positioned(
                right: 6,
                bottom: 6,
                child: GestureDetector(
                  key: const Key('task-v5-mosaic-more'),
                  onTap: onTapMore,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xB80D0F0E),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '+$moreCount',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        height: 1.15,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    if (withThumbs.length == 1) {
      return ClipRRect(
        key: const Key('task-v5-photo-mosaic'),
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 186,
          width: double.infinity,
          child: tile(withThumbs.first, showHintPill: true, moreCount: remaining),
        ),
      );
    }

    return ClipRRect(
      key: const Key('task-v5-photo-mosaic'),
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 186,
        child: Row(
          children: [
            Expanded(
              flex: 118,
              child: SizedBox.expand(
                child: tile(withThumbs[0], showHintPill: true),
              ),
            ),
            const SizedBox(width: 3),
            Expanded(
              flex: 100,
              child: withThumbs.length == 2
                  ? SizedBox.expand(child: tile(withThumbs[1], moreCount: remaining))
                  : Column(
                      children: [
                        Expanded(flex: 106, child: SizedBox.expand(child: tile(withThumbs[1]))),
                        const SizedBox(height: 3),
                        Expanded(
                          flex: 100,
                          child: withThumbs.length == 3
                              ? SizedBox.expand(child: tile(withThumbs[2], moreCount: remaining))
                              : Row(
                                  children: [
                                    Expanded(child: SizedBox.expand(child: tile(withThumbs[2]))),
                                    const SizedBox(width: 3),
                                    Expanded(
                                      child: SizedBox.expand(
                                        child: tile(withThumbs[3], moreCount: remaining),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// V5 屏 1「用手机识鸟」预留轻入口说明弹层（不承诺未上线云同步能力）。
Future<void> showTaskV5PhoneBirdIdSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: TaskUi.canvas,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (sheetContext) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 4, TaskUi.gutter, 20),
      child: Column(
        key: const Key('task-v5-phone-bird-id-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '用手机识鸟',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: TaskUi.ink),
          ),
          const SizedBox(height: 10),
          const Text(
            '该入口用于没有带拍鸟盒子时，从手机相册选一张鸟片识别鸟种。手机识鸟服务正在接入中，当前请先连接拍鸟盒子进行批量认鸟与挑片。',
            style: TextStyle(fontSize: 15, color: TaskUi.ink2, height: 1.5),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () => Navigator.of(sheetContext).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: TaskUi.brand,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, TaskUi.primaryButtonHeight),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
              textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
            ),
            child: const Text('知道了'),
          ),
        ],
      ),
    ),
  ),
);
