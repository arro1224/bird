import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';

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
  Widget build(BuildContext context) {
    final rowContent = Padding(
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
                textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
    return Column(
      children: [
        if (onAction != null)
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(8),
            child: rowContent,
          )
        else
          rowContent,
        if (showDivider) const Divider(height: 1, thickness: 1, color: TaskUi.hair),
      ],
    );
  }
}
