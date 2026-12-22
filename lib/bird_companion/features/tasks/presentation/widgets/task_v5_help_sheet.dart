import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';

/// V5 当页强相关帮助抽屉的场景上下文。
enum TaskV5HelpContext {
  offline,
  connected,
  review,
  copy,
}

/// V5 当页强相关、可上拉全屏（手势 + 按钮双通道）的三层帮助抽屉。
///
/// 遵循全局 `bottomSheetTheme` 已有 `showDragHandle: true`，不重复手画短横线。
Future<void> showTaskV5HelpSheet(
  BuildContext context, {
  required TaskV5HelpContext helpContext,
  VoidCallback? onViewFiles,
  VoidCallback? onRestartBatch,
  VoidCallback? onOpenHelpCenter,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: TaskUi.canvas,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (sheetContext) => _TaskV5HelpSheetBody(
    helpContext: helpContext,
    onViewFiles: onViewFiles,
    onRestartBatch: onRestartBatch,
    onOpenHelpCenter: onOpenHelpCenter ?? () => Navigator.of(context, rootNavigator: false).pushNamed(BirdRoutes.settingsHelp),
  ),
);

class _TaskV5HelpSheetBody extends StatefulWidget {
  const _TaskV5HelpSheetBody({
    required this.helpContext,
    this.onViewFiles,
    this.onRestartBatch,
    this.onOpenHelpCenter,
  });

  final TaskV5HelpContext helpContext;
  final VoidCallback? onViewFiles;
  final VoidCallback? onRestartBatch;
  final VoidCallback? onOpenHelpCenter;

  @override
  State<_TaskV5HelpSheetBody> createState() => _TaskV5HelpSheetBodyState();
}

class _TaskV5HelpSheetBodyState extends State<_TaskV5HelpSheetBody> {
  static const double _halfSize = 0.62;
  static const double _fullSize = 0.96;

  final _dragController = DraggableScrollableController();
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _dragController.addListener(_onExtentChanged);
  }

  @override
  void dispose() {
    _dragController.removeListener(_onExtentChanged);
    _dragController.dispose();
    super.dispose();
  }

  void _onExtentChanged() {
    if (!_dragController.isAttached) return;
    final nextExpanded = _dragController.size >= 0.85;
    if (nextExpanded != _expanded && mounted) {
      setState(() => _expanded = nextExpanded);
    }
  }

  void _toggleFullScreen() {
    final target = _expanded ? _halfSize : _fullSize;
    if (_dragController.isAttached) {
      _dragController.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final spec = _helpSpec(widget.helpContext);
    return DraggableScrollableSheet(
      key: const Key('task-v5-help-sheet'),
      controller: _dragController,
      expand: false,
      initialChildSize: _halfSize,
      minChildSize: 0.4,
      maxChildSize: _fullSize,
      snap: true,
      snapSizes: const [_halfSize, _fullSize],
      builder: (context, scrollController) => SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 2, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      spec.title,
                      key: const Key('task-v5-help-title'),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: TaskUi.ink,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('task-v5-help-toggle-full'),
                    onPressed: _toggleFullScreen,
                    style: TextButton.styleFrom(
                      foregroundColor: TaskUi.brandInk,
                      minimumSize: const Size(0, TaskUi.minTouch),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500),
                    ),
                    child: Text(_expanded ? '收起半屏' : '展开全屏'),
                  ),
                  TextButton(
                    key: const Key('task-v5-help-close'),
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: TaskUi.ink2,
                      minimumSize: const Size(0, TaskUi.minTouch),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500),
                    ),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: TaskUi.sep),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 16, TaskUi.gutter, 24),
                children: [
                  // 第一层：本页最常见卡点
                  Text(
                    spec.tier1Title,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      color: TaskUi.ink3,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (var i = 0; i < spec.tier1Steps.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${i + 1}.',
                            style: const TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w600,
                              color: TaskUi.brandInk,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              spec.tier1Steps[i],
                              style: const TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w400,
                                color: TaskUi.ink,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  // 第二层：本页安全边界与结果说明
                  Text(
                    spec.tier2Title,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      color: TaskUi.ink3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: TaskUi.band,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(Icons.verified_user_outlined, size: 20, color: TaskUi.brandInk),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                spec.tier2Headline,
                                style: const TextStyle(
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w600,
                                  color: TaskUi.ink,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                spec.tier2Body,
                                style: const TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w400,
                                  color: TaskUi.ink2,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 第三层：低频延伸参考（默认折叠）
                  Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      key: const Key('task-v5-help-tier3'),
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 10),
                      title: Text(
                        spec.tier3Title,
                        style: const TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w600,
                          color: TaskUi.ink,
                        ),
                      ),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            spec.tier3Body,
                            style: const TextStyle(
                              fontSize: 16.5,
                              color: TaskUi.ink2,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, thickness: 1, color: TaskUi.sep),
                  if (widget.onViewFiles != null)
                    _HelpActionRow(
                      key: const Key('task-v5-help-view-files'),
                      label: '看这批的文件清单',
                      trailing: '查看',
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onViewFiles!();
                      },
                    ),
                  if (widget.onRestartBatch != null)
                    _HelpActionRow(
                      key: const Key('task-v5-help-restart-batch'),
                      label: '重新整理这一批',
                      trailing: '重来',
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onRestartBatch!();
                      },
                    ),
                  if (widget.onOpenHelpCenter != null)
                    _HelpActionRow(
                      key: const Key('task-v5-help-open-center'),
                      label: '更多使用说明与常见问题',
                      trailing: '帮助中心',
                      showDivider: false,
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onOpenHelpCenter!();
                      },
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

class _HelpActionRow extends StatelessWidget {
  const _HelpActionRow({
    super.key,
    required this.label,
    required this.trailing,
    required this.onTap,
    this.showDivider = true,
  });

  final String label;
  final String trailing;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TaskUi.minTouch),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w500,
                      color: TaskUi.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  trailing,
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w500,
                    color: TaskUi.brandInk,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.chevron_right_rounded, size: 18, color: TaskUi.brandInk),
              ],
            ),
          ),
        ),
      ),
      if (showDivider) const Divider(height: 1, thickness: 1, color: TaskUi.sep),
    ],
  );
}

