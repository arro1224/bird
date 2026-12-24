import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/presentation/user_facing_text.dart';
import 'package:flutter/material.dart';

/// Recognition belongs to the selected subject. Only the score and clarity
/// describe the whole photo.
class PhotoMetricsPanel extends StatefulWidget {
  const PhotoMetricsPanel({
    super.key,
    required this.photo,
    required this.conclusion,
    this.enabled = true,
    this.ordinal,
    this.thumbnail,
    this.manual = false,
    this.hint,
    this.notice,
    this.candidates = const [],
    this.editLabel = '改鸟名',
    this.onEdit,
    this.restoreAction,
    this.score,
    this.onExpansionChanged,
    this.focused = false,
    this.onToggleFocus,
  });

  final PhotoSummary photo;
  final int? ordinal;
  final Widget? thumbnail;
  final String conclusion, editLabel;
  final String? hint, notice;
  final bool manual, enabled, focused;
  final List<({String name, double confidence})> candidates;
  final VoidCallback? onEdit, onToggleFocus;
  final Widget? restoreAction;
  final ({String label, String value, String maximum})? score;
  final ValueChanged<bool>? onExpansionChanged;

  @override
  State<PhotoMetricsPanel> createState() => _PhotoMetricsPanelState();
}

class _PhotoMetricsPanelState extends State<PhotoMetricsPanel> {
  bool _expanded = false;
  double _previousOffset = 0;
  static const _duration = Duration(milliseconds: 220);

