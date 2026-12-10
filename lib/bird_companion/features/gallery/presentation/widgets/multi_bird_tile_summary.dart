import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:flutter/material.dart';

/// One overlay and one tap target per photo. The count includes filtered birds.
class MultiBirdTileSummary extends StatelessWidget {
  const MultiBirdTileSummary({super.key, required this.summary, this.fromCache = false, this.topInset = 6});
  final MultiBirdSummary summary;
  final bool fromCache;
  final double topInset;

  String? get speciesLabel => summary.availability == MultiBirdSummaryAvailability.ready && summary.candidateCount! > 0
      ? summary.primarySubjectId == null
            ? '未指定主鸟'
            : summary.primaryDisplaySpecies == null
            ? '主鸟待识别'
            : '主鸟 · ${summary.primaryDisplaySpecies}'
      : null;

  String? get badgeLabel => switch (summary.availability) {
    MultiBirdSummaryAvailability.legacy => null,
    MultiBirdSummaryAvailability.pending => '待检测',
    MultiBirdSummaryAvailability.processing => '检测中',
    MultiBirdSummaryAvailability.failed => '检测失败',
    MultiBirdSummaryAvailability.notFound => '照片已移除',
    MultiBirdSummaryAvailability.ready =>
      summary.truncated!
          ? '多目标 · ${summary.totalDetectedCount ?? '≥${summary.candidateCount}'} 截断'
          : summary.candidateCount == 0
          ? '未检测到鸟'
          : summary.candidateCount! > 1
          ? '多目标 · ${summary.candidateCount}'
          : null,
  };

  @override
  Widget build(BuildContext context) {
    final badge = badgeLabel;
    final species = speciesLabel;
    if (badge == null && species == null) return const SizedBox.shrink();
    final label = [if (fromCache) '离线缓存', ?badge, if (summary.truncated == true) '仅展示 ${summary.candidateCount} 个目标', ?species].join('，');
    return IgnorePointer(
      child: Semantics(
        label: label,
        excludeSemantics: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compactBadge = constraints.maxWidth < 115 && summary.availability == MultiBirdSummaryAvailability.ready && (summary.candidateCount! > 1 || summary.truncated == true);
            final displayBadge = compactBadge
                ? summary.truncated!
                      ? '${summary.totalDetectedCount ?? '≥${summary.candidateCount}'} 截断'
                      : '${summary.candidateCount}目标'
                : badge;
            return Stack(
              children: [
                if (badge != null)
                  Positioned(
                    left: 5,
                    right: 27,
                    top: topInset,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: DecoratedBox(
                        key: ValueKey('multibird-badge-${summary.fileId}'),
                        decoration: BoxDecoration(color: AppColors.paper.withValues(alpha: .96), borderRadius: BorderRadius.circular(6)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                          child: Text(
                            fromCache
                                ? compactBadge
                                      ? '$displayBadge · 缓存'
                                      : '缓存 · $displayBadge'
                                : '$displayBadge',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 10, height: 1.15, color: AppColors.brand, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (species != null)
                  Positioned(
                    left: 7,
                    right: 7,
                    bottom: 7,
                    child: Text(
                      species,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
