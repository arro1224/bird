import 'package:flutter/material.dart';
import '../gallery_cubit.dart';

class GalleryBirdSummaryNotice extends StatelessWidget {
  const GalleryBirdSummaryNotice({super.key, required this.state, required this.onRetry});
  final GalleryState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final status = state.birdSummaryStatus;
    final label = switch (status) {
      GalleryBirdSummaryStatus.hidden => null,
      GalleryBirdSummaryStatus.loading => '正在读取多鸟摘要…',
      GalleryBirdSummaryStatus.cache => '多鸟摘要为缓存，部分照片可能暂缺；连接盒子后下拉更新。',
      GalleryBirdSummaryStatus.unavailable => '部分照片暂无多鸟摘要，可进入照片详情查看。',
      GalleryBirdSummaryStatus.needsVersion => '照片列表缺少版本信息，多鸟摘要暂不可用。',
      GalleryBirdSummaryStatus.failed => '多鸟摘要暂不可用，请刷新重试。',
      GalleryBirdSummaryStatus.fresh => state.birdSummaries.values.any((s) => (s.candidateCount ?? 0) > 1 || s.truncated == true) ? '多目标含过滤目标；照片数量不变，鸟种筛选按主鸟。' : null,
    };
    if (label == null) return const SizedBox.shrink();
    final retry = status == GalleryBirdSummaryStatus.failed || status == GalleryBirdSummaryStatus.needsVersion || status == GalleryBirdSummaryStatus.unavailable;
    return Padding(
      key: const ValueKey('gallery-multibird-notice'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
          if (retry) TextButton(onPressed: onRetry, child: const Text('刷新')),
        ],
      ),
    );
  }
}