  void _toggle() {
    final position = Scrollable.maybeOf(context)?.position;
    if (!_expanded) _previousOffset = position?.pixels ?? 0;
    setState(() => _expanded = !_expanded);
    widget.onExpansionChanged?.call(_expanded);
    // Wait for the new scroll extent before aligning the panel or restoring
    // the previous position in the picking controls.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || position == null || Scrollable.maybeOf(context)?.position != position) return;
      if (_expanded) {
        position.ensureVisible(context.findRenderObject()!, duration: _duration, curve: Curves.easeOut);
      } else {
        position.animateTo(_previousOffset.clamp(position.minScrollExtent, position.maxScrollExtent), duration: _duration, curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final clarity = switch (widget.photo.clarityState) {
      ClarityState.clear => '清晰',
      ClarityState.average => '一般',
      ClarityState.blurred => '模糊',
      ClarityState.unknown => null,
    };
    final opened = _expanded && widget.enabled;
    final summary = [?clarity, if (widget.score case final metric?) '${metric.value} / ${metric.maximum}'].join('   ');
    return Card(
      margin: EdgeInsets.only(top: opened ? 8 : 0),
      elevation: 0,
      color: AppColors.paperStrong,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: opened ? AppColors.outlineStrong : AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: opened,
            child: InkWell(
              onTap: widget.enabled ? _toggle : null,
              child: Container(
                alignment: Alignment.centerLeft,
                constraints: const BoxConstraints(minHeight: 60),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.end,
                  spacing: 6,
                  children: [
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.bar_chart_rounded, color: AppColors.brand),
                        SizedBox(width: 8),
                        Text(
                          '详细指标',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink),
                        ),
                      ],
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      children: [
                        if (opened && widget.onToggleFocus != null)
                          TextButton.icon(
                            key: const ValueKey('photo-metrics-focus'),
                            onPressed: widget.onToggleFocus,
                            style: TextButton.styleFrom(foregroundColor: AppColors.forestPrimary, padding: const EdgeInsets.symmetric(horizontal: 6)),
                            icon: Icon(widget.focused ? Icons.fit_screen_outlined : Icons.crop_free_rounded, size: 18),
                            label: Text(widget.focused ? '看原图' : '看这只', style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        if (!opened && summary.isNotEmpty) Text(summary, style: const TextStyle(fontSize: 14, color: AppColors.inkMuted)),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (opened) const Text('收起', style: TextStyle(fontSize: 14, color: AppColors.brand)),
                            Icon(opened ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: AppColors.brandDark),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (opened)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _recognition(context),
                  if (widget.notice case final notice?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(notice, style: const TextStyle(color: AppColors.inkMuted)),
                    ),
                  if (widget.candidates.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Wrap(
                      key: const ValueKey('photo-metrics-candidates'),
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        Text(widget.manual ? 'AI 原始候选' : '候选鸟种', style: _sectionTitle),
                        const Text('识别置信度', style: TextStyle(fontSize: 14, color: AppColors.inkMuted)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (final (index, row) in widget.candidates.indexed) _CandidateRow(name: row.name, confidence: row.confidence, leading: index == 0),
                  ],
                  if (widget.restoreAction case final restore?) Align(alignment: Alignment.centerLeft, child: restore),
                  if (clarity != null || widget.score != null) ...[
                    const Divider(height: 24, color: AppColors.divider),
                    const Text('整张照片', style: _sectionTitle),
                    const SizedBox(height: 8),
                    _PhotoQuality(clarity: clarity, score: widget.score),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _recognition(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 19 || MediaQuery.sizeOf(context).width < 360;
    final edit = widget.onEdit == null
        ? null
        : OutlinedButton.icon(
            key: const ValueKey('photo-metrics-edit'),
            onPressed: widget.onEdit,
            style: OutlinedButton.styleFrom(
              backgroundColor: AppColors.paperStrong,
              foregroundColor: AppColors.brand,
              side: const BorderSide(color: AppColors.outlineStrong),
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: Text(widget.editLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
          );
    return Container(
      decoration: BoxDecoration(color: AppColors.brandLight.withValues(alpha: .72), borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 10,
            children: [
              if (widget.thumbnail case final thumbnail?)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox.square(dimension: 52, child: thumbnail),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      children: [
                        if (widget.ordinal case final n?) Text('$n 号鸟 · ', style: _sourceStyle),
                        Text(widget.manual ? '你选的鸟名' : 'AI 识别', style: _sourceStyle),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.conclusion,
                      key: const ValueKey('photo-metrics-conclusion'),
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.ink),
                    ),
                    if (widget.hint case final hint?) Text(hint, style: const TextStyle(color: AppColors.inkMuted)),
                  ],
                ),
              ),
              if (!stacked) ?edit,
            ],
          ),
          if (stacked && edit != null) Padding(padding: const EdgeInsets.only(top: 8), child: edit),
        ],
      ),
    );
  }

  static const _sectionTitle = TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink);
  static const _sourceStyle = TextStyle(fontSize: 13, color: AppColors.brand);
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({required this.name, required this.confidence, required this.leading});

  final String name;
  final double confidence;
  final bool leading;

  @override
  Widget build(BuildContext context) {
    final percent = UserFacingText.recognitionPercent(confidence);
    final style = TextStyle(fontSize: 16, fontWeight: leading ? FontWeight.w800 : FontWeight.w500, color: leading ? AppColors.forestPrimary : AppColors.ink);
    final bar = LinearProgressIndicator(
      value: confidence.clamp(0.0, 1.0),
      minHeight: 7,
      borderRadius: BorderRadius.circular(6),
      color: leading ? AppColors.brand : AppColors.brandSoft,
      backgroundColor: AppColors.brandLight,
    );
    final species = Text(name, style: style);
    final confidenceLabel = Text(percent, textAlign: TextAlign.end, style: style);
    return Semantics(
      label: '$name，识别置信度 $percent',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final fontSize = MediaQuery.textScalerOf(context).scale(16);
            if (constraints.maxWidth < fontSize * 16) {
              return Column(
                spacing: 6,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [species, confidenceLabel]),
                  bar,
                ],
              );
            }
            return Row(
              spacing: 10,
              children: [
                Expanded(flex: 4, child: species),
                Expanded(flex: 7, child: bar),
                SizedBox(width: fontSize * 3.9, child: confidenceLabel),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PhotoQuality extends StatelessWidget {
  const _PhotoQuality({required this.clarity, required this.score});
  static const _valueStyle = TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: AppColors.forestPrimary);

  final String? clarity;
  final ({String label, String value, String maximum})? score;

  @override
  Widget build(BuildContext context) {
    final columns = [
      if (score case final metric?) _value(Icons.bar_chart_rounded, metric.label, metric.value, maximum: metric.maximum),
      if (clarity case final text?) _value(Icons.center_focus_strong_outlined, '清晰度', text, key: const ValueKey('photo-detail-clarity')),
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.paper, borderRadius: BorderRadius.circular(14)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (columns.length == 1) return columns.single;
          if (constraints.maxWidth < MediaQuery.textScalerOf(context).scale(14) * 17) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: columns);
          }
          return Row(
            children: [
              Expanded(child: columns.first),
              const SizedBox(height: 46, child: VerticalDivider(width: 28, color: AppColors.outline)),
              Expanded(child: columns.last),
            ],
          );
        },
      ),
    );
  }

  Widget _value(IconData icon, String label, String value, {Key? key, String? maximum}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Icon(icon, size: 17, color: AppColors.brand),
          const SizedBox(width: 5),
          Expanded(
            child: Text(label, style: const TextStyle(color: AppColors.inkMuted, fontSize: 14)),
          ),
        ],
      ),
      const SizedBox(height: 2),
      if (maximum == null)
        Text(value, key: key, style: _valueStyle)
      else
        Text.rich(
          TextSpan(
            text: value,
            children: [
              TextSpan(
                text: ' / $maximum',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.inkMuted),
              ),
            ],
          ),
          key: key,
          style: _valueStyle,
        ),
    ],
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
