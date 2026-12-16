import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/features/settings/presentation/bird_settings_controller.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_card.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_controls.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_row.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';

class DisplaySettingsPage extends StatelessWidget {
  const DisplaySettingsPage({super.key, required this.controller});

  final BirdSettingsController controller;

  @override
  Widget build(BuildContext context) => BirdSettingsScaffold(
    title: '显示设置',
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
            child: Column(
              children: [
                BirdSettingsRow(
                  title: '每行照片数',
                  trailing: SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(17) > 19 ? 240 : 186,
                    child: SegmentedButton<int>(
                      showSelectedIcon: false,
                      style: BirdSettingsControlStyles.segmented,
                      segments: const [
                        ButtonSegment(value: 3, label: Text('3列')),
                        ButtonSegment(value: 4, label: Text('4列')),
                        ButtonSegment(value: 5, label: Text('5列')),
                      ],
                      selected: {controller.gridColumns},
                      onSelectionChanged: (value) => controller.setGridColumns(value.first),
                    ),
                  ),
                ),
                BirdSettingsRow(
                  title: '标出鸟的位置',
                  trailing: Switch(
                    key: const Key('display-subject-box'),
                    value: controller.showSubjectBox,
                    onChanged: controller.setShowSubjectBox,
                  ),
                ),
                BirdSettingsRow(
                  title: '挑选后自动看下一张',
                  trailing: Switch(value: controller.autoAdvance, onChanged: controller.setAutoAdvance),
                ),
                BirdSettingsRow(
                  title: '默认照片排序',
                  trailing: BirdSettingsDropdownFrame(
                    // Reserve room for the longest sort label, the arrow and padding.
                    width: MediaQuery.textScalerOf(context).scale(SettingsTypography.body.fontSize!) * 9 + 48,
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<BirdPhotoSortOrder>(
                        isExpanded: true,
                        itemHeight: null,
                        value: controller.sortOrder,
                        borderRadius: BorderRadius.circular(AppSpacing.radiusSmall),
                        items: BirdPhotoSortOrder.values
                            .map(
                              (item) => DropdownMenuItem(
                                value: item,
                                child: Text(item.label, style: SettingsTypography.body),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) controller.setSortOrder(value);
                        },
                      ),
                    ),
                  ),
                ),
                BirdSettingsRow(
                  title: '小图显示评分和挑片结果',
                  trailing: Switch(
                    value: controller.showRatingOverlay,
                    onChanged: controller.setShowRatingOverlay,
                  ),
                ),
                BirdSettingsRow(
                  title: '连拍缩略图大小',
                  showDivider: false,
                  trailing: SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(17) > 19 ? 240 : 186,
                    child: SegmentedButton<BirdThumbnailSize>(
                      showSelectedIcon: false,
                      style: BirdSettingsControlStyles.segmented,
                      segments: BirdThumbnailSize.values.map((item) => ButtonSegment(value: item, label: Text(item.label))).toList(),
                      selected: {controller.thumbnailSize},
                      onSelectionChanged: (value) => controller.setThumbnailSize(value.first),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          BirdSettingsOutlineButton(
            key: const Key('display-reset'),
            label: '恢复默认显示设置',
            icon: Icons.refresh_rounded,
            onPressed: controller.resetDisplaySettings,
          ),
        ],
      ),
    ),
  );
}
