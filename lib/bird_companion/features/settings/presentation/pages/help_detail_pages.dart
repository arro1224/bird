import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_card.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_controls.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_row.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class FaqDetailPage extends StatelessWidget {
  const FaqDetailPage({super.key, required this.question});

  final String question;

  @override
  Widget build(BuildContext context) => BirdSettingsScaffold(
    title: question,
    body: ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.settingsPageHorizontal,
        AppSpacing.md,
        AppSpacing.settingsPageHorizontal,
        AppSpacing.xl,
      ),
      children: [
        BirdSettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                question.startsWith('如何') || question.contains('怎么改') ? '操作步骤' : '先检查这些项目',
                style: const TextStyle(color: SettingsTypography.heading, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(_answer(question), style: const TextStyle(color: SettingsTypography.secondary, height: 1.65)),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
      ],
    ),
  );

  static String _answer(String question) => switch (question) {
    '连接不上设备' => '1. 确认拍鸟盒子已开机，状态指示灯正常。\n\n2. 手机已开启蓝牙和本地网络权限。\n\n3. 手机靠近盒子，并暂时关闭 VPN 或代理网络。',
    '扫码失败怎么办' => '1. 擦拭相机镜头并保持二维码完整清晰。\n\n2. 调整距离，避免反光和画面抖动。\n\n3. 仍无法识别时返回设备搜索，选择附近设备连接。',
    '读不到相机卡' => '1. 先确认读写已结束，再插好相机卡。\n\n2. 检查卡片是否损坏或被写保护。\n\n3. 换一张相机卡试试。',
    '复制失败如何重试' => '1. 检查目标设备剩余空间。\n\n2. 保持盒子供电和网络稳定。\n\n3. 返回任务页打开失败任务并选择重试。',
    '如何保存挑片标记' => '在「设备 → 复制设置」打开「同时保存挑片标记」。复制照片时，标记会另存为 XMP 文件。',
    _ => '打开照片，点鸟名，选对鸟种后保存。',
  };
}

class FeedbackPage extends StatefulWidget {
  const FeedbackPage({super.key});

  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final _descriptionController = TextEditingController();

  var _category = '设备连接问题';

  @override
  void dispose() {
    _descriptionController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BirdSettingsScaffold(
    title: '整理问题描述',
    body: ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.settingsPageHorizontal,
        AppSpacing.md,
        AppSpacing.settingsPageHorizontal,
        AppSpacing.xl,
      ),
      children: [
        BirdSettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '问题类型',
                style: TextStyle(color: SettingsTypography.heading, fontWeight: FontWeight.w700),
              ),
              DropdownButtonFormField<String>(
                initialValue: _category,
                items: const ['设备连接问题', '照片传输问题', '任务执行问题', '其他问题'].map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
                onChanged: (value) => setState(() => _category = value ?? _category),
              ),
              const SizedBox(height: AppSpacing.md),
              const Text(
                '问题描述',
                style: TextStyle(color: SettingsTypography.heading, fontWeight: FontWeight.w700),
              ),
              TextField(
                key: const Key('feedback-description'),
                controller: _descriptionController,
                minLines: 4,
                maxLines: 6,
                decoration: const InputDecoration(hintText: '刚才做了什么？遇到了什么问题？'),
              ),
              const SizedBox(height: AppSpacing.md),
              const Text('复制后可发给他人。请勿填写密码。', style: SettingsTypography.body),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _descriptionController,
          builder: (context, value, _) => BirdSettingsPrimaryButton(
            label: '复制问题描述',
            onPressed: value.text.trim().isEmpty
                ? null
                : () async {
                    var message = '已复制，可粘贴到聊天中';
                    try {
                      await Clipboard.setData(ClipboardData(text: '$_category\n${value.text.trim()}'));
                    } on PlatformException {
                      message = '复制失败，请长按文字手动复制';
                    }
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
                  },
          ),
        ),
      ],
    ),
  );
}

class UserGuidePage extends StatelessWidget {
  const UserGuidePage({super.key});

  static const _questions = ['连接不上设备', '鸟种认错了怎么改', '复制失败如何重试'];
  static const steps = [
    ('连接拍鸟盒子', '打开盒子，在「设备」里连接它'),
    ('插入相机卡', '等照片出现在相册里'),
    ('挑选照片', '在相册里标出想留下的照片'),
    ('把照片存到硬盘', '选好硬盘，确认要复制的照片'),
  ];

  @override
  Widget build(BuildContext context) => BirdSettingsScaffold(
    title: '用户指南',
    body: ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.settingsPageHorizontal,
        AppSpacing.md,
        AppSpacing.settingsPageHorizontal,
        AppSpacing.xl,
      ),
      children: [
        BirdSettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '快速开始',
                style: TextStyle(color: SettingsTypography.heading, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: AppColors.forestPrimary,
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(steps[i].$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(steps[i].$2, style: SettingsTypography.caption),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        BirdSettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Column(
            children: [
              for (var i = 0; i < _questions.length; i++)
                BirdSettingsRow(
                  title: _questions[i],
                  leading: Icon(const [Icons.link_rounded, Icons.photo_outlined, Icons.storage_outlined][i], color: AppColors.forestPrimary),
                  trailing: const BirdChevron(),
                  showDivider: i != _questions.length - 1,
                  onTap: () => guardBirdNavigation(
                    context,
                    () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => FaqDetailPage(
                          question: _questions[i],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
