import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_bird_silhouette.dart';
import 'package:flutter/material.dart';

/// V4B 第一层：深墨松青 / 深林绿主舞台，带右下角飞鸟剪影负形。
class TaskV4bStageHeader extends StatelessWidget {
  const TaskV4bStageHeader({
    super.key,
    required this.child,
    this.done = false,
    this.darkRoom = false,
    this.showBird = true,
    this.heroBird = false,
    this.overlapBottom = false,
    this.compact = false,
    this.includeStatusBar = false,
    this.topBanner,
  });

  final Widget child;
  final bool done;
  final bool darkRoom;
  final bool showBird;
  final bool heroBird;
  final bool overlapBottom;
  final bool compact;
  final bool includeStatusBar;
  final Widget? topBanner;

  @override
  Widget build(BuildContext context) {
    final bg = darkRoom
        ? TaskUi.stageDark
        : (done ? TaskUi.stageDone : TaskUi.stage);
    final statusBarTop = includeStatusBar ? MediaQuery.paddingOf(context).top : 0.0;
    return DecoratedBox(
      decoration: BoxDecoration(color: bg),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          if (showBird)
            Positioned(
              right: heroBird ? 4 : 2,
              top: statusBarTop + (heroBird ? 78 : 84),
              child: IgnorePointer(
                child: TaskV4bBirdSilhouette(
                  color: TaskUi.stageText.withValues(alpha: heroBird ? .20 : .12),
                  width: heroBird ? 118 : 108,
                  height: heroBird ? 114 : 104,
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (topBanner != null)
                topBanner!
              else if (statusBarTop > 0)
                SizedBox(height: statusBarTop),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  TaskUi.gutter,
                  compact ? 4 : 12,
                  TaskUi.gutter,
                  overlapBottom ? 44 : (compact ? 8 : 22),
                ),
                child: child,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// V4B 暗底带字药丸按钮（如「帮助」「切到快挑」），触控 ≥ 48px。
class TaskV4bStagePillButton extends StatelessWidget {
  const TaskV4bStagePillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      foregroundColor: TaskUi.stageText,
      backgroundColor: Colors.white.withValues(alpha: .06),
      side: const BorderSide(color: Color(0x47F6F2E9), width: 1.2),
      shape: const StadiumBorder(),
      minimumSize: const Size(0, TaskUi.minTouch),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: TaskUi.stageText),
          const SizedBox(width: 5),
        ],
        Text(label),
      ],
    ),
  );
}

/// V4B 暗底带字返回按钮（0 纯图标，触控 ≥ 48px）。
class TaskV4bStageBackButton extends StatelessWidget {
  const TaskV4bStageBackButton({
    super.key,
    required this.onPressed,
    this.label = '返回',
  });

  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onPressed,
    icon: const Icon(Icons.chevron_left_rounded, size: 24),
    label: Text(label),
    style: TextButton.styleFrom(
      foregroundColor: TaskUi.stageText,
      minimumSize: const Size(0, TaskUi.minTouch),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
    ),
  );
}

/// V4B 第二层：跨层焦点浮卡（向上叠压深墨舞台 26px）。
class TaskV4bFocusCard extends StatelessWidget {
  const TaskV4bFocusCard({
    super.key,
    required this.child,
    this.overlap = true,
  });

  final Widget child;
  final bool overlap;

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: Offset(0, overlap ? -26 : 0),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: TaskUi.gutter),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: TaskUi.surface,
          borderRadius: BorderRadius.circular(TaskUi.cardRadius),
          border: Border.all(color: TaskUi.hair, width: 1.2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1C172721),
              blurRadius: 22,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(TaskUi.cardPadding),
          child: child,
        ),
      ),
    ),
  );
}

/// V4B 主按钮：58px 高深林绿，圆角 15px，对比度 9.21:1。
class TaskV4bPrimaryButton extends StatelessWidget {
  const TaskV4bPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: loading ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: TaskUi.forest,
        foregroundColor: Colors.white,
        disabledBackgroundColor: TaskUi.forest.withValues(alpha: .45),
        disabledForegroundColor: Colors.white.withValues(alpha: .85),
        minimumSize: const Size(double.infinity, TaskUi.primaryButtonHeight),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TaskUi.buttonRadius),
        ),
        textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: 0.3),
      ),
      child: loading
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
            )
          : Text(label, textAlign: TextAlign.center),
    ),
  );
}

