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
            icon: const Icon(Icons.help_outline_rounded, size: 20),
            label: const Text('使用帮助'),
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.brandInk,
              minimumSize: const Size(0, TaskUi.minTouch),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w500),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 6, TaskUi.gutter, 4),
      child: Container(
        key: const Key('task-v5-telemetry-strip'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: connectedOk ? TaskUi.brandSoft : TaskUi.dangerBand,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: connectedOk ? TaskUi.brandBorder : TaskUi.danger.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
        child: scale >= 1.25
            ? Wrap(
                spacing: 12,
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
                    if (i != items.length - 1) const SizedBox(width: 10),
                  ],
                ],
              ),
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
    this.trailingColor,
    this.trailingIcon,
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
  final Color? trailingColor;
  final IconData? trailingIcon;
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
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: TaskUi.gutter, vertical: 10),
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
                      if (trailingIcon != null && enabled) ...[
                        Icon(
                          trailingIcon,
                          size: 18,
                          color: trailingColor ?? TaskUi.brandInk,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        trailingText!,
                        style: TextStyle(
                          fontSize: 17.5,
                          fontWeight: trailingColor != null ? FontWeight.w600 : FontWeight.w500,
                          color: enabled ? (trailingColor ?? TaskUi.brandInk) : TaskUi.ink3,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 21,
                        color: enabled ? (trailingColor ?? TaskUi.brandInk) : TaskUi.ink3,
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

/// 按主鸟检测框（SubjectBox）与卡片宽高比计算 BoxFit.cover 的对齐焦点，
/// 着重对准鸟头与上半躯干（水平居中、竖直偏上 35%）；无框时默认温和偏上避免竖图切头。
Alignment computeBirdFocusAlignment({
  required PhotoSummary photo,
  required double cardAspectRatio,
  SubjectBox? focusBox,
}) {
  final fx = focusBox == null ? 0.5 : (focusBox.x + focusBox.width * 0.5).clamp(0.0, 1.0);
  final fy = focusBox == null ? 0.36 : (focusBox.y + focusBox.height * 0.35).clamp(0.0, 1.0);
  final w = photo.preview.width;
  final h = photo.preview.height;
  if (w != null && h != null && w > 0 && h > 0 && cardAspectRatio > 0) {
    final imgAspect = w / h;
    if (imgAspect < cardAspectRatio) {
      final visH = (imgAspect / cardAspectRatio).clamp(0.05, 0.999);
      final top = (fy - visH / 2).clamp(0.0, 1.0 - visH);
      final ay = (top / (1.0 - visH)) * 2.0 - 1.0;
      return Alignment(0, ay.clamp(-1.0, 1.0));
    }
    if (imgAspect > cardAspectRatio) {
      final visW = (cardAspectRatio / imgAspect).clamp(0.05, 0.999);
      final left = (fx - visW / 2).clamp(0.0, 1.0 - visW);
      final ax = (left / (1.0 - visW)) * 2.0 - 1.0;
      return Alignment(ax.clamp(-1.0, 1.0), 0);
    }
  }
  return Alignment((fx * 2 - 1).clamp(-1.0, 1.0), (fy * 2 - 1).clamp(-1.0, 1.0));
}

/// V5 屏 2 重叠卡片鸟片预览：正面主卡 + 底部层次叠放卡片，左右滑动或点底边叠层切换下一张，
/// 自动聚焦鸟头与上半躯干，点主卡直达该照片的暗室精挑。
class TaskV5PhotoMosaic extends StatefulWidget {
  const TaskV5PhotoMosaic({
    super.key,
    required this.photos,
    this.focusBoxes = const {},
    this.totalCount,
    this.onTapPhoto,
    this.onTapMore,
  });

  final List<PhotoSummary> photos;
  final Map<String, SubjectBox> focusBoxes;
  final int? totalCount;
  final ValueChanged<PhotoSummary>? onTapPhoto;
  final VoidCallback? onTapMore;

  @override
  State<TaskV5PhotoMosaic> createState() => _TaskV5PhotoMosaicState();
}

class _TaskV5PhotoMosaicState extends State<TaskV5PhotoMosaic> with SingleTickerProviderStateMixin {
  static const double _frontHeight = 188;
  static const double _stackDepth = 14;

  late final AnimationController _animController;
  Animation<double>? _offsetAnim;
  int _activeIndex = 0;
  double _dragOffset = 0;
  int _pendingStep = 0;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(vsync: this, duration: const Duration(milliseconds: 210))
      ..addListener(() {
        final anim = _offsetAnim;
        if (anim != null && mounted) setState(() => _dragOffset = anim.value);
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          final step = _pendingStep;
          _pendingStep = 0;
          _offsetAnim = null;
          setState(() {
            if (step != 0) _activeIndex += step;
            _dragOffset = 0;
          });
        }
      });
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  List<PhotoSummary> _orderedCards() {
    final rawThumbs = widget.photos
        .where((p) => p.preview.thumbnailUri != null && p.preview.thumbnailUri.toString().isNotEmpty)
        .toList(growable: false);
    if (rawThumbs.isEmpty) return const [];
    int thumbRank(PhotoSummary p) => switch (p.preview.thumbnailStatus) {
      MediaAssetStatus.ready || MediaAssetStatus.legacy => 0,
      MediaAssetStatus.failed => 2,
      _ => 1,
    };
    return ([...rawThumbs]..sort((a, b) => thumbRank(a).compareTo(thumbRank(b)))).take(4).toList(growable: false);
  }

  void _animateOffset({required double target, required int step}) {
    _pendingStep = step;
    _offsetAnim = Tween<double>(begin: _dragOffset, end: target).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _animController.forward(from: 0);
  }

  void _flipStep(double width, int step) {
    if (_animController.isAnimating) return;
    final target = step > 0 ? -width * 0.92 : width * 0.92;
    _animateOffset(target: target, step: step);
  }

  @override
  Widget build(BuildContext context) {
    final cards = _orderedCards();
    if (cards.isEmpty) return const SizedBox.shrink();

    final count = cards.length;
    final currentIdx = ((_activeIndex % count) + count) % count;
    final deps = BirdCompanionScope.maybeOf(context);
    final deviceNamespace = deps?.deviceSessionCubit.state.device?.id;
    final allowNetworkFallback = deps?.deviceSessionCubit.state.isConnected ?? true;
    final hasStack = count > 1;
    final totalHeight = hasStack ? _frontHeight + _stackDepth : _frontHeight;

    return SizedBox(
      key: const Key('task-v5-photo-mosaic'),
      height: totalHeight,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0 ? constraints.maxWidth : 360.0;
          final cardAspect = width / _frontHeight;
          final dragProgress = (_dragOffset.abs() / (width * 0.55)).clamp(0.0, 1.0);
          final visibleDepths = count >= 3 ? [2, 1, 0] : (count == 2 ? [1, 0] : [0]);

          Widget buildCardImage(PhotoSummary photo) => ProgressivePhotoImage(
            photo: photo,
            kind: MediaAssetKind.thumbnail,
            loader: deps?.mediaAssetService,
            coordinator: deps?.mediaAssetCoordinator,
            deviceNamespace: deviceNamespace,
            allowNetworkFallback: allowNetworkFallback,
            fit: BoxFit.cover,
            alignment: computeBirdFocusAlignment(
              photo: photo,
              cardAspectRatio: cardAspect,
              focusBox: widget.focusBoxes[photo.id],
            ),
            legacyCacheVariant: 'task-home-thumb',
            placeholderBuilder: (_) => Container(color: TaskUi.band),
            failureBuilder: (_, _, _) => Container(
              color: TaskUi.band,
              alignment: Alignment.center,
              child: const Icon(Icons.photo_outlined, size: 22, color: TaskUi.ink3),
            ),
          );

          Widget buildLayer(int depth) {
            final photo = cards[(currentIdx + depth) % count];
            final isFront = depth == 0;
            final effDepth = isFront ? 0.0 : (depth - dragProgress).clamp(0.0, 2.0);
            final inset = effDepth * 10.0;
            final top = effDepth * 7.0;
            final dimAlpha = isFront ? 0.0 : (effDepth * 0.11).clamp(0.0, 0.24);
            final speciesLabel = photo.displaySpecies?.trim();
            final indicatorText = speciesLabel != null && speciesLabel.isNotEmpty
                ? '$speciesLabel · ${currentIdx + 1}/$count'
                : '${currentIdx + 1}/$count';

            Widget card = Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isFront ? Colors.white.withValues(alpha: 0.9) : TaskUi.sep,
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Color.fromRGBO(13, 15, 14, isFront ? 0.14 : 0.07),
                    blurRadius: isFront ? 14 : 8,
                    offset: Offset(0, isFront ? 5 : 3),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    buildCardImage(photo),
                    if (dimAlpha > 0) ColoredBox(color: Color.fromRGBO(13, 15, 14, dimAlpha)),
                    if (isFront && widget.onTapPhoto != null)
                      Positioned(
                        left: 10,
                        bottom: 10,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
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
                                  '点图预览',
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
                    if (isFront && hasStack)
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: IgnorePointer(
                          child: Container(
                            key: const Key('task-v5-deck-indicator'),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                            decoration: BoxDecoration(
                              color: const Color(0xA60D0F0E),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.swap_horiz_rounded, size: 15, color: Colors.white),
                                const SizedBox(width: 4),
                                Text(
                                  indicatorText,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white,
                                    height: 1.15,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );

            if (isFront) {
              final angle = (_dragOffset / width) * 0.05;
              final opacity = (1.0 - dragProgress * 0.25).clamp(0.75, 1.0);
              card = Semantics(
                button: widget.onTapPhoto != null,
                label: speciesLabel != null && speciesLabel.isNotEmpty
                    ? '放大查看并挑片：$speciesLabel，左右滑动切换照片'
                    : '放大查看并挑片，左右滑动切换照片',
                child: GestureDetector(
                  key: Key('task-v5-mosaic-tile-${photo.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTapPhoto == null ? null : () => widget.onTapPhoto!(photo),
                  onHorizontalDragStart: hasStack
                      ? (_) {
                          if (_animController.isAnimating) _animController.stop();
                        }
                      : null,
                  onHorizontalDragUpdate: hasStack
                      ? (details) => setState(() => _dragOffset += details.delta.dx)
                      : null,
                  onHorizontalDragEnd: hasStack
                      ? (details) {
                          final vx = details.velocity.pixelsPerSecond.dx;
                          if (_dragOffset < -width * 0.18 || vx < -260) {
                            _animateOffset(target: -width * 0.92, step: 1);
                          } else if (_dragOffset > width * 0.18 || vx > 260) {
                            _animateOffset(target: width * 0.92, step: -1);
                          } else {
                            _animateOffset(target: 0, step: 0);
                          }
                        }
                      : null,
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(_dragOffset, 0),
                      child: Transform.rotate(angle: angle, child: card),
                    ),
                  ),
                ),
              );
            }

            return Positioned(
              top: top,
              left: inset,
              right: inset,
              height: _frontHeight,
              child: card,
            );
          }

          return Stack(
            clipBehavior: Clip.none,
            children: [
              for (final depth in visibleDepths) buildLayer(depth),
              if (hasStack)
                Positioned(
                  left: 11,
                  right: 11,
                  bottom: 0,
                  height: _stackDepth,
                  child: GestureDetector(
                    key: const Key('task-v5-deck-next-edge'),
                    behavior: HitTestBehavior.translucent,
                    onTap: () => _flipStep(width, 1),
                  ),
                ),
            ],
          );
        },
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
