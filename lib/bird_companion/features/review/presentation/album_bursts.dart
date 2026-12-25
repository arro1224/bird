part of 'group_review_page.dart';

Widget _albumFrame(PhotoSummary p, ReviewMediaContext media, {bool preview = false}) => ProgressivePhotoImage(
  photo: p,
  kind: preview ? MediaAssetKind.preview : MediaAssetKind.thumbnail,
  loader: media.loader,
  coordinator: media.coordinator,
  deviceNamespace: media.deviceNamespace,
  allowNetworkFallback: media.allowNetworkFallback,
  fit: preview ? BoxFit.contain : BoxFit.cover,
  fallbackToThumbnail: preview,
  placeholderBuilder: (_) => const Center(child: CircularProgressIndicator()),
  missingBuilder: (_) => const Center(child: Icon(Icons.image_outlined)),
);

List<PhotoSummary> _frames(BirdGroup g) {
  final items = {for (final p in g.members) p.id: p};
  return [
    for (final id in {..._orderedPhotoIds(g), ...g.memberFileIds})
      if (items[id] != null) items[id]!,
  ];
}

class _AlbumBursts extends StatefulWidget {
  const _AlbumBursts({required this.state, required this.media, required this.open, required this.copy, required this.project});
  final GroupReviewState state;
  final ReviewMediaContext media;
  final ValueChanged<BirdGroup> open;
  final VoidCallback copy;
  final ReviewContext project;
  @override
  State<_AlbumBursts> createState() => _AlbumBurstsState();
}

class _AlbumBurstsState extends State<_AlbumBursts> {
  int tab = 0;
  bool _kept(PhotoSummary p) => KeepStateWireValue.fromWire(p.keepState).isRetained;
  Future<void> _compare(BirdGroup group) async {
    final frames = _frames(group);
    if (frames.length < 2) return;
    final deps = BirdCompanionScope.of(context);
    final media = widget.media;
    final project = widget.project;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BlocProvider(
          create: (_) => ComparisonReviewCubit(deps.reviewRepository, deps.refreshCoordinator, deps.dataChangeBus, project.batchId)..load(frames.take(2).map((e) => e.id).toList()),
          child: _AlbumCompare(frames: frames, media: media),
        ),
      ),
    );
    if (mounted) await context.read<GroupReviewCubit>().load(project.batchId, sceneId: project.sceneId);
  }

  Future<void> _quick(BirdGroup group) async {
    final frames = _frames(group);
    if (frames.isEmpty) return;
    var amount = 1;
    final ids = await showModalBottomSheet<List<String>>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.paperStrong,
      builder: (sheet) => StatefulBuilder(
        builder: (_, set) {
          final top = frames.take(amount);
          final fresh = top.where((p) => !_kept(p)).map((p) => p.id).toList();
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('快选本组', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 14),
                  if (frames.length > 1)
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 1, label: Text('推荐前 1 张')),
                        ButtonSegment(value: 2, label: Text('推荐前 2 张')),
                      ],
                      selected: {amount},
                      onSelectionChanged: (s) => set(() => amount = s.first),
                    ),
                  for (final p in top)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: SizedBox(width: 68, height: 54, child: _albumFrame(p, widget.media)),
                      ),
                      title: Text(p.filename, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(_kept(p) ? '已经保留' : '将新增保留'),
                    ),
                  const Text('只改变上方推荐照片的标记，保留原来的精选和其他照片。'),
                  const SizedBox(height: 14),
                  FilledButton(onPressed: fresh.isEmpty ? null : () => Navigator.pop(sheet, fresh), child: Text(fresh.isEmpty ? '推荐照片都已保留' : '新增保留 ${fresh.length} 张')),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && ids != null) await context.read<GroupReviewCubit>().keepSuggested(group, ids);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final groups = state.groups;
    final visible = groups.where((g) => tab == 0 || tab == 1 && g.members.any((p) => p.needsRecognitionReview) || tab == 2 && g.members.any(_kept)).toList();
    final busy = state.actingGroupId != null;
    final kept = groups.expand((g) => g.members).where(_kept).map((p) => p.id).toSet().length;
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(centerTitle: true, title: Text('连拍组 · ${groups.length} 组')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('全部')),
                  ButtonSegment(value: 1, label: Text('待核对')),
                  ButtonSegment(value: 2, label: Text('已保留')),
                ],
                selected: {tab},
                onSelectionChanged: (v) => setState(() => tab = v.first),
              ),
            ),
            Expanded(
              child: state.loading && groups.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : visible.isEmpty
                  ? Center(
                      child: TextButton(
                        onPressed: () => context.read<GroupReviewCubit>().load(widget.project.batchId, sceneId: widget.project.sceneId),
                        child: Text(state.error == null ? '没有符合条件的连拍组 · 刷新' : '加载失败，重新读取'),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                      itemCount: visible.length,
                      separatorBuilder: (_, i) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        final group = visible[i], frames = _frames(group);
                        final order = groups.indexOf(group) + 1;
                        final p = frames.firstOrNull;
                        final n = _orderedPhotoIds(group).length;
                        final saved = frames.where(_kept).length;
                        final pending = frames.any((f) => f.needsRecognitionReview);
                        return Material(
                          color: AppColors.paperStrong,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: const BorderSide(color: AppColors.outline),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(13),
                            child: Column(
                              children: [
                                InkWell(
                                  onTap: busy ? null : () => widget.open(group),
                                  child: Row(
                                    children: [
                                      if (p != null)
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(12),
                                          child: SizedBox(width: 88, height: 78, child: _albumFrame(p, widget.media)),
                                        ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '第 $order 组 · ${p?.displaySpecies ?? "连拍照片"}',
                                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 6),
                                            Text('共 $n 张 · 已保留 $saved 张', style: const TextStyle(color: AppColors.brand, fontSize: 15)),
                                            if (pending) const Text('有鸟名待核对', style: TextStyle(color: Color(0xff915616))),
                                          ],
                                        ),
                                      ),
                                      if (p != null) TextButton(onPressed: busy ? null : () => _quick(group), child: const Text('快选')),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: FilledButton.tonal(onPressed: busy || n == 0 ? null : () => widget.open(group), child: const Text('组内挑片')),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: OutlinedButton(onPressed: busy || frames.length < 2 ? null : () => _compare(group), child: const Text('对比照片')),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (kept > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                child: FilledButton.icon(onPressed: busy ? null : widget.copy, icon: const Icon(Icons.copy), label: Text('复制各组已保留的 $kept 张')),
              ),
          ],
        ),
      ),
    );
  }
}

