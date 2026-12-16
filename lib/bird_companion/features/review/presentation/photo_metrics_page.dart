import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/presentation/user_facing_text.dart';
import 'package:aves/bird_companion/core/widgets/bird_navigation.dart';
import 'package:aves/bird_companion/core/widgets/natural_backdrop.dart';
import 'package:flutter/material.dart';

class PhotoMetricsPage extends StatelessWidget {
  const PhotoMetricsPage({
    super.key,
    required this.photo,
    required this.photoView,
    required this.conclusion,
    this.manual = false,
    this.hint,
    this.notice,
    this.candidates = const [],
    this.editLabel = '改鸟名',
    this.onEdit,
    this.restoreAction,
    this.score,
  });

  final PhotoSummary photo;
  final Widget photoView;
  final String conclusion, editLabel;
  final String? hint, notice;
  final bool manual;
  final List<({String name, double confidence})> candidates;
  final VoidCallback? onEdit;
  final Widget? restoreAction;
  final ({String label, String value})? score;

  @override
  Widget build(BuildContext context) {
    final clarity = switch (photo.clarityState) {
      ClarityState.clear => '清晰',
      ClarityState.average => '一般',
      ClarityState.blurred => '模糊',
      ClarityState.unknown => null,
    };
    final photoScore = score;
    final controlTextStyle = Theme.of(context).textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w800,
    );
    final recognitionLabel = Text(
      manual ? '你选的鸟名' : 'AI 识鸟',
      textAlign: onEdit == null ? TextAlign.start : TextAlign.center,
      style: controlTextStyle?.copyWith(color: AppColors.brand),
    );
    final titleStyle = Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: AppColors.brandDark);
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: BirdSecondaryAppBar(title: '详细指标'),
      body: NaturalBackdrop(
        dense: true,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              photoView,
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (onEdit == null)
                        recognitionLabel
                      else
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: AppSpacing.xs,
                            children: [
                              Expanded(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: AppColors.brandLight,
                                    borderRadius: BorderRadius.circular(AppSpacing.radiusControl),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(AppSpacing.xs),
                                    child: Center(child: recognitionLabel),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: onEdit,
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, AppSpacing.minimumControl),
                                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                                    textStyle: controlTextStyle,
                                  ),
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  label: Text(editLabel, textAlign: TextAlign.center),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        conclusion,
                        key: const ValueKey('photo-metrics-conclusion'),
                        style: titleStyle,
                      ),
                      if (hint case final text?) Text(text, style: const TextStyle(color: AppColors.inkMuted)),
                      if (notice case final text?)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(text, style: const TextStyle(color: AppColors.inkMuted)),
                        ),
                      if (candidates.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ExpansionTile(
                          key: const ValueKey('photo-metrics-candidates'),
                          tilePadding: EdgeInsets.zero,
                          leading: const Icon(Icons.info_outline_rounded, color: AppColors.brand),
                          title: Text(manual ? 'AI 识别明细' : '识别明细', style: const TextStyle(fontWeight: FontWeight.w800)),
                          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text('盒子给出的把握程度', style: TextStyle(color: AppColors.inkMuted)),
                            for (final candidate in candidates) _MetricRow(label: candidate.name, value: UserFacingText.recognitionPercent(candidate.confidence)),
                          ],
                        ),
                      ],
                      if (restoreAction case final restore?) Align(alignment: Alignment.centerLeft, child: restore),
                    ],
                  ),
                ),
              ),
              if (clarity != null || photoScore != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('整张照片', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                        if (photoScore != null) _MetricRow(label: photoScore.label, value: photoScore.value),
                        if (clarity != null) _MetricRow(label: '清晰度', value: clarity, valueKey: const ValueKey('photo-detail-clarity')),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class PhotoMetricsLink extends StatelessWidget {
  const PhotoMetricsLink({super.key, required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    enabled: onTap != null,
    leading: const Icon(Icons.bar_chart_rounded, color: AppColors.brand),
    title: const Text(
      '详细指标',
      style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.brandDark),
    ),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: onTap,
  );
}

class PhotoRecognitionBadge extends StatelessWidget {
  const PhotoRecognitionBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: AppColors.brandLight, borderRadius: BorderRadius.circular(8)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text(
        label,
        style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.w800),
      ),
    ),
  );
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.label, required this.value, this.valueKey});

  final String label, value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: AppColors.inkMuted)),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            value,
            key: valueKey,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}
