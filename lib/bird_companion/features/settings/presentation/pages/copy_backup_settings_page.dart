import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/features/settings/presentation/bird_settings_controller.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_card.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_controls.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_row.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_sheet.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';

/// 复制与备份设置（迁移对照文档 §3.7）。
///
/// v1 正式模式固定强校验，不提供「完整性校验」开关；不再有跨批次全局默认
/// 目标盘；XMP 策略合并为「随副本保存审阅信息」总开关 + 「支持时写入副本」。
class CopyBackupSettingsPage extends StatelessWidget {
  const CopyBackupSettingsPage({super.key, required this.controller});

  final BirdSettingsController controller;

  @override
  Widget build(BuildContext context) => BirdSettingsScaffold(
    title: '复制与备份',
    body: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.settingsPageHorizontal,
          AppSpacing.xs,
          AppSpacing.settingsPageHorizontal,
          AppSpacing.xl,
        ),
        children: [
          BirdSettingsCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('默认复制范围', style: SettingsTypography.title),
                const SizedBox(height: AppSpacing.md),
                SegmentedButton<BirdCopyMode>(
                  showSelectedIcon: false,
                  style: BirdSettingsControlStyles.segmented,
                  segments: BirdCopyMode.values.map((mode) => ButtonSegment(value: mode, label: Text(mode.label))).toList(),
                  selected: {controller.copyMode},
                  onSelectionChanged: (value) => controller.setCopyMode(value.first),
                ),
                const SizedBox(height: AppSpacing.md),
                const Divider(height: 1),
                BirdSettingsRow(
                  title: '同时保存挑片标记',
                  trailing: _CopySwitch(value: controller.reviewExportEnabled, onChanged: controller.setReviewExportEnabled),
                  minHeight: 60,
                ),
                BirdSettingsRow(
                  title: '把标记写进照片副本',
                  subtitle: controller.reviewExportEnabled ? null : '先打开「同时保存挑片标记」。',
                  trailing: _CopySwitch(
                    value: controller.embedReviewMetadata,
                    onChanged: controller.reviewExportEnabled ? controller.setEmbedReviewMetadata : null,
                  ),
                  minHeight: 60,
                ),
                const ExpansionTile(
                  key: Key('copy-mark-details'),
                  tilePadding: EdgeInsets.zero,
                  minTileHeight: 60,
                  shape: Border(),
                  collapsedShape: Border(),
                  title: Text(
                    '标记保存方式',
                    style: SettingsTypography.item,
                  ),
                  childrenPadding: EdgeInsets.only(bottom: 14),
                  children: [Text('挑片标记另存为 XMP 文件和 CSV 清单，不改相机卡原片。RAW 照片只另存标记。', style: SettingsTypography.body)],
                ),
                const Divider(height: 1),
                BirdSettingsRow(
                  title: '电量不足时提醒',
                  trailing: _CopySwitch(value: controller.lowBatteryReminder, onChanged: controller.setLowBatteryReminder),
                  minHeight: 60,
                ),
                BirdSettingsRow(
                  title: '复制完成自动打开任务报告',
                  trailing: _CopySwitch(value: controller.autoOpenReport, onChanged: controller.setAutoOpenReport),
                  minHeight: 60,
                ),
                BirdSettingsRow(
                  key: const Key('copy-naming-policy'),
                  title: '命名与目录规则',
                  showDivider: false,
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: SettingsTypography.secondary,
                  ),
                  minHeight: 60,
                  onTap: () => _showNamingPolicy(context),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _showNamingPolicy(BuildContext context) => showBirdSettingsSheet<void>(
    context: context,
    title: '命名与目录规则',
    child: const BirdSettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('按拍摄日期建文件夹', style: SettingsTypography.title),
          SizedBox(height: AppSpacing.sm),
          Text('例如，2026 年 7 月 10 日拍的照片会存到硬盘的 BirdBox/2026/07/10 文件夹。', style: SettingsTypography.body),
          SizedBox(height: AppSpacing.md),
          Text('照片保留相机里的文件名。', style: SettingsTypography.body),
        ],
      ),
    ),
    footer: BirdSettingsPrimaryButton(
      label: '知道了',
      onPressed: () => Navigator.pop(context),
    ),
  );
}

class _CopySwitch extends StatelessWidget {
  const _CopySwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Switch(
    value: value,
    onChanged: onChanged,
    inactiveTrackColor: const Color(0xFF747B80),
    inactiveThumbColor: Colors.white,
    trackOutlineColor: onChanged == null ? null : const WidgetStatePropertyAll(Colors.transparent),
  );
}
