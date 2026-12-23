import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/system_logs_page.dart';
import 'package:aves/bird_companion/features/settings/presentation/pages/help_detail_pages.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_card.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_controls.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_row.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';

class HelpCenterPage extends StatefulWidget {
  const HelpCenterPage({super.key});

  @override
  State<HelpCenterPage> createState() => _HelpCenterPageState();
}

class _HelpCenterPageState extends State<HelpCenterPage> {
  static const _questions = [
    '连接不上设备',
    '扫码失败怎么办',
    '读不到相机卡',
    '复制失败如何重试',
    '如何保存挑片标记',
    '鸟种认错了怎么改',
  ];
  static const _keywords = {
    '连接不上设备': '蓝牙 Wi-Fi WiFi 网络 热点 盒子',
    '读不到相机卡': 'SD 卡 内存卡 存储卡',
    '鸟种认错了怎么改': 'AI 识别结果 修改',
    '如何保存挑片标记': '导出 XMP',
  };
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final visibleQuestions = _questions.where((item) => ('$item ${_keywords[item] ?? ''}').toLowerCase().contains(_query.toLowerCase())).toList();
    return BirdSettingsScaffold(
      title: '帮助中心',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.settingsPageHorizontal,
          AppSpacing.md,
          AppSpacing.settingsPageHorizontal,
          AppSpacing.xl,
        ),
        children: [
          TextField(
            key: const Key('help-search'),
            onChanged: (value) => setState(() => _query = value.trim()),
            style: SettingsTypography.body,
            decoration: const InputDecoration(
              hintText: '搜索问题',
              hintStyle: SettingsTypography.caption,
              prefixIcon: Icon(Icons.search_rounded, color: AppColors.forestPrimary),
              prefixIconConstraints: BoxConstraints(minWidth: 44, minHeight: 48),
              filled: true,
              fillColor: AppColors.settingsSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          BirdSettingsSectionLabel(_query.isEmpty ? '常见问题' : '搜索结果'),
          BirdSettingsCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (visibleQuestions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                    child: Center(
                      child: Text('没有找到相关问题', style: TextStyle(color: SettingsTypography.secondary)),
                    ),
                  )
                else
                  for (var index = 0; index < visibleQuestions.length; index++)
                    BirdSettingsRow(
                      title: visibleQuestions[index],
                      showDivider: index != visibleQuestions.length - 1,
                      trailing: const BirdChevron(),
                      onTap: () => _open(
                        FaqDetailPage(question: visibleQuestions[index]),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const BirdSettingsSectionLabel('更多帮助'),
          BirdSettingsCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BirdSettingsRow(
                  title: '整理问题描述',
                  trailing: const BirdChevron(),
                  onTap: () => _open(const FeedbackPage()),
                ),
                BirdSettingsRow(
                  key: const Key('help-send-diagnostics'),
                  title: '系统与日志',
                  trailing: const BirdChevron(),
                  onTap: _openSystemLogs,
                ),
                BirdSettingsRow(
                  title: '查看用户指南',
                  showDivider: false,
                  trailing: const BirdChevron(),
                  onTap: () => _open(const UserGuidePage()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _open(Widget page) {
    guardBirdNavigation(
      context,
      () => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => page),
      ),
    );
  }

  void _openSystemLogs() {
    guardBirdNavigation(
      context,
      () => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const SystemLogsPage()),
      ),
    );
  }
}
