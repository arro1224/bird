import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:flutter/material.dart';

class AnalysisPlaceholder extends StatelessWidget {
  const AnalysisPlaceholder({super.key, required this.state});
  final AnalysisState state;
  @override
  Widget build(BuildContext c) => ColoredBox(
    color: Theme.of(c).colorScheme.surfaceContainerHighest,
    child: Center(
      child: switch (state) {
        AnalysisState.completed => Icon(Icons.image_outlined, color: Theme.of(c).colorScheme.onSurfaceVariant, semanticLabel: '正在加载缩略图'),
        _ => Text(switch (state) {
          AnalysisState.processing => '正在识别',
          AnalysisState.failed => '未能完成识别',
          AnalysisState.skipped => '已跳过',
          AnalysisState.lowConfidence => '识别结果不确定',
          _ => '待分析',
        }),
      },
    ),
  );
}
