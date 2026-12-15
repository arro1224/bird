import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/features/settings/presentation/bird_settings_controller.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_card.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_controls.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_row.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_sheet.dart';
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
          AppSpacing.md,
          AppSpacing.settingsPageHorizontal,
          AppSpacing.xl,
        ),
        children: [
          BirdSettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('默认复制范围', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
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
                  titleFontSize: 16,
                  trailing: Switch(value: controller.reviewExportEnabled, onChanged: controller.setReviewExportEnabled),
                  minHeight: 60,
                ),
                BirdSettingsRow(
                  title: '把标记写进照片副本',
                  subtitle: controller.reviewExportEnabled ? null : '先打开「同时保存挑片标记」。',
                  titleFontSize: 16,
                  trailing: Switch(
                    value: controller.embedReviewMetadata,
                    onChanged: controller.reviewExportEnabled ? controller.setEmbedReviewMetadata : null,
                  ),
                  minHeight: 60,
                ),
                const ExpansionTile(
                  key: Key('copy-mark-details'),
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    '标记保存方式',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.forestPrimary),
                  ),
                  childrenPadding: EdgeInsets.only(bottom: 14),
                  children: [Text('挑片标记会另存为 XMP 文件和 CSV 清单，不改相机卡原片。开启写入后，支持的 JPEG、HEIF、TIFF 副本也会带上标记。RAW 仅另存标记。', style: TextStyle(fontSize: 16, height: 1.5))],
                ),
                BirdSettingsRow(
                  title: '电量不足时提醒',
                  titleFontSize: 16,
                  trailing: Switch(value: controller.lowBatteryReminder, onChanged: controller.setLowBatteryReminder),
                  minHeight: 60,
                ),
                BirdSettingsRow(
                  title: '复制完成自动打开任务报告',
                  titleFontSize: 16,
                  trailing: Switch(value: controller.autoOpenReport, onChanged: controller.setAutoOpenReport),
                  minHeight: 60,
                ),
                BirdSettingsRow(
                  key: const Key('copy-naming-policy'),
                  title: '命名与目录规则',
                  titleFontSize: 16,
                  showDivider: false,
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.mutedInk,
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
          Text(
            '保留原始文件名',
            style: TextStyle(color: AppColors.forestDeep, fontSize: 17, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: AppSpacing.xs),
          Text('复制时不修改相机生成的文件名，避免与原始素材失去对应关系。', style: TextStyle(color: AppColors.mutedInk, height: 1.5)),
          SizedBox(height: AppSpacing.md),
          Text(
            '固定目录规则',
            style: TextStyle(color: AppColors.forestDeep, fontSize: 17, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: AppSpacing.xs),
          Text('目标盘写入 BirdBox/年/月/日/原始文件名，日期取自拍摄时间。', style: TextStyle(color: AppColors.mutedInk, height: 1.5)),
          SizedBox(height: AppSpacing.md),
          Text(
            '文件名限制',
            style: TextStyle(color: AppColors.forestDeep, fontSize: 17, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: AppSpacing.xs),
          Text('暂时不能自定义文件名。文件扩展名的大小写保持不变。', style: TextStyle(color: AppColors.mutedInk, height: 1.5)),
        ],
      ),
    ),
    footer: BirdSettingsPrimaryButton(
      label: '知道了',
      onPressed: () => Navigator.pop(context),
    ),
  );
}
