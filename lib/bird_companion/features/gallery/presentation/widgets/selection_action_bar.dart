import 'package:aves/bird_companion/app/theme/app_colors.dart';

import 'package:flutter/material.dart';

class SelectionActionBar extends StatefulWidget {
  const SelectionActionBar({
    super.key,
    required this.count,
    required this.busy,
    required this.onAction,
    required this.onAddTags,
    required this.onRemoveTags,
    required this.onClear,
    this.failedCount = 0,
    this.onCopy,
  });

  final int count;
  final bool busy;
  final ValueChanged<String> onAction;
  final VoidCallback onAddTags;
  final VoidCallback onRemoveTags;
  final VoidCallback onClear;
  final int failedCount;

  /// 相册多选「复制所选」：创建不可变选择快照后进入复制配置页（§3.2）。
  final VoidCallback? onCopy;

  @override
  State<SelectionActionBar> createState() => _SelectionActionBarState();
}

class _SelectionActionBarState extends State<SelectionActionBar> {
  String? _last;
  void _act(String action) {
    _last = action;
    widget.onAction(action);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.count;
    final enabled = n > 0 && !widget.busy;
    return Material(
      color: AppColors.paperStrong,
      elevation: 5,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .43),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.failedCount > 0)
                  Row(
                    children: [
                      Expanded(child: Text('有 ${widget.failedCount} 张操作失败，已保留选择。')),
                      if (_last != null) TextButton(onPressed: enabled ? () => _act(_last!) : null, child: const Text('重新尝试')),
                    ],
                  ),
                Row(
                  children: [
                    for (final a in [('keep', '保留', Icons.check_rounded), ('discard', '不选', Icons.remove_circle_outline), ('tags', '添加标签', Icons.sell_outlined)])
                      Expanded(
                        child: TextButton(
                          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 6)),
                          onPressed: !enabled
                              ? null
                              : a.$1 == 'tags'
                              ? () {
                                  _last = null;
                                  widget.onAddTags();
                                }
                              : () => _act(a.$1),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(a.$3),
                              Text(a.$2, style: TextStyle(color: enabled ? Colors.black : null)),
                            ],
                          ),
                        ),
                      ),
                    Expanded(
                      child: PopupMenuButton<String>(
                        enabled: enabled,
                        tooltip: '更多操作',
                        onSelected: (action) => action == 'remove_tags'
                            ? () {
                                _last = null;
                                widget.onRemoveTags();
                              }()
                            : _act(action),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'featured',
                            child: ListTile(leading: Icon(Icons.star_outline), title: Text('设为精选')),
                          ),
                          PopupMenuItem(
                            value: 'pending',
                            child: ListTile(leading: Icon(Icons.schedule), title: Text('改为待定')),
                          ),
                          PopupMenuItem(
                            value: 'remove_tags',
                            child: ListTile(leading: Icon(Icons.label_off_outlined), title: Text('移除标签')),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.more_horiz, color: enabled ? AppColors.brand : AppColors.inkFaint),
                              Text('更多', style: TextStyle(color: enabled ? Colors.black : AppColors.inkFaint)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.busy) const LinearProgressIndicator() else FilledButton.icon(onPressed: enabled ? widget.onCopy : null, icon: const Icon(Icons.copy_rounded), label: Text(n == 0 ? '请先选择照片' : '复制选中的 $n 张')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
