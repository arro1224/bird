import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:flutter/material.dart';

/// V4B 大白话映射：存哪些照片。
String copyScopeV4bTitle(CopyScope scope) => switch (scope) {
  CopyScope.batchAllAssets => '本批全部照片',
  CopyScope.recognizedAssets => '已挑好的照片',
  CopyScope.selectedAssets => '已选中的照片',
  CopyScope.filteredAssets => '当前筛选的照片',
  CopyScope.mediaFullBackup => '整张卡全部文件',
  CopyScope.keptAssets => '已保留的照片',
};

/// V4B 弹层：选择存哪些照片（支持跳过挑片直接全存）。
Future<CopyScope?> showCopyScopeV4bSheet(
  BuildContext context, {
  required CopyScope initial,
  required List<CopyScopeOption> options,
}) => showModalBottomSheet<CopyScope>(
  context: context,
  isScrollControlled: true,
  backgroundColor: TaskUi.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _ScopeSheetBody(initial: initial, options: options),
);

class _ScopeSheetBody extends StatefulWidget {
  const _ScopeSheetBody({required this.initial, required this.options});
  final CopyScope initial;
  final List<CopyScopeOption> options;

  @override
  State<_ScopeSheetBody> createState() => _ScopeSheetBodyState();
}

class _ScopeSheetBodyState extends State<_ScopeSheetBody> {
  late CopyScope _selected = widget.initial;

  @override
  Widget build(BuildContext context) {
    final choices = [
      (
        scope: CopyScope.batchAllAssets,
        title: '本批全部照片（直接全存）',
        subtitle: '跳过挑片，这一批一张不落全部存进硬盘',
      ),
      (
        scope: CopyScope.recognizedAssets,
        title: '已识别和挑好的照片',
        subtitle: '只存 AI 认清和已经挑好留下的照片',
      ),
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        child: Column(
          key: const Key('copy-v4b-scope-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '存哪些照片',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: TaskUi.ink),
            ),
            const SizedBox(height: 4),
            const Text(
              '不想挑片可直接选「本批全部照片」全存',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.muted),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1, thickness: 1, color: TaskUi.hair),
            for (final choice in choices)
              _V4bRadioSheetRow(
                key: Key('copy-v4b-scope-option-${choice.scope.name}'),
                selected: _selected == choice.scope,
                title: choice.title,
                subtitle: () {
                  final opt = widget.options.where((o) => o.scope == choice.scope).firstOrNull;
                  final count = opt?.logicalAssets;
                  if (count != null && count > 0) {
                    return '${choice.subtitle} · 共 $count 张';
                  }
                  return choice.subtitle;
                }(),
                onTap: () => setState(() => _selected = choice.scope),
              ),
            const SizedBox(height: 16),
            TaskV4bPrimaryButton(
              key: const Key('copy-v4b-scope-confirm'),
              label: _selected == CopyScope.batchAllAssets ? '按本批全部照片复制' : '只复制已识别和挑好的',
              onPressed: () => Navigator.of(context).pop(_selected),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                foregroundColor: TaskUi.muted,
                minimumSize: const Size(double.infinity, 48),
                textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  }
}

/// V5 大白话映射：拷哪种照片。
String copyPairPolicyV4bTitle(PairPolicy policy) => switch (policy) {
  PairPolicy.rawOnly => '只拷原片（RAW）',
  PairPolicy.jpegOnly => '只拷成片（JPEG）',
  PairPolicy.both => '原片和成片都拷（RAW+JPEG）',
};

String copyPairPolicyShortLabel(PairPolicy policy) => switch (policy) {
  PairPolicy.rawOnly => '仅 RAW',
  PairPolicy.jpegOnly => '仅 JPEG',
  PairPolicy.both => 'RAW+JPEG',
};

String copyPairPolicyV4bSubtitle(PairPolicy policy) => switch (policy) {
  PairPolicy.rawOnly => '只保留后期原始底片；只拍了成片的不拷',
  PairPolicy.jpegOnly => '体积更小，拿出来就能看；只拍了原片的不拷',
  PairPolicy.both => '画质完整留底，最占硬盘空间但一张不落',
};

/// V4B 大白话映射：遇到重名怎么办。
String copyConflictV4bTitle(ConflictStrategy? strategy) => switch (strategy) {
  ConflictStrategy.skip => '跳过不覆盖',
  ConflictStrategy.overwrite => '覆盖旧文件',
  ConflictStrategy.keepBoth => '两份都留着',
  null => '点右侧选择',
};

String copyConflictV4bSubtitle(ConflictStrategy strategy) => switch (strategy) {
  ConflictStrategy.skip => '同名文件本次不复制，保留目标盘旧文件（注意同名可能不是同一张图）',
  ConflictStrategy.overwrite => '新文件会直接替换目标盘上的旧文件，替换后无法恢复',
  ConflictStrategy.keepBoth => '新文件自动改名加序号（如 _1），旧文件保留，会多占一份空间',
};

String copyConflictConfirmLabel(ConflictStrategy strategy, {int conflictCount = 0}) => switch (strategy) {
  ConflictStrategy.skip => '跳过同名文件，保留旧文件',
  ConflictStrategy.keepBoth => '两份都留着，新文件自动改名',
  ConflictStrategy.overwrite => conflictCount > 0 ? '覆盖这 $conflictCount 个旧文件' : '确认覆盖目标盘旧文件',
};

/// V4B 15 屏：弹层 · 拷哪种照片（三选一发丝线单选 + 就选这个）。
Future<PairPolicy?> showCopyPairPolicyV4bSheet(
  BuildContext context, {
  required PairPolicy initial,
}) => showModalBottomSheet<PairPolicy>(
  context: context,
  isScrollControlled: true,
  backgroundColor: TaskUi.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (sheetContext) => _PairPolicySheetBody(initial: initial),
);

class _PairPolicySheetBody extends StatefulWidget {
  const _PairPolicySheetBody({required this.initial});
  final PairPolicy initial;

  @override
  State<_PairPolicySheetBody> createState() => _PairPolicySheetBodyState();
}

class _PairPolicySheetBodyState extends State<_PairPolicySheetBody> {
  late PairPolicy _selected = widget.initial;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
      child: Column(
        key: const Key('copy-v4b-pair-policy-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '拷哪种照片',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: TaskUi.ink),
          ),
          const SizedBox(height: 4),
          const Text(
            '会记住你的选择；相机卡里的原片和成片都不会被删除',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: TaskUi.ink2),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, thickness: 1, color: TaskUi.hair),
          for (final policy in PairPolicy.values)
            _V4bRadioSheetRow(
              key: Key('copy-v4b-pair-option-${policy.name}'),
              selected: _selected == policy,
              title: copyPairPolicyV4bTitle(policy),
              subtitle: copyPairPolicyV4bSubtitle(policy),
              onTap: () => setState(() => _selected = policy),
            ),
          const SizedBox(height: 16),
          TaskV4bPrimaryButton(
            key: const Key('copy-v4b-pair-confirm'),
            label: switch (_selected) {
              PairPolicy.rawOnly => '确认只拷 RAW 原片',
              PairPolicy.jpegOnly => '确认只拷 JPEG 成片',
              PairPolicy.both => '确认 RAW 和 JPEG 都拷',
            },
            onPressed: () => Navigator.of(context).pop(_selected),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.muted,
              minimumSize: const Size(double.infinity, 48),
              textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
            ),
            child: const Text('取消'),
          ),
        ],
      ),
    ),
  );
}

