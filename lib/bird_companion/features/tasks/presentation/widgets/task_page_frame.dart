import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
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
      color: TaskUi.stage,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              TextButton.icon(
                key: backButtonKey,
                onPressed: onBack,
                icon: const Icon(Icons.chevron_left_rounded, size: 22),
                label: const Text('返回'),
                style: TextButton.styleFrom(
                  foregroundColor: TaskUi.stageText,
                  minimumSize: const Size(0, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              const Spacer(),
              if (hasActions)
                IconTheme(
                  data: const IconThemeData(color: TaskUi.stageText),
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions!),
                )
              else
                TaskV4bStagePillButton(
                  icon: Icons.help_outline_rounded,
                  label: '帮助',
                  onPressed: () => showTaskV4bHelpSheet(context),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Center(
            child: Text(
              title,
              key: const Key('task-flow-title'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: TaskUi.stageText,
                fontSize: 21,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: TaskUi.stageSub, fontSize: 15.5, fontWeight: FontWeight.w600),
            ),
          ],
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