/// V4B 宣纸轻次按钮（52px）或柔红取消按钮（dangerSoft = true）。
class TaskV4bSecondaryButton extends StatelessWidget {
  const TaskV4bSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.dangerSoft = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool dangerSoft;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: dangerSoft ? TaskUi.dangerSoft : TaskUi.paper,
        foregroundColor: dangerSoft ? TaskUi.danger : TaskUi.ink,
        side: BorderSide(
          color: dangerSoft ? TaskUi.dangerBorder : TaskUi.line,
          width: 1.3,
        ),
        minimumSize: const Size(double.infinity, TaskUi.secondaryButtonHeight),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TaskUi.buttonRadius),
        ),
        textStyle: const TextStyle(fontSize: 18.5, fontWeight: FontWeight.w600),
      ),
      child: Text(label, textAlign: TextAlign.center),
    ),
  );
}

/// V4B 深墨舞台内动作按钮（如「暂停整理」「取消整理」）。
class TaskV4bStageActionButton extends StatelessWidget {
  const TaskV4bStageActionButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      foregroundColor: TaskUi.stageText,
      backgroundColor: Colors.white.withValues(alpha: .07),
      side: const BorderSide(color: Color(0x40F6F2E9), width: 1.2),
      minimumSize: const Size(0, TaskUi.secondaryButtonHeight),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
    ),
    child: Text(label, textAlign: TextAlign.center),
  );
}

/// V4B 4px 深陶土红左竖条锚线异常块（四段式文案：标题 / 影响 / 绿色定心句）。
class TaskV4bLeftAnchorError extends StatelessWidget {
  const TaskV4bLeftAnchorError({
    super.key,
    required this.title,
    required this.detail,
    this.reassurance,
  });

  final String title;
  final String detail;
  final String? reassurance;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
    decoration: const BoxDecoration(
      border: Border(left: BorderSide(color: TaskUi.danger, width: 4)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: TaskUi.danger,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          detail,
          style: const TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w600,
            color: TaskUi.ink,
            height: 1.45,
          ),
        ),
        if (reassurance != null && reassurance!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            reassurance!,
            style: const TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: TaskUi.forest,
              height: 1.4,
            ),
          ),
        ],
      ],
    ),
  );
}

/// V4B 第三层：宣纸发丝线键值行（支持 1.35x 老年大字自动堆叠、可选右侧「更换」按钮）。
class TaskV4bHairlineRow extends StatelessWidget {
  const TaskV4bHairlineRow({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.showDivider = true,
  });

  final String label;
  final String value;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool showDivider;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 118,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                  color: TaskUi.ink2,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: actionLabel != null
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.end,
                children: [
                  Text(
                    value,
                    textAlign: actionLabel != null ? TextAlign.start : TextAlign.end,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: TaskUi.ink,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      textAlign: actionLabel != null ? TextAlign.start : TextAlign.end,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w400,
                        color: TaskUi.ink2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: TaskUi.brandInk,
                  side: const BorderSide(color: TaskUi.brandBorder, width: 1.2),
                  minimumSize: const Size(0, TaskUi.minTouch),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600),
                ),
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
      if (showDivider) const Divider(height: 1, thickness: 1, color: TaskUi.hair),
    ],
  );
}

/// V4B 22 屏：帮助说明底部弹层（01–04 精炼人话 + 可选低频入口）。
Future<void> showTaskV4bHelpSheet(
  BuildContext context, {
  VoidCallback? onViewFiles,
  VoidCallback? onRestartBatch,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: TaskUi.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (sheetContext) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '用前知道这 4 件事',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: TaskUi.ink),
          ),
          const SizedBox(height: 14),
          const _HelpLine('01', '插卡自动认鸟，拿不准的才留给你挑'),
          const _HelpLine('02', '整理存盘可走开，完前别拔卡和硬盘'),
          const _HelpLine('03', '不要这张只不存盘，相机卡原片不动'),
          const _HelpLine('04', '硬盘重名默认跳过，绝不覆盖旧照片'),
          if (onViewFiles != null || onRestartBatch != null) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1, thickness: 1, color: TaskUi.hair),
            ),
            if (onViewFiles != null)
              _HelpLinkRow(
                label: '看这批的文件清单',
                action: '查看',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onViewFiles();
                },
              ),
            if (onRestartBatch != null)
              _HelpLinkRow(
                label: '重新整理这一批',
                action: '重来',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onRestartBatch();
                },
              ),
          ],
          const SizedBox(height: 16),
          TaskV4bPrimaryButton(
            label: '我知道了',
            onPressed: () => Navigator.of(sheetContext).pop(),
          ),
        ],
      ),
    ),
  ),
);

class _HelpLine extends StatelessWidget {
  const _HelpLine(this.no, this.text);
  final String no;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          no,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: TaskUi.forest),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: TaskUi.ink, height: 1.4),
          ),
        ),
      ],
    ),
  );
}

class _HelpLinkRow extends StatelessWidget {
  const _HelpLinkRow({required this.label, required this.action, required this.onTap});
  final String label;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: TaskUi.minTouch),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: TaskUi.ink),
            ),
          ),
          Text(
            '$action ›',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: TaskUi.forest),
          ),
        ],
      ),
    ),
  );
}
