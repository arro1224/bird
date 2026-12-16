import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_atmosphere.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class BirdSettingsScaffold extends StatelessWidget {
  const BirdSettingsScaffold({super.key, required this.title, required this.body, this.actions, this.onBack, this.bottomNavigationBar, this.titleFontSize});

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final VoidCallback? onBack;
  final Widget? bottomNavigationBar;
  final double? titleFontSize;

  @override
  Widget build(BuildContext context) => SettingsTypography.scope(context, _page(context));

  Widget _page(BuildContext context) {
    final toolbarHeight = (MediaQuery.textScalerOf(context).scale(22) * 2.4 + 6).clamp(64.0, double.infinity);
    return Scaffold(
      backgroundColor: Colors.white,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        centerTitle: true,
        toolbarHeight: toolbarHeight,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.white,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        title: Text(
          key: const Key('settings-page-title'),
          title,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontFamily: SettingsTypography.family,
            color: SettingsTypography.heading,
            fontWeight: FontWeight.w700,
            fontSize: titleFontSize ?? (MediaQuery.sizeOf(context).width < 360 || MediaQuery.textScalerOf(context).scale(16) > 18 ? 21 : 24),
            height: 1.2,
          ),
        ),
        leadingWidth: 60,
        leading: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.sm),
          child: IconButton(
            key: const Key('settings-back'),
            tooltip: '返回',
            onPressed: onBack ?? () => Navigator.maybePop(context),
            constraints: const BoxConstraints.tightFor(width: AppSpacing.minimumControl, height: AppSpacing.minimumControl),
            icon: const Icon(Icons.arrow_back_rounded, color: AppColors.forestPrimary, size: 24),
          ),
        ),
        actions: actions,
      ),
      body: Stack(
        children: [
          const Positioned.fill(child: BirdSettingsAtmosphere()),
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + toolbarHeight),
              child: DefaultTextStyle.merge(style: SettingsTypography.body, child: body),
            ),
          ),
        ],
      ),
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
