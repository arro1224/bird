part of 'gallery_page.dart';

String _photoScope(PhotoQuery q) {
  if (q.activeLabels.isEmpty) return '全部照片';
  if (q.activeLabels.length > 1) return '筛选结果';
  if (q.multiBirdOnly) return '多鸟照片';
  if (q.search?.isNotEmpty == true) return '搜索结果';
  if (q.species?.isNotEmpty == true) return q.species!;
  return q.activeLabels.single.split('：').last;
}

String _albumCopyLabel(GalleryState s) {
  if (s.query.activeLabels.isEmpty) return '复制全部';
  return s.hasMore || !s.resultComplete ? '复制筛选结果' : '复制筛选的 ${s.items.length} 张';
}

class _AlbumCopyAction extends StatelessWidget {
  const _AlbumCopyAction({required this.state, required this.offline, required this.onCopy, this.compact = false});
  final GalleryState state;
  final bool offline, compact;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final label = _albumCopyLabel(state);
    final enabled = state.resultComplete && state.items.isNotEmpty && !state.loading && !state.filtering && !offline;
    return Tooltip(
      message: label,
      child: TextButton(
        key: const Key('album-copy-project-button'),
        onPressed: enabled ? onCopy : null,
        style: TextButton.styleFrom(
          foregroundColor: Colors.black,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.content_copy_outlined, size: 20, color: enabled ? AppColors.brand : null),
            if (!compact) ...[
              const SizedBox(width: 5),
              Flexible(child: Text(state.query.activeLabels.isEmpty ? label : '复制筛选', maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ],
        ),
      ),
    );
  }
}

// Local history makes selection an actual back step at the root of the album tab.
class _AlbumVisit extends StatefulWidget {
  const _AlbumVisit({required this.child, required this.resume, required this.onOpen});
  final Widget child;
  final String? resume;
  final Future<void> Function(BuildContext, GalleryState, int) onOpen;
  @override
  State<_AlbumVisit> createState() => _AlbumVisitState();
}

class _AlbumVisitState extends State<_AlbumVisit> {
  LocalHistoryEntry? _entry;
  bool _didResume = false;
  final scroll = ScrollController();
  final gridKey = GlobalKey();
  int _visit = 0;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  // Use the grid's actual geometry, including its header and current column
  // count. The cover lives outside this sliver and is already at the top.
  double? _tileOffset(String id, {int? fallbackIndex}) {
    final grid = gridKey.currentWidget;
    final render = gridKey.currentContext?.findRenderObject();
    if (grid is! PhotoMasonryGrid || grid.photos.isEmpty || render is! RenderSliverGrid || render.geometry == null) return null;
    var index = grid.photos.indexWhere((p) => p.id == id);
    if (index < 0) {
      if (fallbackIndex == null) return null;
      index = fallbackIndex.clamp(0, grid.photos.length - 1);
    }
    final layout = render.gridDelegate.getLayout(render.constraints);
    return render.constraints.precedingScrollExtent + layout.getGeometryForChildIndex(index).scrollOffset;
  }

  VoidCallback? beforeDetail(GalleryCubit gallery, String id) {
    if (scroll.positions.length != 1 || !scroll.position.hasContentDimensions) return null;
    final visit = ++_visit;
    final position = scroll.position;
    final pixels = position.pixels;
    final atEnd = position.extentAfter < .5 && position.extentBefore > 0;
    final items = gallery.state.items;
    final query = jsonEncode(gallery.state.query.toJson());
    final grid = gridKey.currentWidget;
    final index = grid is PhotoMasonryGrid ? grid.photos.indexWhere((p) => p.id == id) : -1;
    final top = _tileOffset(id);
    final viewportY = top == null ? null : top - pixels;

    Future<void> restore() async {
      // Pop restores the shell's bottom bar on the next frame. Wait for
      // layout before reading extents, without assuming a navigation height.
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || visit != _visit || gallery.isClosed || scroll.positions.length != 1 || ModalRoute.of(context)?.isCurrent != true) return;
      final current = gallery.state;
      final pos = scroll.position;
      if (!pos.hasContentDimensions || pos.isScrollingNotifier.value || current.items.isEmpty || jsonEncode(current.query.toJson()) != query) return;
      var target = pixels;
      if (pixels <= 0) {
        target = pos.minScrollExtent;
      } else if (atEnd && current.items.last.id == items.last.id) {
        target = pos.maxScrollExtent;
      } else if (viewportY != null && index >= 0) {
        // Retain the photo's screen position if new photos arrived. If a
        // decision removed it from this filter, show its nearest neighbour.
        final offset = _tileOffset(id, fallbackIndex: index);
        if (offset != null) target = offset - viewportY;
      }
      target = target.clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if ((target - pos.pixels).abs() > .5) pos.jumpTo(target);
    }

