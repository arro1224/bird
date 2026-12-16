import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v5_help_sheet.dart';
import 'package:flutter/material.dart';

class TaskPageFrame extends StatelessWidget {
  const TaskPageFrame({super.key, required this.title, required this.child, this.subtitle, this.actions});
  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: TaskUi.paper,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          TaskFlowHeader(
            title: title,
            subtitle: subtitle,
            actions: actions,
            onBack: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: SingleChildScrollView(
              key: const PageStorageKey<String>('task-page-frame-scroll'),
              padding: EdgeInsets.fromLTRB(TaskUi.gutter, subtitle == null ? 16 : 12, TaskUi.gutter, 28),
              child: child,
            ),
          ),
        ],
      ),
    ),
  );
}

class TaskFlowHeader extends StatelessWidget {
  const TaskFlowHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.subtitle,
    this.actions,
    this.backButtonKey = const Key('task-page-back-button'),
  });

  final String title;
  final String? subtitle;
  final VoidCallback onBack;
  final List<Widget>? actions;
  final Key backButtonKey;

  @override
  Widget build(BuildContext context) {
    final hasActions = actions != null && actions!.isNotEmpty;
    return Container(
      key: const Key('task-flow-header'),
      width: double.infinity,
      decoration: const BoxDecoration(
        color: TaskUi.canvas,
        border: Border(bottom: BorderSide(color: TaskUi.sep, width: 1)),
      ),
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 48,
            child: NavigationToolbar(
              centerMiddle: true,
              middleSpacing: 4,
              leading: TextButton.icon(
                key: backButtonKey,
                onPressed: onBack,
                icon: const Icon(Icons.chevron_left_rounded, size: 22),
                label: const Text('返回'),
                style: TextButton.styleFrom(
                  foregroundColor: TaskUi.ink,
                  minimumSize: const Size(0, TaskUi.minTouch),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
              ),
              middle: Text(
                title,
                key: const Key('task-flow-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: TaskUi.ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              trailing: hasActions
                  ? IconTheme(
                      data: const IconThemeData(color: TaskUi.ink),
                      child: Row(mainAxisSize: MainAxisSize.min, children: actions!),
                    )
                  : TextButton.icon(
                      onPressed: () => showTaskV5HelpSheet(context, helpContext: TaskV5HelpContext.connected),
                      icon: const Icon(Icons.help_outline_rounded, size: 19),
                      label: const Text('帮助'),
                      style: TextButton.styleFrom(
                        foregroundColor: TaskUi.ink2,
                        minimumSize: const Size(0, TaskUi.minTouch),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                      ),
                    ),
            ),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
              child: Text(
                subtitle!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(color: TaskUi.ink2, fontSize: 14, fontWeight: FontWeight.w500),
              ),
            ),
        ],
      ),
    );
  }
}

class TaskActionButton extends StatelessWidget {
  const TaskActionButton(this.label, {super.key, required this.onPressed, this.filled = true});
  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  @override
  Widget build(BuildContext context) => filled
      ? TaskV4bPrimaryButton(label: label, onPressed: onPressed)
      : TaskV4bSecondaryButton(label: label, onPressed: onPressed);
}