class _AlbumCompare extends StatefulWidget {
  const _AlbumCompare({required this.frames, required this.media});
  final List<PhotoSummary> frames;
  final ReviewMediaContext media;
  @override
  State<_AlbumCompare> createState() => _AlbumCompareState();
}

class _AlbumCompareState extends State<_AlbumCompare> {
  late List<String> pair = widget.frames.take(2).map((p) => p.id).toList();
  final _shared = TransformationController();
  bool sync = true;
  @override
  void dispose() {
    _shared.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final chosen = [...pair];
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppColors.paperStrong,
      builder: (sheet) => StatefulBuilder(
        builder: (_, update) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheet).height * .72,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('选择两张对比', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                  const Text('先取消一张，再点另一张替换。'),
                  const SizedBox(height: 12),
                  Expanded(
                    child: GridView.builder(
                      itemCount: widget.frames.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.28),
                      itemBuilder: (context, i) {
                        final p = widget.frames[i];
                        final index = chosen.indexOf(p.id);
                        return InkWell(
                          onTap: () => update(() {
                            if (index >= 0) {
                              chosen.removeAt(index);
                            } else if (chosen.length < 2) {
                              chosen.add(p.id);
                            }
                          }),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _albumFrame(p, widget.media),
                                if (index >= 0)
                                  Positioned(
                                    top: 6,
                                    right: 6,
                                    child: CircleAvatar(
                                      radius: 15,
                                      backgroundColor: AppColors.brand,
                                      child: Text(index == 0 ? 'A' : 'B', style: const TextStyle(color: Colors.white)),
                                    ),
                                  ),
                                Positioned(
                                  bottom: 0,
                                  left: 0,
                                  right: 0,
                                  child: ColoredBox(
                                    color: Colors.black54,
                                    child: Text(
                                      '  ${p.filename}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  FilledButton(onPressed: chosen.length == 2 ? () => Navigator.pop(sheet, chosen) : null, child: const Text('对比这两张')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || picked == null) return;
    pair = picked;
    _shared.value = Matrix4.identity();
    await context.read<ComparisonReviewCubit>().load(pair);
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<ComparisonReviewCubit, ComparisonReviewState>(
    listener: (context, state) {
      if (state.message != null) {
        if (state.messageIsError) {
          BirdFeedback.error(context, state.message!);
        } else {
          BirdFeedback.success(context, state.message!);
        }
      }
    },
    builder: (context, state) {
      final cubit = context.read<ComparisonReviewCubit>();
      return Scaffold(
        backgroundColor: AppColors.paper,
        appBar: AppBar(
          title: const Text('照片对比'),
          centerTitle: true,
          actions: [TextButton(onPressed: state.saving || state.loading ? null : _choose, child: const Text('换照'))],
        ),
        body: SafeArea(
          child: state.loading
              ? const Center(child: CircularProgressIndicator())
              : state.items.length != 2
              ? Center(
                  child: TextButton(onPressed: () => cubit.load(pair), child: const Text('照片未能载入，点此重试')),
                )
              : LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < 2; i++)
                          Builder(
                            builder: (context) {
                              final item = state.items[i], p = item.photo.summary;
                              final mark = item.decision?.keepState ?? KeepStateWireValue.fromWire(p.keepState);
                              final letter = i == 0 ? 'A' : 'B';
                              return Column(
                                children: [
                                  SizedBox(
                                    height: ((box.maxHeight - 220) / 2).clamp(154.0, 350.0),
                                    width: double.infinity,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(15),
                                      child: ColoredBox(
                                        color: AppColors.mist,
                                        child: InteractiveViewer(key: ValueKey((sync, p.id)), transformationController: sync ? _shared : null, maxScale: 6, child: _albumFrame(p, widget.media, preview: true)),
                                      ),
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '$letter  ${p.filename}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                      if (p.rating?.totalScore != null) Text('画质 ${p.rating!.totalScore.toStringAsFixed(1)}'),
                                      TextButton(
                                        onPressed: state.saving || mark == KeepState.featured ? null : () => cubit.mark(p.id, mark.isRetained ? KeepState.pending : KeepState.keep),
                                        child: Text(
                                          mark == KeepState.featured
                                              ? '精选'
                                              : mark.isRetained
                                              ? '✓ 已保留'
                                              : '＋ 保留 $letter',
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: sync,
                          onChanged: (v) => setState(() {
                            _shared.value = Matrix4.identity();
                            sync = v;
                          }),
                          title: const Text('同步缩放'),
                        ),
                        FilledButton.icon(onPressed: state.saving ? null : cubit.keepBoth, icon: const Icon(Icons.done_all_rounded), label: const Text('两张都保留')),
                      ],
                    ),
                  ),
                ),
        ),
      );
    },
  );
}