    return () => unawaited(restore());
  }

  void _selectionChanged(BuildContext context, SelectionState selection) {
    if (selection.isSelecting && _entry == null) {
      final cubit = context.read<SelectionCubit>();
      _entry = LocalHistoryEntry(
        impliesAppBarDismissal: false,
        onRemove: () {
          _entry = null;
          if (!cubit.isClosed && cubit.state.isSelecting) cubit.clear();
        },
      );
      ModalRoute.of(context)?.addLocalHistoryEntry(_entry!);
    } else if (!selection.isSelecting) {
      _entry?.remove();
    }
  }

  Future<void> _resume(BuildContext context, GalleryState state) async {
    final id = widget.resume;
    if (_didResume || id == null || state.loading || state.filtering || state.error != null) return;
    _didResume = true;
    final cubit = context.read<GalleryCubit>();
    final query = state.query.toJson().toString();
    var index = state.items.indexWhere((p) => p.id == id);
    while (index < 0 && cubit.state.hasMore && cubit.state.error == null) {
      final n = cubit.state.items.length;
      await cubit.loadMore();
      if (!context.mounted || cubit.isClosed || cubit.state.query.toJson().toString() != query) return;
      if (cubit.state.items.length <= n) break;
      index = cubit.state.items.indexWhere((p) => p.id == id);
    }
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (index < 0) {
      BirdFeedback.error(context, '上次看到的照片不在当前结果里，已恢复筛选条件。');
      return;
    }
    final target = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted || !mounted || ModalRoute.of(context)?.isCurrent != true || cubit.isClosed) return;
      final current = cubit.state;
      if (target >= current.items.length || current.items[target].id != id || current.query.toJson().toString() != query) return;
      if (scroll.positions.length == 1 && scroll.position.hasContentDimensions) {
        final max = scroll.position.maxScrollExtent;
        final offset = _tileOffset(id) ?? 0.0;
        if (max.isFinite && max > 0) scroll.jumpTo(offset.clamp(0.0, max));
      }
      unawaited(widget.onOpen(context, current, target));
    });
  }

  @override
  Widget build(BuildContext context) => BlocListener<SelectionCubit, SelectionState>(
    listenWhen: (a, b) => a.isSelecting != b.isSelecting,
    listener: _selectionChanged,
    child: BlocListener<GalleryCubit, GalleryState>(listener: _resume, child: widget.child),
  );
}

