import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/photo_masonry_grid.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/photo_tile.dart';
import 'package:aves/bird_companion/features/settings/presentation/bird_settings_controller.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/photo_filmstrip.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_controls.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_row.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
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
          const _SectionTitle('相册'),
          BirdSettingsRow(
            title: '每行照片数',
            minHeight: 52,
            showDivider: false,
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
          _AlbumPreview(columns: controller.gridColumns, showRatingOverlay: controller.showRatingOverlay),
          _DisplaySwitch(
            title: '显示评分和挑片标记',
            switchKey: const Key('display-rating-overlay'),
            value: controller.showRatingOverlay,
            onChanged: controller.setShowRatingOverlay,
          ),
          const _SectionTitle('单张查看', divider: true),
          _DisplaySwitch(
            title: '标出鸟的位置',
            switchKey: const Key('display-subject-box'),
            value: controller.showSubjectBox,
            onChanged: controller.setShowSubjectBox,
            preview: ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(PhotoTile.compactRadius),
                child: SizedBox(
                  width: 78,
                  height: 64,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset('assets/bird_companion/settings/preview/kingfisher.webp', fit: BoxFit.cover),
                      // Coordinates refer only to this fixed crop of the sample photo.
                      Positioned(
                        left: 27,
                        top: 13,
                        width: 37,
                        height: 41,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 150),
                          child: controller.showSubjectBox
                              ? DecoratedBox(
                                  key: const Key('display-subject-preview-box'),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.lightGreenAccent, width: 2),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                  child: const SizedBox.expand(),
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _DisplaySwitch(
            title: '保留或弃用后自动翻页',
            switchKey: const Key('display-auto-advance'),
            value: controller.autoAdvance,
            onChanged: controller.setAutoAdvance,
          ),
          const _SectionTitle('连拍挑选', divider: true),
          BirdSettingsRow(
            title: '连拍小图大小',
            minHeight: 52,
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
          _BurstPreview(size: controller.thumbnailSize),
          const SizedBox(height: 14),
          Center(
            child: TextButton.icon(
              key: const Key('display-reset'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: SettingsTypography.secondary),
              icon: const Icon(Icons.restart_alt_rounded, size: 22),
              label: const Text('恢复默认设置'),
              onPressed: () {
                controller.resetDisplaySettings();
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(const SnackBar(content: Text('已恢复默认显示设置')));
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.divider = false});

  final String title;
  final bool divider;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (divider) const Divider(height: 1, color: AppColors.divider),
      Padding(
        padding: EdgeInsets.only(top: divider ? 14 : 6, bottom: 2),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: SettingsTypography.caption.copyWith(color: AppColors.forestPrimary, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    ],
  );
}

class _DisplaySwitch extends StatelessWidget {
  const _DisplaySwitch({required this.title, required this.switchKey, required this.value, required this.onChanged, this.preview});

  final String title;
  final Key switchKey;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget? preview;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(title, style: SettingsTypography.item)),
            if (preview != null) ...[const SizedBox(width: 14), preview!],
            SizedBox(width: preview == null ? 8 : 16),
            Switch(
              key: switchKey,
              inactiveTrackColor: const Color(0xFF747B80),
              inactiveThumbColor: Colors.white,
              trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
              value: value,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    ),
  );
}

class _BurstPreview extends StatelessWidget {
  const _BurstPreview({required this.size});

  final BirdThumbnailSize size;

  @override
  Widget build(BuildContext context) => Semantics(
    key: const Key('display-burst-preview'),
    label: '连拍小图预览，${size.label}',
    excludeSemantics: true,
    child: PhotoFilmstrip(
      thumbnailSize: size.name,
      itemCount: 7,
      currentIndex: 0,
      itemBuilder: (context, index, height) => Center(
        child: SizedBox(
          width: double.infinity,
          height: height,
          child: PhotoFilmstripFrame(
            active: index == 0,
            recommended: index == 0,
            child: Image.asset('assets/bird_companion/settings/preview/burst_${index + 1}.jpg', fit: BoxFit.cover),
          ),
        ),
      ),
    ),
  );
}

class _AlbumPreview extends StatelessWidget {
  const _AlbumPreview({required this.columns, required this.showRatingOverlay});

  final int columns;
  final bool showRatingOverlay;

  // Keep the first row recognizable and support older six-column preferences.
  static const _examples = [
    (file: 'kingfisher.webp', score: 4.6, state: KeepState.keep),
    (file: 'sandpiper.webp', score: 3.7, state: KeepState.pending),
    (file: 'warbler.webp', score: 4.8, state: KeepState.discard),
    (file: 'egret.webp', score: 3.9, state: KeepState.featured),
    (file: 'lark.jpg', score: 3.0, state: KeepState.keep),
    (file: 'gulls.jpg', score: 3.7, state: KeepState.pending),
  ];

  @override
  Widget build(BuildContext context) => Semantics(
    key: const Key('display-album-preview'),
    label: '相册预览，每行 $columns 张，${showRatingOverlay ? '显示' : '隐藏'}评分和挑片标记',
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Row(
        children: [
          for (var i = 0; i < columns; i++) ...[
            if (i > 0) const SizedBox(width: PhotoMasonryGrid.defaultSpacing),
            Expanded(
              child: AspectRatio(
                aspectRatio: PhotoMasonryGrid.defaultAspectRatio,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(PhotoTile.compactRadius),
                  child: ColoredBox(
                    color: AppColors.mist,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.asset('assets/bird_companion/settings/preview/${_examples[i].file}', fit: BoxFit.cover),
                        ...PhotoTile.overlayLayers(
                          score: _examples[i].score,
                          keepState: _examples[i].state,
                          compact: true,
                          selected: false,
                          showRatingOverlay: showRatingOverlay,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
