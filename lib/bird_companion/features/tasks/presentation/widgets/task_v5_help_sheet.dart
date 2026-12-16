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
    title: '连接盒子 · 随身说明',
    tier1Title: '一、连不上拍鸟盒子怎么排查',
    tier1Steps: [
      '确认盒子电源键亮绿灯，电量充足。',
      '把手机放在盒子 5 米内，避免隔墙遮挡。',
      '在手机系统设置中允许 App 使用蓝牙与局域网。',
    ],
    tier2Title: '二、原片安全与支持格式',
    tier2Headline: '只读不删改，相机卡原片始终安全',
    tier2Body: '支持主流相机 RAW+JPEG 成对读取；离线时仍可随时回看已存盘的历史拍摄记录。',
    tier3Title: '三、连上盒子后完整流程是什么？',
    tier3Body: '插卡读图 → 挑出清晰照片 → 确认后一键存进移动硬盘 → 等待相机卡与硬盘双侧安全提示再拔卡。',
  ),
  TaskV5HelpContext.connected => const _HelpSpec(
    title: '任务首页 · 随身说明',
    tier1Title: '一、挑片和存盘怎么配合最省心',
    tier1Steps: [
      '「拿不准」需要你亲自看一眼决定留不留；「推荐精选」是盒子帮你挑好的清晰照，但未确认前都不会自动存盘。',
      '整理或存盘开始后可以走开，完成前先别拔卡和硬盘。',
      '「备份整张卡」会原样备份源设备全部摄影资料；「以前的任务」可查看历史整理与存盘记录。',
    ],
    tier2Title: '二、安全与容量边界',
    tier2Headline: '只做保留标记，相机卡原片始终不动',
    tier2Body: '所有筛选、标弃和改鸟种都不会改写或删除相机卡原片；存盘前会先核对文件数、重名跳过数和目标盘剩余空间。',
    tier3Title: '三、存盘重名跳过与安全拔卡说明',
    tier3Body: '硬盘里已有同名文件时默认跳过，不覆盖旧照片；存盘完成后点「安全拔卡」，等双侧提示已安全断开后再拔线。',
  ),
  TaskV5HelpContext.review => const _HelpSpec(
    title: '暗室挑片 · 随身说明',
    tier1Title: '一、怎么快速挑出最清晰的一张',
    tier1Steps: [
      '在照片区域左右滑动或点下方胶片缩略图，可快速切换同组连拍。',
      '点「眼部放大」可 2.35 倍放大查看鸟眼是否合焦，再点「恢复全图」。',
      '画面有不止一只鸟或鸟种不对时，点「改鸟种」或「逐只改鸟种」修正。',
    ],
    tier2Title: '二、不用担心误删原片',
    tier2Headline: '只做保留标记，相机卡原片不动',
    tier2Body: '点「不用这张」只会标记为不存进硬盘，相机卡里的原始照片绝不会被删除。',
    tier3Title: '三、改鸟种会影响原片吗？',
    tier3Body: '修改鸟种仅覆盖盒子的识别建议，不影响是否保留照片，也不会改写相机卡原片。',
  ),
  TaskV5HelpContext.copy => const _HelpSpec(
    title: '存盘核对 · 随身说明',
    tier1Title: '一、拷哪种照片与三账核对',
    tier1Steps: [
      '复制策略（只拷原片 RAW / RAW+JPEG / 仅 JPEG）会自动记住你的选择，切换后自动重新核算文件数和占用空间。',
      '照片数按拍摄张数计，文件数按实际写入文件计（RAW+JPEG 成对为 2 个文件）。',
    ],
    tier2Title: '二、原片与旧文件保护',
    tier2Headline: '只复制已确认照片，相机卡原片不动',
    tier2Body: '复制过程不会删除或改写相机卡原片，重名文件默认跳过不覆盖；存盘期间请勿拔出相机卡或硬盘。',
    tier3Title: '三、存盘中途可以离开页面吗？',
    tier3Body: '点击开始存入后由盒子后台执行，离开页面任务仍会继续；等存完点「安全拔卡」提示可拔下后再拔线。',
  ),
};