class _AlbumControls extends StatelessWidget {
  const _AlbumControls({required this.state, required this.onGroups, required this.onMore});
  final GalleryState state;
  final VoidCallback onGroups, onMore;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<GalleryCubit>();
    final query = state.query;
    final selected = query.multiBirdOnly
        ? 'multibird'
        : query.species?.isNotEmpty == true
        ? 'species'
        : query.activeLabels.isEmpty
        ? 'all'
        : query.recognitionState ?? query.keepState ?? 'other';
    final count = state.items.length;
    // Show the live total in the existing summary line. Keep tab widths stable.
    final category = switch (query.recognitionState) {
      'needs_review' => '待确认',
      'recognized' => '识别度高',
      _ => query.analysisState == 'skipped' ? '已跳过' : null,
    };
    final total = state.categoryTotal;
    final showLoadedCount = state.hasMore || (!state.resultComplete && !state.refreshPending);
    const tabs = [('全部', 'all'), ('按鸟种', 'species'), ('待核对', 'needs_review'), ('多鸟', 'multibird'), ('已保留', 'keep'), ('不选', 'discard'), ('精选', 'featured')];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Material(
                color: AppColors.paperStrong,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: AppColors.outline),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _showGallerySearch(context),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        const Icon(Icons.search_rounded, color: AppColors.inkMuted, size: 20),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            query.search?.isNotEmpty == true ? query.search! : '搜索鸟名、标签或文件名',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, color: AppColors.inkMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('album-filter-button'),
              tooltip: '筛选照片',
              onPressed: () => _filters(context),
              icon: const Icon(Icons.tune_rounded, color: AppColors.brand),
            ),
            TextButton(
              onPressed: state.items.isEmpty ? null : context.read<SelectionCubit>().startSelecting,
              style: TextButton.styleFrom(foregroundColor: Colors.black, minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 5)),
              child: const Text('选择'),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, box) {
            return SingleChildScrollView(
              key: const ValueKey('album-quick-filters'),
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: box.maxWidth),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final tab in tabs)
                      Semantics(
                        key: ValueKey('gallery-category-${tab.$2}'),
                        selected: selected == tab.$2,
                        button: true,
                        child: InkWell(
                          onTap: () => tab.$2 == 'species' ? _speciesList(context) : cubit.refresh(query: query.forQuickCategory(tab.$2 == 'all' ? null : tab.$2)),
                          child: Container(
                            alignment: Alignment.center,
                            height: 48,
                            constraints: BoxConstraints(minWidth: tab.$1.length == 2 ? (box.maxWidth * .17).clamp(48.0, 110.0) : (box.maxWidth * .22).clamp(60.0, 145.0)),
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(
                              border: Border(bottom: BorderSide(width: 3, color: selected == tab.$2 ? AppColors.brand : Colors.transparent)),
                            ),
                            child: Text(
                              tab.$1,
                              style: TextStyle(fontSize: 16, fontWeight: selected == tab.$2 ? FontWeight.w800 : FontWeight.w500, color: selected == tab.$2 ? Colors.black : AppColors.inkMuted),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const Divider(height: 1, color: AppColors.outline),
        Row(
          children: [
            Expanded(
              child: Text(
                category != null && total != null
                    ? '$category $total'
                    : showLoadedCount
                    ? '已加载 $count 张'
                    : query.multiBirdOnly && count == 0
                    ? '多鸟 0'
                    : '$count 张照片',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, color: Colors.black, fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              onPressed: onGroups,
              icon: const Icon(Icons.layers_outlined, size: 19),
              label: const Text('连拍组', style: TextStyle(color: Colors.black)),
            ),
            IconButton(
              onPressed: () => _showLayout(context),
              tooltip: '布局与排序',
              icon: Icon(cubit.albumColumns == 2 ? Icons.grid_view_rounded : Icons.grid_on_rounded, color: AppColors.brand),
            ),
            IconButton(
              onPressed: onMore,
              tooltip: '更多照片操作',
              icon: const Icon(Icons.more_horiz, color: AppColors.brand),
            ),
          ],
        ),
      ],
    );
  }

  void _filters(BuildContext context) {
    final cubit = context.read<GalleryCubit>();
    guardBirdNavigation(
      context,
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => FilterSheet(
          initial: cubit.state.query,
          onApply: (q) => cubit.refresh(query: q),
        ),
      ),
    );
  }

  Future<void> _speciesList(BuildContext context) async {
    final groups = <String, int>{};
    final covers = <String, PhotoSummary>{};
    final deps = BirdCompanionScope.of(context);
    final session = deps.deviceSessionCubit.state;
    for (final photo in state.items) {
      final summary = state.birdSummaries[photo.id];
      final name = (summary != null && summary.photoVersion == photo.version ? summary.primaryDisplaySpecies : null) ?? photo.displaySpecies ?? photo.recognition?.top1Class;
      if (name != null && name.trim().isNotEmpty) {
        covers.putIfAbsent(name.trim(), () => photo);
        groups.update(name.trim(), (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final rows = groups.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final value = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.paperStrong,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheet).height * .65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18),
                child: Text('按鸟种查看', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22)),
              ),
              const Padding(padding: EdgeInsets.all(18), child: Text('下方统计当前已加载照片的主鸟。点鸟名可在本次拍摄中查找。')),
              ListTile(leading: const Icon(Icons.search), title: const Text('搜索其他鸟名'), onTap: () => Navigator.pop(sheet, '')),
              Expanded(
                child: ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) => ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 64,
                        height: 52,
                        child: ProgressivePhotoImage(
                          photo: covers[rows[i].key]!,
                          kind: MediaAssetKind.thumbnail,
                          loader: deps.mediaAssetService,
                          coordinator: deps.mediaAssetCoordinator,
                          deviceNamespace: session.device?.id,
                          allowNetworkFallback: session.isConnected,
                          fit: BoxFit.cover,
                          preserveDecodeAspectRatio: true,
                          cacheWidth: 200,
                          cacheHeight: 200,
                          placeholderBuilder: (_) => const ColoredBox(color: AppColors.mist),
                          missingBuilder: (_) => const Icon(Icons.image_outlined),
                        ),
                      ),
                    ),
                    title: Text(rows[i].key),
                    trailing: Text('${rows[i].value} 张  ›'),
                    onTap: () => Navigator.pop(sheet, rows[i].key),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (value == null || !context.mounted) return;
    if (value.isEmpty) {
      await _showGallerySearch(context);
      return;
    }
    await context.read<GalleryCubit>().refresh(
      query: PhotoQuery(sort: state.query.sort, species: value),
    );
  }
}

Future<void> _showLayout(BuildContext context) async {
  final cubit = context.read<GalleryCubit>();
  var columns = cubit.albumColumns;
  var sort = cubit.state.query.sort;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.paperStrong,
    builder: (sheet) => StatefulBuilder(
      builder: (_, update) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('布局与排序', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
              const SizedBox(height: 18),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 2, label: Text('2 列 · 大图')),
                  ButtonSegment(value: 3, label: Text('3 列 · 紧凑')),
                ],
                selected: {columns},
                onSelectionChanged: (v) => update(() => columns = v.first),
              ),
              const SizedBox(height: 14),
              for (final opt in [('captured_at_desc', '最新拍摄优先'), ('score_desc', '画质从高到低'), ('confidence_desc', '识别度从高到低'), ('recommended_desc', '系统推荐优先')])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: () => update(() => sort = opt.$1),
                  title: Text(opt.$2),
                  trailing: Icon(sort == opt.$1 ? Icons.check_circle_rounded : Icons.circle_outlined, color: AppColors.brand),
                ),
              const SizedBox(height: 10),
              FilledButton(onPressed: () => Navigator.pop(sheet, true), child: const Text('完成')),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted || cubit.isClosed) return;
  cubit.chooseColumns(columns);
  if (sort != cubit.state.query.sort) await cubit.refresh(query: cubit.state.query.copyWith(sort: sort, clearCursor: true));
}