/// V4B 弹层：遇到重名怎么办（说清后果，确认按钮复述刚选操作，覆盖旧文件二次确认）。
Future<ConflictStrategy?> showCopyConflictV4bSheet(
  BuildContext context, {
  ConflictStrategy? initial,
  int conflictCount = 0,
}) => showModalBottomSheet<ConflictStrategy>(
  context: context,
  isScrollControlled: true,
  backgroundColor: TaskUi.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (sheetContext) => _ConflictSheetBody(initial: initial, conflictCount: conflictCount),
);

class _ConflictSheetBody extends StatefulWidget {
  const _ConflictSheetBody({this.initial, this.conflictCount = 0});
  final ConflictStrategy? initial;
  final int conflictCount;

  @override
  State<_ConflictSheetBody> createState() => _ConflictSheetBodyState();
}

class _ConflictSheetBodyState extends State<_ConflictSheetBody> {
  late ConflictStrategy _selected = widget.initial ?? ConflictStrategy.skip;

  Future<void> _confirm() async {
    if (_selected == ConflictStrategy.overwrite) {
      final countLine = widget.conflictCount > 0
          ? '本次预计会覆盖目标盘上的 ${widget.conflictCount} 个同名旧文件。'
          : '遇到同名文件时，新文件会替换目标盘上的旧文件。';
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('确认覆盖目标盘旧文件？'),
          content: Text('$countLine 覆盖后旧文件无法找回，相机卡上的原片不受影响。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('返回重选'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: TaskUi.danger),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('确认覆盖旧文件'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(_selected);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
      child: Column(
        key: const Key('copy-v4b-conflict-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '遇到重名怎么办',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: TaskUi.ink),
          ),
          const SizedBox(height: 4),
          Text(
            widget.conflictCount > 0
                ? '目标盘已有 ${widget.conflictCount} 个同名文件，请选择处理方式'
                : '目标盘已有同名文件时的处理方式',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.muted),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, thickness: 1, color: TaskUi.hair),
          for (final strategy in ConflictStrategy.values)
            _V4bRadioSheetRow(
              key: Key('copy-v4b-conflict-option-${strategy.name}'),
              selected: _selected == strategy,
              title: copyConflictV4bTitle(strategy),
              subtitle: copyConflictV4bSubtitle(strategy),
              onTap: () => setState(() => _selected = strategy),
            ),
          if (_selected == ConflictStrategy.overwrite) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: TaskUi.dangerBand,
                borderRadius: BorderRadius.circular(10),
                border: const Border(left: BorderSide(color: TaskUi.danger, width: 3.5)),
              ),
              child: Text(
                widget.conflictCount > 0
                    ? '将会替换目标盘上 ${widget.conflictCount} 个旧文件，点击下方按钮后需再次确认。'
                    : '覆盖会替换目标盘上的旧文件，点击下方按钮后需再次确认。',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: TaskUi.danger, height: 1.4),
              ),
            ),
          ] else if (_selected == ConflictStrategy.keepBoth) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: TaskUi.band,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                '示例：DSC05021.ARW 会另存为 DSC05021_1.ARW，需要额外占用同等存储空间。',
                style: TextStyle(fontSize: 14.5, color: TaskUi.ink2, height: 1.4),
              ),
            ),
          ],
          const SizedBox(height: 16),
          TaskV4bPrimaryButton(
            key: const Key('copy-v4b-conflict-confirm'),
            label: copyConflictConfirmLabel(_selected, conflictCount: widget.conflictCount),
            onPressed: _confirm,
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.muted,
              minimumSize: const Size(double.infinity, 48),
              textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
            ),
            child: const Text('取消'),
          ),
        ],
      ),
    ),
  );
}