class _HelpSpec {
  const _HelpSpec({
    required this.title,
    required this.tier1Title,
    required this.tier1Steps,
    required this.tier2Title,
    required this.tier2Headline,
    required this.tier2Body,
    required this.tier3Title,
    required this.tier3Body,
  });

  final String title;
  final String tier1Title;
  final List<String> tier1Steps;
  final String tier2Title;
  final String tier2Headline;
  final String tier2Body;
  final String tier3Title;
  final String tier3Body;
}

_HelpSpec _helpSpec(TaskV5HelpContext helpContext) => switch (helpContext) {
  TaskV5HelpContext.offline => const _HelpSpec(
    title: '使用帮助 · 连接设备',
    tier1Title: '一、连不上设备怎么排查',
    tier1Steps: [
      '确认拍鸟盒子 K7 电源灯亮绿灯，电量充足。',
      '把手机放在盒子 5 米以内，避免金属或墙体遮挡。',
      '在手机系统设置中允许 App 使用蓝牙与局域网，然后点击「连接盒子」。',
    ],
    tier2Title: '二、复制失败或拔盘安全说明',
    tier2Headline: '只读不删改，相机卡原片始终不变',
    tier2Body: '连接盒子后，挑片只做标记、不会删原片；若遇到复制失败，可在结果页只重试失败的文件。',
    tier3Title: '三、什么时候可以安全拔出 U 盘和相机卡？',
    tier3Body: '复制完成或停止前请勿拔盘。完成后点击「安全移除 U 盘」，看到页面提示「可以拔出」后再拔下。',
  ),
  TaskV5HelpContext.connected => const _HelpSpec(
    title: '使用帮助 · 挑片与备份',
    tier1Title: '一、连不上设备、复制失败、如何拔盘',
    tier1Steps: [
      '连不上设备：确认盒子亮绿灯且在 5 米内，回到首页点重新连接即可。',
      '复制失败：结果页会列出失败的文件名和原因，点「只重试失败文件」即可，已存好的副本和相机卡原片都不会丢。',
      '如何拔盘：复制或停止中不要拔盘；完成后点「安全移除 U 盘」，收到确认提示「可以拔出」后再拔出。',
    ],
    tier2Title: '二、挑片和备份整张卡有什么区别',
    tier2Headline: '挑选只做标记，相机卡上的原片不变',
    tier2Body: '「分组挑选待定照片」和「查看推荐照片」都只做保留标记，确认后才会复制到 U 盘；如果想一张不落全部留底，直接点「备份整张卡（包括未选照片）」。',
    tier3Title: '三、遇到同名文件怎么处理？',
    tier3Body: '复制前可选择「跳过不覆盖」「两份都留着」或「覆盖旧文件」，默认跳过同名文件以保护 U 盘上的旧照片。',
  ),
  TaskV5HelpContext.review => const _HelpSpec(
    title: '使用帮助 · 暗室挑片',
    tier1Title: '一、怎么边看鸟边核对资料',
    tier1Steps: [
      '照片固定在上方，下方信息区可以上下滑动查看候选鸟种、评分与拍摄参数。',
      '点「眼部放大」可放大检查鸟眼清晰度；在照片区左右滑或点胶片缩略图切换同组照片。',
      '多鸟照片可直接点画面里的鸟框或下方编号切换鸟只，点「修改 N 号鸟的名称」只改这一只的鸟名。',
    ],
    tier2Title: '二、不用担心误删相机卡原片',
    tier2Headline: '底部操作针对整张照片，仅做标记不删原片',
    tier2Body: '点「不选」只会标记为本次不复制，「留这张」会标记保留整张照片；相机卡上的原片始终保持不变。',
    tier3Title: '三、什么时候会真正复制到 U 盘？',
    tier3Body: '挑完照片后点击「复制到 U 盘」并核对文件数和空间，确认开始后盒子才会写入 U 盘。',
  ),
  TaskV5HelpContext.copy => const _HelpSpec(
    title: '使用帮助 · 复制与拔盘',
    tier1Title: '一、复制失败与如何拔盘',
    tier1Steps: [
      '复制失败：结果页直接展示成功、跳过和失败数量以及具体文件名，点「只重试失败文件」即可补传，原片不受影响。',
      '如何拔盘：复制进行中或「正在停止」时切勿拔出相机卡或 U 盘；收到设备确认并提示「可以拔出」后再拔下。',
      '容量与重名：确认页已区分「所选文件总量」与「本次预计写入」，重名文件默认跳过不覆盖旧照片。',
    ],
    tier2Title: '二、原片与已存副本保护',
    tier2Headline: '中途停止也会保留已存好的副本',
    tier2Body: '无论是只拷 RAW 还是整卡备份，都不会修改或删除相机卡原片；中途停止后，已写入 U 盘的副本会保留。',
    tier3Title: '三、遇到连不上盒子怎么办？',
    tier3Body: '离开页面或短暂断连时，盒子会在后台继续完成复制；确认盒子电源亮绿灯并靠近后重新连接即可同步最新结果。',
  ),
};