class _V4bRadioSheetRow extends StatelessWidget {
  const _V4bRadioSheetRow({
    super.key,
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: TaskUi.hair, width: 1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? TaskUi.forest : TaskUi.line,
                  width: selected ? 6.5 : 2,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: selected ? TaskUi.forest : TaskUi.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: TaskUi.muted,
                    height: 1.4,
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

/// V4B 弹层：选择目标硬盘（更换备份/存盘目标盘）。
Future<String?> showCopyTargetDiskV4bSheet(
  BuildContext context, {
  required List<StorageDeviceSummary> candidates,
  String? selectedMediaId,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  backgroundColor: TaskUi.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _TargetDiskSheetBody(
    candidates: candidates,
    selectedMediaId: selectedMediaId,
  ),
);

class _TargetDiskSheetBody extends StatefulWidget {
  const _TargetDiskSheetBody({
    required this.candidates,
    this.selectedMediaId,
  });

  final List<StorageDeviceSummary> candidates;
  final String? selectedMediaId;

  @override
  State<_TargetDiskSheetBody> createState() => _TargetDiskSheetBodyState();
}

class _TargetDiskSheetBodyState extends State<_TargetDiskSheetBody> {
  late String? _picked = widget.selectedMediaId;

  String _fmtBytes(int bytes) => bytes >= 1024 * 1024 * 1024
      ? '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB'
      : '${(bytes / 1024 / 1024).toStringAsFixed(0)} MB';

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
      child: Column(
        key: const Key('copy-v4b-target-disk-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '选择目标硬盘',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: TaskUi.ink),
          ),
          const SizedBox(height: 4),
          const Text(
            '插在盒子上的外置硬盘会显示在这里',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: TaskUi.muted),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, thickness: 1, color: TaskUi.hair),
          if (widget.candidates.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                '还没检测到可用的外置硬盘，请检查连线。',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: TaskUi.muted),
              ),
            )
          else
            for (final device in widget.candidates)
              _V4bRadioSheetRow(
                key: Key('copy-v4b-disk-${device.mediaId}'),
                selected: _picked == device.mediaId,
                title: device.presentationName,
                subtitle: device.canBeTarget
                    ? (device.freeBytes > 0 ? '可用 ${_fmtBytes(device.freeBytes)}' : '已连接，可用作目标盘')
                    : (device.targetBlockReasons.isNotEmpty ? '暂不可选（${device.targetBlockReasons.join('、')}）' : '暂不可用作目标盘'),
                onTap: device.canBeTarget ? () => setState(() => _picked = device.mediaId) : () {},
              ),
          const SizedBox(height: 16),
          TaskV4bPrimaryButton(
            label: () {
              final chosen = widget.candidates.where((d) => d.mediaId == _picked).firstOrNull;
              return chosen == null ? '请选择目标盘' : '复制到 ${chosen.presentationName}';
            }(),
            onPressed: _picked == null ? null : () => Navigator.of(context).pop(_picked),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.muted,
              minimumSize: const Size(double.infinity, 48),
              textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
            ),
            child: const Text('取消'),
          ),
        ],
      ),
    ),
  );
}
