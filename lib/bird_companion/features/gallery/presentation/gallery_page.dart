import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'dart:async';
import 'dart:convert';
import 'package:aves/bird_companion/core/network/api_exception.dart';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/app_shell.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/core/models/device_models.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/session/device_session.dart';
import 'package:aves/bird_companion/core/session/device_session_cubit.dart';
import 'package:aves/bird_companion/core/sync/pending_operation.dart';
import 'package:aves/bird_companion/core/widgets/bird_feedback.dart';
import 'package:aves/bird_companion/core/widgets/error_notice.dart';
import 'package:aves/bird_companion/core/widgets/page_back_button.dart';
import 'package:aves/bird_companion/core/widgets/natural_backdrop.dart';
import 'package:aves/bird_companion/features/batches/presentation/batch_list_cubit.dart';
import 'package:aves/bird_companion/features/batches/domain/batch_repository.dart';
import 'package:aves/bird_companion/features/device/presentation/device_status_cubit.dart';
import 'package:aves/bird_companion/features/device/presentation/widgets/device_status_sheet.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_entry_guard.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/gallery_timing.dart';
import 'package:aves/bird_companion/features/gallery/domain/batch_tag_change.dart';
import 'package:aves/bird_companion/features/gallery/domain/gallery_copy_scope.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_version_batch_coordinator.dart';
import 'package:aves/bird_companion/features/gallery/presentation/gallery_cubit.dart';
import 'package:aves/bird_companion/features/gallery/presentation/selection_cubit.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/active_filter_summary.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/batch_add_tags_dialog.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/batch_remove_tags_dialog.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/album_history_entry.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/filter_sheet.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/gallery_candidate_notice.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/gallery_search_dialog.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/photo_masonry_grid.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/photo_tile.dart';
import 'package:aves/bird_companion/features/gallery/presentation/widgets/selection_action_bar.dart';
import 'package:aves/bird_companion/features/jobs/domain/job_page.dart';
import 'package:aves/bird_companion/features/review/domain/review_checkpoint.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliverGrid, ScrollCacheExtent;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_summaries.dart';
import 'widgets/gallery_bird_summary_notice.dart';
import 'package:aves/bird_companion/features/gallery/domain/multibird_gallery_models.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/copy/domain/photo_copy_selection_repository.dart';

part 'album_controls.dart';

MultiBirdSummaries? _summaryReader(BuildContext context) {
  try {
    final repository = BirdCompanionScope.of(context).multiBirdRepository;
    return repository is MultiBirdSummaries ? repository as MultiBirdSummaries : null;
  } on NoSuchMethodError {
    return null; // Legacy dependency fixtures without the optional extension.
  }
}

class GalleryPage extends StatelessWidget {
  const GalleryPage({
    super.key,
    required this.batchId,
    this.batchName,
    this.createdAt,
    this.totalCount,
    this.pendingCount,
    this.keepCount,
    this.discardCount,
    this.initialQuery = const PhotoQuery(),
    this.restoreSavedView = true,
    this.rootMode = false,
    this.reviewContext,
    this.timing,
    this.batchSummary,
  });
  final String batchId;
  final String? batchName;
  final DateTime? createdAt;
  final int? totalCount;
  final int? pendingCount;
  final int? keepCount;
  final int? discardCount;
  final PhotoQuery initialQuery;
  final bool restoreSavedView;
  final bool rootMode;
  final ReviewContext? reviewContext;
  final GalleryTiming? timing;
  final BatchSummary? batchSummary;

  @override
  Widget build(BuildContext context) => BlocBuilder<DeviceSessionCubit, DeviceSessionState>(
    bloc: BirdCompanionScope.of(context).deviceSessionCubit,
    buildWhen: (previous, current) => previous.device?.id != current.device?.id,
    builder: (context, session) => _buildGallery(context, session.device?.id),
  );

  Widget _buildGallery(BuildContext context, String? deviceId) => MultiBlocProvider(
    key: ValueKey((deviceId, batchId)),
    providers: [
      BlocProvider(
        create: (_) =>
            GalleryCubit(
                BirdCompanionScope.of(context).photoRepository,
                batchId,
                BirdCompanionScope.of(context).refreshCoordinator,
                BirdCompanionScope.of(context).dataChangeBus,
                BirdCompanionScope.of(context).cache,
                BirdCompanionScope.of(context).pendingOperationStore,
                () => BirdCompanionScope.of(context).deviceSessionCubit.state.device?.id,
                BirdCompanionScope.of(context).reviewCheckpointStore,
                BirdCompanionScope.of(context).settingsStore,
                BirdCompanionScope.of(context).batchRepository is BatchSummaryReader ? BirdCompanionScope.of(context).batchRepository as BatchSummaryReader : null,
                _summaryReader(context),
              )
              ..diagnostic = (event) {
                BirdCompanionScope.of(context).connectionAttempts.record(event);
              }
              ..seedReviewCounts(
                pendingCount: pendingCount,
                keepCount: keepCount,
                discardCount: discardCount,
              )
              ..restoreAndRefresh(
                initialQuery,
                restoreSavedView: restoreSavedView,
                exactQuery: reviewContext?.currentPhotoId != null,
                timing: timing,
              ),
      ),
      BlocProvider(create: (_) => SelectionCubit()),
      if (rootMode)
        BlocProvider(
          create: (_) => DeviceStatusCubit(
            BirdCompanionScope.of(context).deviceRepository,
            BirdCompanionScope.of(context).deviceSessionCubit,
            BirdCompanionScope.of(context).refreshCoordinator,
            BirdCompanionScope.of(context).dataChangeBus,
          )..load(),
        ),
    ],
    child: _GallerySummaryBinding(
      summary: batchSummary,
      child: _GalleryView(
        batchId: batchId,
        batchName: batchName,
        createdAt: createdAt,
        totalCount: totalCount,
        rootMode: rootMode,
        reviewContext: reviewContext,
      ),
    ),
  );
}

class _GallerySummaryBinding extends StatefulWidget {
  const _GallerySummaryBinding({required this.summary, required this.child});
  final BatchSummary? summary;
  final Widget child;
  @override
  State<_GallerySummaryBinding> createState() => _GallerySummaryBindingState();
}

class _GallerySummaryBindingState extends State<_GallerySummaryBinding> {
  void _apply() {
    final summary = widget.summary;
    if (summary?.countsDeviceId == null) return;
    context.read<GalleryCubit>().applyBatchSummary(summary!, deviceId: summary.countsDeviceId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _apply();
  }

  @override
  void didUpdateWidget(_GallerySummaryBinding oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.summary != oldWidget.summary) _apply();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _GalleryView extends StatelessWidget {
  const _GalleryView({
    required this.batchId,
    this.batchName,
    this.createdAt,
    this.totalCount,
    required this.rootMode,
    this.reviewContext,
  });
  final String batchId;
  final String? batchName;
  final DateTime? createdAt;
  final int? totalCount;
  final bool rootMode;
  final ReviewContext? reviewContext;

  ReviewContext get _reviewContext => reviewContext ?? ReviewContext(batchId: batchId, batchName: batchName);

  bool _compactAlbumToolbar(BuildContext context) => MediaQuery.sizeOf(context).width < 360 || MediaQuery.textScalerOf(context).scale(28) > 36;

  void _addOrSwitchAlbumDevice(BuildContext context) {
    unawaited(
      guardBirdNavigation(
        context,
        () => Navigator.of(context, rootNavigator: true).pushNamed<void>(
          BirdRoutes.connection,
          arguments: const ConnectionArgs(entryMode: ConnectionEntryMode.addOrSwitch),
        ),
      ),
    );
  }

  Future<void> _openCurrentBatchCopy(BuildContext context) => guardBirdNavigation<void>(context, () async {
    final gallery = context.read<GalleryCubit>();
    if (!gallery.state.resultComplete) return;
    final dependencies = BirdCompanionScope.of(context);
    final sourceDevice = dependencies.deviceSessionCubit.state.device;
    try {
      // Start both frozen-v1 reads together, then navigate only with their
      // authoritative result instead of the album tab's retained batch id.
      final results = await Future.wait<Object?>([
        dependencies.batchRepository.current(),
        dependencies.jobRepository.page(),
      ]);
      final currentProject = results[0] as BatchSummary?;
      final jobs = results[1] as JobPage;
      if (!context.mounted || !gallery.state.resultComplete) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      final currentDevice = dependencies.deviceSessionCubit.state.device;
      if (sourceDevice?.id != currentDevice?.id || sourceDevice?.baseUri != currentDevice?.baseUri) return;

      final decision = resolveCurrentCopyEntry(
        displayedBatchId: batchId,
        currentProject: currentProject,
        jobs: jobs.items,
      );
      if (!decision.enabled) {
        dependencies.dataChangeBus.publish(
          const {AppDataResource.batches, AppDataResource.photos},
          reason: 'album_copy_entry_revalidated',
        );
        BirdFeedback.error(context, decision.reason!);
        return;
      }
      final arguments = await _copyArguments(context);
      if (!context.mounted) return;
      await Navigator.of(context).pushNamed<void>(
        BirdRoutes.copyConfirmation,
        arguments: arguments,
      );
    } catch (error) {
      if (!context.mounted) return;
      final message = UserMessageMapper.fromError(error);
      BirdFeedback.error(context, '${message.title}：${message.message}');
    }
  });

  Future<CopyConfirmationArgs> _copyArguments(BuildContext context) async {
    final dependencies = BirdCompanionScope.of(context);
    final gallery = context.read<GalleryCubit>();
    final query = gallery.state.query;
    final device = dependencies.deviceSessionCubit.state.device;
    final signature = query.toJson().toString();
    // 与任务页复制入口共用同一份构造规则，避免两个入口给出不同集合（F07）。
    final result = await galleryCopyArgsForQuery(
      batchId: batchId,
      query: query,
      photos: dependencies.photoRepository,
      copies: dependencies.copyRepository,
      deviceId: device?.id,
      isCurrent: () =>
          context.mounted &&
          dependencies.deviceSessionCubit.state.isConnected &&
          dependencies.deviceSessionCubit.state.device?.id == device?.id &&
          dependencies.deviceSessionCubit.state.device?.baseUri == device?.baseUri &&
          gallery.state.query.toJson().toString() == signature,
    );
    // The album's "all" action must not inherit the task tab's default of kept photos.
    if (result.scope == null && query.activeLabels.isEmpty) {
      return CopyConfirmationArgs(batchId, scope: CopyScope.batchAllAssets.wireValue, sourceDeviceId: device?.id);
    }
    return result;
  }

  Future<void> _openFilteredCopy(BuildContext context) => guardBirdNavigation<void>(context, () async {
    try {
      final arguments = await _copyArguments(context);
      if (context.mounted) await Navigator.of(context).pushNamed<void>(BirdRoutes.copyConfirmation, arguments: arguments);
    } catch (error) {
      if (context.mounted) BirdFeedback.error(context, UserMessageMapper.fromError(error).message);
    }
  });

  Future<void> _openPhoto(BuildContext context, GalleryState state, int index) async {
    final photo = state.items[index];
    final selection = context.read<SelectionCubit>();
    if (selection.state.isSelecting) {
      selection.toggle(photo.id);
      return;
    }
    await guardBirdNavigation<void>(context, () async {
      final gallery = context.read<GalleryCubit>();
      final photoIds = state.items.map((item) => item.id).toList(growable: false);
      final photoContext = _reviewContext.openPhotos(
        photoIds,
        initialIndex: index,
        label: _photoScope(state.query),
      );
      final dependencies = BirdCompanionScope.of(context);
      final batchCubit = rootMode ? context.read<BatchListCubit>() : null;
      final batchBeforeReview = batchCubit?.state.current;
      final reviewChanges = <ReviewDecisionChanged>[];
      final reviewSubscription = rootMode
          ? dependencies.dataChangeBus.changes
                .where(
                  (change) => change is ReviewDecisionChanged && change.projectId == batchId,
                )
                .cast<ReviewDecisionChanged>()
                .listen(reviewChanges.add)
          : null;
      final deviceId = dependencies.deviceSessionCubit.state.device?.id.trim();
      if (deviceId?.isNotEmpty == true) {
        unawaited(
          dependencies.reviewCheckpointStore.save(
            ReviewCheckpoint.fromContext(
              deviceId: deviceId!,
              context: photoContext,
              query: state.query,
            ),
          ),
        );
      }
      final restore = context.findAncestorStateOfType<_AlbumVisitState>()?.beforeDetail(gallery, photo.id);
      try {
        await Navigator.of(context).pushNamed(
          BirdRoutes.photoDetail,
          arguments: PhotoDetailArgs.fromReview(
            photoContext,
            fileId: photo.id,
            totalCount: state.hasMore ? null : photoIds.length,
            groupMembers: state.items,
            hasMoreSequence: state.hasMore,
            loadMoreSequence: () async {
              if (gallery.isClosed) return PhotoSequencePage(ids: photoIds, photos: state.items, hasMore: false);
              await gallery.loadMore();

              final current = gallery.state;
              return PhotoSequencePage(
                ids: current.items.map((item) => item.id).toList(growable: false),
                photos: current.items,
                hasMore: current.hasMore,
              );
            },
          ),
        );
      } finally {
        restore?.call();
        await reviewSubscription?.cancel();
      }
      if (batchCubit != null && batchBeforeReview != null && reviewChanges.isNotEmpty && !batchCubit.isClosed) {
        batchCubit.reconcileReviewChanges(
          batchBeforeReview,
          reviewChanges,
        );
      }
    });
  }

  Widget _tile(BuildContext context, GalleryState state, int index, {bool cover = false}) {
    final photo = state.items[index];
    return _SelectablePhotoTile(
      photo: photo,
      cover: cover,
      search: state.query.search,
      compact: context.read<GalleryCubit>().albumColumns == 3,
      showRatingOverlay: state.showRatingOverlay,
      birdSummary: state.birdSummaries[photo.id],
      birdSummaryFromCache: state.birdSummaryStatus == GalleryBirdSummaryStatus.cache,
      onFirstThumbnail: context.read<GalleryCubit>().visibleTiming?.firstThumbnail,
      onTap: () => _openPhoto(context, state, index),
      onLongPress: () => context.read<SelectionCubit>().toggle(photo.id),
    );
  }

  void _openGroups(BuildContext context) => unawaited(
    guardBirdNavigation<void>(
      context,
      () => Navigator.of(context).pushNamed<void>(
        BirdRoutes.groupReview,
        arguments: GroupReviewArgs(batchId, reviewContext: _reviewContext.openPhotos(const [], label: '连拍组')),
      ),
    ),
  );

  Future<void> _more(BuildContext context) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.paperStrong,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: Text('照片操作', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
              ),
              for (final entry in [
                ('select', Icons.checklist_rounded, '选择照片'),
                ('review', Icons.burst_mode_outlined, '按连拍组挑选'),
                ('scenes', Icons.landscape_outlined, '按场景浏览'),
                ('sort', Icons.grid_view_rounded, '布局与排序'),
                ('history', Icons.history_rounded, '拍摄记录'),
                if (rootMode) ('box', Icons.add_link_rounded, '查找或切换盒子'),
              ])
                ListTile(
                  leading: Icon(entry.$2, color: AppColors.brand),
                  title: Text(entry.$3),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheet, entry.$1),
                ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 'select':
        context.read<SelectionCubit>().startSelecting();
      case 'review':
        _openGroups(context);
      case 'history':
        openAlbumHistory(context);
      case 'scenes':
        await Navigator.of(context).pushNamed(
          BirdRoutes.scenes,
          arguments: SceneListArgs(batchId, batchName: batchName, totalCount: totalCount, reviewContext: _reviewContext),
        );
      case 'sort':
        await _showLayout(context);
      case 'box':
        _addOrSwitchAlbumDevice(context);
    }
  }

  @override
  Widget build(BuildContext context) => _AlbumVisit(
    resume: reviewContext?.currentPhotoId,
    onOpen: _openPhoto,
    child: BlocListener<SelectionCubit, SelectionState>(
      listenWhen: (previous, current) => previous.isSelecting != current.isSelecting,
      listener: (context, selection) => BirdShellNavigation.maybeOf(
        context,
      )?.setBottomNavigationVisible(!selection.isSelecting),
      child: BlocSelector<SelectionCubit, SelectionState, bool>(
        selector: (state) => !state.isSelecting,
        builder: (context, selectionIsEmpty) => PopScope(
          canPop: selectionIsEmpty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !selectionIsEmpty) {
              context.read<SelectionCubit>().clear();
            }
          },
          child: Scaffold(
            backgroundColor: AppColors.paper,
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(kToolbarHeight),
              child: BlocBuilder<SelectionCubit, SelectionState>(
                builder: (context, selection) => AppBar(
                  automaticallyImplyLeading: !rootMode,
                  titleSpacing: rootMode && !selection.isSelecting && _compactAlbumToolbar(context) ? 8 : null,
                  leading: !selection.isSelecting
                      ? rootMode
                            ? null
                            : const BirdPageBackButton()
                      : IconButton(tooltip: '退出多选', onPressed: context.read<SelectionCubit>().clear, icon: const Icon(Icons.close_rounded)),
                  centerTitle: selection.isSelecting,
                  title: selection.isSelecting
                      ? Text('已选择 ${selection.ids.length} 张', style: const TextStyle(color: Colors.black))
                      : rootMode
                      ? Text(
                          '相册',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                            color: Colors.black,
                            fontSize: _compactAlbumToolbar(context) ? 24 : 28,
                            fontWeight: FontWeight.w800,
                          ),
                        )
                      : BlocBuilder<GalleryCubit, GalleryState>(
                          buildWhen: (previous, current) => previous.query != current.query || previous.items.length != current.items.length,
                          builder: (_, state) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(batchName ?? '拍摄记录', maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text(
                                state.query.activeLabels.isNotEmpty
                                    ? '${state.hasMore ? "已加载" : "筛选出"} ${state.items.length} 张'
                                    : totalCount == null
                                    ? '已加载 ${state.items.length} 张'
                                    : '$totalCount 张照片',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: AppColors.inkMuted),
                              ),
                            ],
                          ),
                        ),
                  actions: selection.isSelecting
                      ? [
                          BlocBuilder<GalleryCubit, GalleryState>(
                            builder: (context, state) {
                              final all = state.items.isNotEmpty && state.items.every((p) => selection.ids.contains(p.id));
                              return TextButton(
                                style: TextButton.styleFrom(foregroundColor: Colors.black),
                                onPressed: selection.submitting
                                    ? null
                                    : () {
                                        if (all) {
                                          context.read<SelectionCubit>().startSelecting();
                                        } else {
                                          context.read<SelectionCubit>().selectVisible(state.items.map((p) => p.id));
                                        }
                                      },
                                child: Text(
                                  all
                                      ? '清空'
                                      : state.hasMore
                                      ? '选已加载'
                                      : '全选',
                                ),
                              );
                            },
                          ),
                        ]
                      : [
                          if (rootMode)
                            BlocBuilder<GalleryCubit, GalleryState>(
                              builder: (context, state) => BlocBuilder<DeviceSessionCubit, DeviceSessionState>(
                                bloc: BirdCompanionScope.of(context).deviceSessionCubit,
                                builder: (context, session) => _AlbumCopyAction(
                                  state: state,
                                  offline: !session.isConnected,
                                  compact: _compactAlbumToolbar(context),
                                  onCopy: () => _openCurrentBatchCopy(context),
                                ),
                              ),
                            ),
                          if (rootMode) const AlbumHistoryAppBarAction(),
                          const SizedBox(width: 8),
                        ],
                ),
              ),
            ),
            // Reserve the panel's actual height so the last photo can always
            // scroll fully into view, including with large text and safe insets.
            bottomNavigationBar: _SelectionActionPanel(batchId: batchId),
            body: BlocBuilder<GalleryCubit, GalleryState>(
              builder: (context, state) {
                if (state.loading && state.items.isEmpty && !state.filtering) {
                  return const Center(child: CircularProgressIndicator(semanticsLabel: '正在读取照片列表'));
                }
                if (!rootMode && !state.query.multiBirdOnly && state.error != null && state.items.isEmpty) {
                  final message = UserMessageMapper.fromError(state.error!);
                  return NaturalBackdrop(
                    child: Center(
                      child: SingleChildScrollView(
                        child: ErrorNotice(
                          title: '暂时无法加载照片',
                          message: message.message,
                          onRetry: () => context.read<GalleryCubit>().refresh(force: true),
                        ),
                      ),
                    ),
                  );
                }
                final visit = context.findAncestorStateOfType<_AlbumVisitState>()!;
                final columns = context.read<GalleryCubit>().albumColumns;
                final cover = rootMode && selectionIsEmpty && state.items.isNotEmpty && state.query.activeLabels.isEmpty && state.query.sort == 'captured_at_desc';
                final photos = cover ? state.items.skip(1).toList(growable: false) : state.items;
                return NaturalBackdrop(
                  child: Stack(
                    children: [
                      RefreshIndicator(
                        onRefresh: () => context.read<GalleryCubit>().refresh(force: true),
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            final prefetchDistance = MediaQuery.sizeOf(context).height * .75;
                            if (notification.metrics.axis == Axis.vertical && state.error == null && notification.metrics.extentAfter < prefetchDistance) {
                              context.read<GalleryCubit>().loadMore();
                            }
                            return false;
                          },
                          child: CustomScrollView(
                            controller: visit.scroll,
                            key: PageStorageKey<String>(state.query.multiBirdOnly ? 'photo-gallery-scroll-${BirdCompanionScope.of(context).deviceSessionCubit.state.device?.id}-$batchId-multibird' : 'photo-gallery-scroll-$batchId'),
                            scrollCacheExtent: const ScrollCacheExtent.viewport(.75),
                            physics: const AlwaysScrollableScrollPhysics(),
                            slivers: [
                              SliverToBoxAdapter(
                                child: !selectionIsEmpty
                                    ? const Padding(
                                        padding: EdgeInsets.fromLTRB(14, 8, 14, 12),
                                        child: Text('编号表示本次选择，鸟名旁显示挑片标记。', style: TextStyle(color: AppColors.inkMuted)),
                                      )
                                    : _GalleryHeader(
                                        onMore: () => _more(context),
                                        onGroups: () => _openGroups(context),
                                        onCopy: () => rootMode ? _openCurrentBatchCopy(context) : _openFilteredCopy(context),
                                        cover: cover ? _tile(context, state, 0, cover: true) : null,
                                        state: state,
                                        rootMode: rootMode,
                                        batchId: batchId,
                                        batchName: batchName,
                                        createdAt: createdAt,
                                        totalCount: totalCount,
                                        reviewContext: _reviewContext,
                                      ),
                              ),
                              if (selectionIsEmpty && state.query.activeLabels.isNotEmpty)
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: rootMode ? const EdgeInsets.fromLTRB(12, 0, 12, 4) : const EdgeInsets.fromLTRB(24, 0, 24, 8),
                                    child: ActiveFilterSummary(
                                      compact: rootMode,
                                      labels: state.query.activeLabels,
                                      onClear: () => context.read<GalleryCubit>().refresh(
                                        query: PhotoQuery(sort: state.query.sort),
                                      ),
                                    ),
                                  ),
                                ),
                              SliverToBoxAdapter(
                                child: GalleryBirdSummaryNotice(state: state, onRetry: () => context.read<GalleryCubit>().refresh(force: true)),
                              ),
                              if (state.items.isEmpty)
                                SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: _emptyContent(context, state),
                                )
                              else
                                SliverPadding(
                                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                                  sliver: PhotoMasonryGrid(
                                    key: visit.gridKey,
                                    photos: photos,
                                    crossAxisCount: columns,
                                    spacing: columns == 2 ? 10 : 6,
                                    itemAspectRatio: state.query.search?.isNotEmpty == true
                                        ? .80
                                        : MediaQuery.textScalerOf(context).scale(16) > 22
                                        ? .78
                                        : columns == 2
                                        ? .94
                                        : .86,
                                    itemBuilder: (context, photo, index) => _tile(context, state, index + (cover ? 1 : 0)),
                                  ),
                                ),
                              if (state.items.isNotEmpty && !state.filtering && (state.loading || state.hasMore || (state.resultComplete && state.error != null)))
                                SliverToBoxAdapter(
                                  child: SizedBox(
                                    height: state.error == null ? 52 : 68,
                                    child: Center(
                                      child: state.loading
                                          ? const SizedBox.square(
                                              dimension: 22,
                                              child: CircularProgressIndicator(strokeWidth: 2.4),
                                            )
                                          : state.error != null
                                          ? OutlinedButton.icon(
                                              onPressed: () => context.read<GalleryCubit>().loadMore(),
                                              icon: const Icon(
                                                Icons.refresh_rounded,
                                              ),
                                              label: const Text(
                                                '加载更多失败，点击重试',
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (state.filtering && rootMode && (state.liveCategory || state.items.isNotEmpty))
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: _SlowFilterCancel(onCancel: context.read<GalleryCubit>().cancelFiltering),
                        ),
                      if (state.filtering && !rootMode)
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: _FilterScanProgress(
                            scannedCount: state.scannedCount,
                            matchedCount: state.matchedCount,
                            onCancel: context.read<GalleryCubit>().cancelFiltering,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );

  Widget _emptyContent(BuildContext context, GalleryState state) {
    final gallery = context.read<GalleryCubit>();
    if (state.query.multiBirdOnly) {
      final error = state.error;
      final unsupported = error is MultibirdGalleryUnavailable && error.message.contains('不支持') || error is ApiException && (error.statusCode == 404 || error.statusCode == 501);
      final message = unsupported
          ? '当前盒子暂不支持多鸟分类'
          : error is MultibirdGalleryUnavailable
          ? error.message
          : error != null
          ? UserMessageMapper.fromError(error).message
          : state.filtering
          ? '正在整个项目查找多鸟照片，已检查 ${state.scannedCount} 张'
          : state.fromCache
          ? '已缓存范围内暂无符合条件的多鸟照片，连接原盒子后可查找整个项目'
          : !state.resultComplete
          ? '尚未完成整个项目的多鸟查找，请重试'
          : '当前筛选下暂无已识别为多鸟的照片${(state.unknownBirdCount ?? 0) > 0 ? '，另有 ${state.unknownBirdCount} 张尚无完整识别结果' : ''}';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.photo_library_outlined, size: 48),
              const SizedBox(height: 12),
              Text(message, key: const ValueKey('multibird-gallery-empty'), textAlign: TextAlign.center),
              if (unsupported)
                TextButton(
                  onPressed: () => gallery.refresh(query: PhotoQuery(sort: state.query.sort)),
                  child: const Text('查看全部照片'),
                )
              else if (!state.loading)
                TextButton(onPressed: () => gallery.refresh(force: true), child: const Text('重新查找')),
              if (state.query.activeLabels.length > 1)
                TextButton(
                  onPressed: () => gallery.refresh(query: PhotoQuery(multiBirdOnly: true, sort: state.query.sort)),
                  child: const Text('清除附加筛选'),
                ),
            ],
          ),
        ),
      );
    }
    void reset() => unawaited(gallery.refresh(query: const PhotoQuery()));
    final empty = _GalleryEmptyState(
      filtering: state.filtering,
      waitingForFirstPage: state.scannedCount == 0,
      incomplete: !state.resultComplete,
      fromCache: state.fromCache,
      onReset: reset,
      onRetry: rootMode && !state.resultComplete ? gallery.refresh : null,
    );
    if (!rootMode) return empty;
    if (state.filtering && !state.liveCategory) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _FilterScanProgress(
            compact: true,
            scannedCount: state.scannedCount,
            matchedCount: state.matchedCount,
            onCancel: gallery.cancelFiltering,
          ),
        ),
      );
    }
    return BlocBuilder<DeviceSessionCubit, DeviceSessionState>(
      bloc: BirdCompanionScope.of(context).deviceSessionCubit,
      builder: (context, session) {
        if (!session.isConnected) {
          return AlbumOfflineEmptyState(
            reconnecting: session.isVerifying,
            onReconnect: () => openReconnectConnection(context),
            onClearFilters: state.query.activeLabels.isNotEmpty ? reset : null,
          );
        }
        final error = state.error;
        if (error == null && state.liveCategory && (state.filtering || state.resultComplete || state.refreshPending)) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '正在识别，符合条件的照片会自动出现',
                key: ValueKey('gallery-waiting-recognition'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, color: AppColors.ink),
              ),
            ),
          );
        }
        if (error == null) return empty;
        return Center(
          child: ErrorNotice(
            title: '暂时无法加载照片',
            message: UserMessageMapper.fromError(error).message,
            onRetry: () => gallery.refresh(force: true),
          ),
        );
      },
    );
  }
}

class _SelectablePhotoTile extends StatelessWidget {
  const _SelectablePhotoTile({
    required this.photo,
    required this.onTap,
    required this.onLongPress,
    required this.compact,
    required this.cover,
    this.search,
    required this.showRatingOverlay,
    this.onFirstThumbnail,
    this.birdSummary,
    this.birdSummaryFromCache = false,
  });

  final PhotoSummary photo;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool compact, cover;
  final String? search;
  final bool showRatingOverlay;
  final VoidCallback? onFirstThumbnail;
  final MultiBirdSummary? birdSummary;
  final bool birdSummaryFromCache;

  @override
  Widget build(BuildContext context) {
    final dependencies = BirdCompanionScope.of(context);
    final session = dependencies.deviceSessionCubit.state;
    return BlocSelector<SelectionCubit, SelectionState, ({bool selected, bool failed, bool selecting, int? ordinal})>(
      selector: (state) => (
        selected: state.ids.contains(photo.id),
        selecting: state.isSelecting,
        ordinal: state.ids.contains(photo.id) ? state.ids.takeWhile((id) => id != photo.id).length + 1 : null,
        failed: state.failed.containsKey(photo.id),
      ),
      builder: (_, selection) => PhotoTile(
        key: ValueKey(photo.id),
        photo: photo,
        compact: compact,
        showRatingOverlay: showRatingOverlay,
        birdSummary: birdSummary,
        birdSummaryFromCache: birdSummaryFromCache,
        selected: selection.selected,
        selecting: selection.selecting,
        ordinal: selection.ordinal,
        album: true,
        cover: cover,
        search: search,
        operationFailed: selection.failed,
        deviceNamespace: session.device?.id,
        mediaAssetLoader: dependencies.mediaAssetService,
        mediaAssetCoordinator: dependencies.mediaAssetCoordinator,
        allowNetworkFallback: session.isConnected,
        onFirstThumbnail: onFirstThumbnail,
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

class _SelectionActionPanel extends StatefulWidget {
  const _SelectionActionPanel({required this.batchId});

  final String batchId;

  @override
  State<_SelectionActionPanel> createState() => _SelectionActionPanelState();
}

class _SelectionActionPanelState extends State<_SelectionActionPanel> {
  var _creatingSelection = false;

  @override
  Widget build(BuildContext context) => BlocBuilder<SelectionCubit, SelectionState>(
    builder: (context, selection) {
      if (!selection.isSelecting) return const SizedBox.shrink();
      final ids = selection.ids.toList(growable: false);
      return SelectionActionBar(
        count: ids.length,
        busy: selection.submitting || _creatingSelection,
        failedCount: selection.failed.length,
        onClear: () => context.read<SelectionCubit>().clear(),
        onAddTags: () => _showTagDialog(context, widget.batchId, ids, remove: false),
        onRemoveTags: () => _showTagDialog(context, widget.batchId, ids, remove: true),
        onAction: (action) => _requestBatchAction(context, widget.batchId, ids, action),
        onCopy: () => _copySelected(context, ids),
      );
    },
  );

  /// 创建不可变选择快照（§13.3）后进入复制配置页，范围固定「已选择 N 张」。
  Future<void> _copySelected(BuildContext context, List<String> ids) async {
    if (_creatingSelection) return;
    setState(() => _creatingSelection = true);
    try {
      final dependencies = BirdCompanionScope.of(context);
      // §13.3 client_revision：客户端对所选照片的视图修订号，取选中照片的
      // 最大 version，帮助后端识别过期选择；照片缺少版本信息时退回 0。
      final galleryState = context.read<GalleryCubit>().state;
      final selectedPhotos = galleryState.items.where((photo) => ids.contains(photo.id)).toList(growable: false);
      final clientRevision = selectedPhotos.fold(
        0,
        (max, photo) => photo.version != null && photo.version! > max ? photo.version! : max,
      );
      final deviceId = dependencies.deviceSessionCubit.state.device?.id;
      final selectedAssetIds = selectedPhotos.map((photo) => photo.assetId ?? photo.id).toSet().toList(growable: false);
      late final CopySelectionSnapshot snapshot;
      if (galleryState.query.multiBirdOnly) {
        final repository = dependencies.copyRepository;
        final version = galleryState.projectVersion;
        if (repository is! PhotoCopySelectionRepository || version == null || selectedPhotos.length != ids.length) throw StateError('所选多鸟照片范围或复制能力不完整，请刷新');
        snapshot = await (repository as PhotoCopySelectionRepository).createPhotoSelection(
          widget.batchId,
          selectedPhotos,
          projectVersion: version,
          isCurrent: () =>
              mounted &&
              dependencies.deviceSessionCubit.state.isConnected &&
              dependencies.deviceSessionCubit.state.device?.id == deviceId &&
              context.read<GalleryCubit>().state.projectVersion == version &&
              context.read<GalleryCubit>().state.query.multiBirdOnly,
        );
      } else {
        snapshot = await dependencies.copyRepository.createSelection(widget.batchId, selectedAssetIds, clientRevision: clientRevision);
      }
      final discardedCount = galleryState.items
          .where(
            (photo) => ids.contains(photo.id) && KeepStateWireValue.fromWire(photo.keepState) == KeepState.discard,
          )
          .length;
      if (!mounted) return;
      await guardBirdNavigation(
        context,
        () => Navigator.of(context).pushNamed<void>(
          BirdRoutes.copyConfirmation,
          arguments: CopyConfirmationArgs(
            widget.batchId,
            scope: 'selected_assets',
            selectionId: snapshot.selectionId,
            selectionPhotoCount: snapshot.assetCount,
            selectionDiscardedCount: galleryState.query.multiBirdOnly ? null : discardedCount,
            sourceDeviceId: deviceId,
            filter: galleryState.query.multiBirdOnly ? null : galleryState.query.toCopyFilterV1(),
          ),
        ),
      );
      if (!mounted) return;
      // Back/cancel returns to this route so the user can adjust the selection.
      // A submitted copy replaces the configuration route with progress.
      final currentDevice = dependencies.deviceSessionCubit.state.device?.id;
      if (ModalRoute.isCurrentOf(context) != true || currentDevice != deviceId) {
        context.read<SelectionCubit>().clear();
      }
    } catch (error) {
      if (!mounted) return;
      final message = UserMessageMapper.fromError(error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${message.title}：${message.message}')),
      );
    } finally {
      if (mounted) setState(() => _creatingSelection = false);
    }
  }
}

class _GalleryHeader extends StatelessWidget {
  final Widget? cover;
  final VoidCallback onCopy, onGroups, onMore;
  const _GalleryHeader({
    required this.cover,
    required this.onCopy,
    required this.onGroups,
    required this.onMore,
    required this.state,
    required this.rootMode,
    required this.batchId,
    this.batchName,
    this.createdAt,
    this.totalCount,
    required this.reviewContext,
  });
  final GalleryState state;
  final bool rootMode;
  final String batchId;
  final String? batchName;
  final DateTime? createdAt;
  final int? totalCount;
  final ReviewContext reviewContext;

  @override
  Widget build(BuildContext context) => BlocBuilder<DeviceSessionCubit, DeviceSessionState>(
    bloc: BirdCompanionScope.of(context).deviceSessionCubit,
    builder: (context, session) {
      final offline = !session.isConnected;
      return Padding(
        padding: EdgeInsets.fromLTRB(12, 8, 12, rootMode ? 4 : 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (rootMode && !offline) _AlbumDeviceWarning(session: session),
            if (state.conflictOperationCount > 0 || state.pendingOperationCount > 0 && (!rootMode || !offline || state.items.isEmpty)) ...[
              _PendingSyncNotice(
                compact: rootMode,
                pendingCount: state.pendingOperationCount,
                conflictCount: state.conflictOperationCount,
                onOpenConflict: state.conflictOperationCount == 0
                    ? null
                    : () => _openConflictPhoto(
                        context,
                        state.firstConflictFileId,
                      ),
              ),
              SizedBox(height: rootMode ? 4 : 12),
            ],
            if (!rootMode && !state.filtering && !state.refreshPending && !state.resultComplete && !state.fromCache && state.items.isNotEmpty)
              TextButton(
                onPressed: () => context.read<GalleryCubit>().refresh(force: true),
                child: const Text('筛选未完成，点击重新筛选'),
              ),
            if (!rootMode && state.fromCache)
              GalleryCandidateNotice(
                loadedCount: state.items.length,
                totalCount: totalCount,
                resultComplete: state.resultComplete,
                offline: offline,
                onReconnect: () => openReconnectConnection(context),
                onRefresh: () => context.read<GalleryCubit>().refresh(query: state.query, force: true),
              ),
            _GalleryCountsNotice(state: state, offline: offline),
            if (state.query.multiBirdOnly && state.items.isNotEmpty && (state.loading || state.fromCache || !state.resultComplete && !state.refreshPending || state.multiBirdMessage != null || (state.unknownBirdCount ?? 0) > 0))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  state.loading
                      ? '正在整个项目查找多鸟照片，已检查 ${state.scannedCount} 张'
                      : state.fromCache
                      ? '仅显示已缓存范围内的多鸟照片，连接原盒子后可查找整个项目'
                      : !state.resultComplete && !state.refreshPending
                      ? '查找尚未完成，已找到 ${state.items.length} 张；当前数量不代表项目总数'
                      : state.multiBirdMessage ?? '当前筛选 ${state.matchedCount} 张多鸟照片${(state.unknownBirdCount ?? 0) > 0 ? ' · ${state.unknownBirdCount} 张尚无完整识别结果' : ''}',
                  key: const ValueKey('multibird-gallery-status'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            _AlbumBatchHeading(
              batchId: batchId,
              batchName: batchName,
              createdAt: createdAt,
              action: rootMode ? null : _AlbumCopyAction(state: state, offline: offline, onCopy: onCopy),
            ),
            if (rootMode && state.items.isNotEmpty && (offline || !state.loading && !state.filtering && !state.refreshPending && (!state.resultComplete || state.cacheScope == PhotoCacheScope.partial)))
              GalleryCandidateNotice(
                album: true,
                loadedCount: state.items.length,
                resultComplete: state.resultComplete && state.cacheScope != PhotoCacheScope.partial && (!offline || !state.hasMore),
                fromCache: state.fromCache || state.cacheScope != PhotoCacheScope.none,
                offline: offline,
                reconnecting: session.isVerifying,
                pendingSyncCount: offline && state.conflictOperationCount == 0 ? state.pendingOperationCount : 0,
                onReconnect: () => openReconnectConnection(context),
                onRefresh: () => context.read<GalleryCubit>().refresh(query: state.query, force: true),
              ),
            if (cover != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SizedBox(height: (MediaQuery.sizeOf(context).width * .46).clamp(158.0, 235.0), width: double.infinity, child: cover),
              ),
            _AlbumControls(state: state, onGroups: onGroups, onMore: onMore),
          ],
        ),
      );
    },
  );

  void _openConflictPhoto(BuildContext context, String? fileId) {
    final dependencies = BirdCompanionScope.of(context);
    final deviceId = dependencies.deviceSessionCubit.state.device?.id;
    final batchConflict = dependencies.pendingOperationStore.readAll().any(
      (operation) => operation.deviceId == deviceId && operation.projectId == reviewContext.batchId && operation.type == PendingOperationType.batchReview && operation.status == PendingOperationStatus.conflict,
    );
    if (batchConflict) {
      unawaited(guardBirdNavigation(context, () => Navigator.of(context).pushNamed(BirdRoutes.diagnostics)));
      return;
    }
    if (fileId == null) return;
    final photoIds = state.items.map((item) => item.id).toList(growable: true);
    if (!photoIds.contains(fileId)) photoIds.insert(0, fileId);
    final photoContext = reviewContext.openPhotos(
      photoIds,
      initialIndex: photoIds.indexOf(fileId),
    );
    guardBirdNavigation(
      context,
      () => Navigator.of(context).pushNamed(
        BirdRoutes.photoDetail,
        arguments: PhotoDetailArgs.fromReview(
          photoContext,
          fileId: fileId,
          totalCount: photoIds.length,
        ),
      ),
    );
  }
}

DeviceStatus? _currentAlbumDeviceStatus(DeviceSessionState session, DeviceStatusState state) {
  final status = state.status;
  final device = session.device;
  if (!session.isConnected || state.phase != DeviceStatusPhase.ready || status == null || device == null) return null;
  return status.connection.id == device.id && status.connection.baseUri == device.baseUri ? status : null;
}

class _AlbumStatusAction extends StatelessWidget {
  const _AlbumStatusAction({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sessionCubit = BirdCompanionScope.of(context).deviceSessionCubit;
    return BlocBuilder<DeviceSessionCubit, DeviceSessionState>(
      bloc: sessionCubit,
      builder: (context, session) {
        final state = context.watch<DeviceStatusCubit>().state;
        final status = _currentAlbumDeviceStatus(session, state);
        final reading = state.phase == DeviceStatusPhase.loading;
        final battery = status?.batteryPercent;
        final label = switch (session.phase) {
          DeviceSessionPhase.connecting => '连接中',
          DeviceSessionPhase.reconnecting => '重连中',
          DeviceSessionPhase.incompatible => '版本不兼容',
          _ => '未连接',
        };
        final description = !session.isConnected
            ? '盒子$label'
            : reading
            ? '盒子已连接，正在读取状态'
            : battery == null
            ? '盒子已连接，电量未知'
            : '盒子已连接，电量 $battery%';
        final VoidCallback? tap = !session.isConnected
            ? session.isVerifying
                  ? null
                  : () => openReconnectConnection(context)
            : reading
            ? null
            : status == null
            ? context.read<DeviceStatusCubit>().load
            : () => _openStatus(context, status, session, sessionCubit);
        return Semantics(
          key: const ValueKey('album-device-status'),
          button: true,
          hint: description,
          child: Tooltip(
            message: description,
            child: InkWell(
              onTap: tap,
              child: SizedBox(
                height: AppSpacing.minimumTouchTarget,
                child: Row(
                  children: [
                    Flexible(child: child),
                    const SizedBox(width: 4),
                    const Icon(Icons.expand_more_rounded, size: 20, color: AppColors.inkMuted),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _openStatus(BuildContext context, DeviceStatus status, DeviceSessionState session, DeviceSessionCubit sessionCubit) {
    final navigator = Navigator.of(context);
    final navigation = BirdShellNavigation.maybeOf(context);
    unawaited(
      showDeviceStatusSheet(
        context,
        status: status,
        session: session,
        sessionCubit: sessionCubit,
        onReconnect: () {
          navigator.pop();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) openReconnectConnection(context);
          });
        },
        onOpenDetails: () {
          navigator.pop();
          if (navigation != null) {
            navigation.openTabRoute(2, BirdRoutes.settingsDeviceDetails);
          } else {
            unawaited(navigator.pushNamed<void>(BirdRoutes.settingsDeviceDetails));
          }
        },
        onOpenTask: status.currentJob == null || navigation == null
            ? null
            : () {
                navigator.pop();
                navigation.selectTab(1);
              },
      ),
    );
  }
}

class _AlbumDeviceWarning extends StatelessWidget {
  const _AlbumDeviceWarning({required this.session});

  final DeviceSessionState session;

  @override
  Widget build(BuildContext context) {
    final status = _currentAlbumDeviceStatus(session, context.watch<DeviceStatusCubit>().state);
    if (status == null) return const SizedBox.shrink();
    final absent = !status.card.inserted && (status.temperatureCelsius ?? 0) < 70;
    final message = status.hasError && status.card.inserted
        ? '设备发生异常，请检查后重试'
        : (status.temperatureCelsius ?? 0) >= 70
        ? '设备温度偏高，请暂停处理并检查散热'
        : !status.card.inserted || !status.card.readable || status.card.errorCode != null
        ? !status.card.inserted
              ? '未插入相机卡'
              : '存储卡不可用，请检查后重试'
        : null;
    if (message == null) return const SizedBox.shrink();
    if (absent) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Text('未插入相机卡，仍可查看拍摄记录', style: TextStyle(color: AppColors.inkMuted)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.dangerSoft,
          borderRadius: BorderRadius.circular(AppSpacing.radiusCompact),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.danger),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlbumBatchHeading extends StatelessWidget {
  final Widget? action;
  const _AlbumBatchHeading({
    required this.action,
    required this.batchId,
    this.batchName,
    this.createdAt,
  });

  final String batchId;
  final String? batchName;
  final DateTime? createdAt;

  @override
  Widget build(BuildContext context) {
    final heading = Text(
      _displayName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.black, fontSize: 17),
    );
    if (action == null) return _AlbumStatusAction(child: heading);
    return Row(
      children: [
        Expanded(child: heading),
        const SizedBox(width: 8),
        Flexible(child: action!),
      ],
    );
  }

  String get _displayName {
    final name = batchName?.trim().isNotEmpty == true ? batchName!.trim() : '拍摄记录';
    final date = createdAt?.toLocal();
    if (date != null && date.year >= 2000) {
      final cleanName = name.replaceFirst(RegExp(r'^\d{4}[./-]\d{2}[./-]\d{2}\s*'), '');
      return '$cleanName · ${date.month}月${date.day}日';
    }
    if (date == null || date.year < 2000 || name.contains('${date.year}')) return name;
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}.${two(date.month)}.${two(date.day)} $name';
  }
}

class _PendingSyncNotice extends StatelessWidget {
  const _PendingSyncNotice({
    required this.pendingCount,
    required this.conflictCount,
    this.onOpenConflict,
    this.compact = false,
  });

  final int pendingCount;
  final int conflictCount;
  final VoidCallback? onOpenConflict;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final hasConflict = conflictCount > 0;
    final text = compact
        ? hasConflict
              ? '$conflictCount 项照片修改冲突'
              : '$pendingCount 项照片修改待同步'
        : hasConflict
        ? '有 $conflictCount 条照片修改与盒子版本冲突，需在照片详情中处理。'
        : '有 $pendingCount 条照片修改保存在手机上，重连后只会同步到当前设备。';
    return Container(
      width: double.infinity,
      padding: compact ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4) : const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: hasConflict ? AppColors.dangerSoft : AppColors.amberLight,
        border: Border.all(color: (hasConflict ? AppColors.danger : AppColors.pending).withValues(alpha: .3)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Icon(hasConflict ? Icons.warning_amber_rounded : Icons.cloud_upload_outlined, color: hasConflict ? AppColors.danger : AppColors.pending),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: hasConflict ? AppColors.danger : AppColors.ink)),
          ),
          if (hasConflict && onOpenConflict != null)
            IconButton(
              key: const Key('gallery-conflict-open-button'),
              tooltip: '处理冲突照片',
              onPressed: onOpenConflict,
              icon: const Icon(Icons.chevron_right_rounded),
              color: AppColors.danger,
            ),
        ],
      ),
    );
  }
}

class _GalleryCountsNotice extends StatelessWidget {
  const _GalleryCountsNotice({required this.state, required this.offline});
  final GalleryState state;
  final bool offline;
  @override
  Widget build(BuildContext context) {
    // Keep routine online count updates in the album summary so the grid stays in place.
    if (!offline && state.error == null && (state.loading || state.filtering || !state.countsFromLocalCache && state.countsStatus != GalleryCountsStatus.unread)) return const SizedBox.shrink();
    if (state.countsFromLocalCache) {
      return Text(state.pendingOperationCount > 0 ? '手机缓存内统计（含待同步修改）' : '手机缓存内统计', style: const TextStyle(fontSize: 12, color: AppColors.inkMuted));
    }
    final time = state.countsUpdatedAt?.toLocal();
    final stamp = time == null ? '时间未记录' : '${time.month}/${time.day} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (state.countsStatus == GalleryCountsStatus.unread) const Text('统计暂不可用', style: TextStyle(fontSize: 12, color: AppColors.inkMuted)),
        if ((offline || state.countsStatus == GalleryCountsStatus.stale) && state.pendingCount != null) Text('上次统计：$stamp${offline ? ' · 当前离线' : ' · 待更新'}', style: const TextStyle(fontSize: 12, color: AppColors.inkMuted)),
      ],
    );
  }
}

Future<void> _showGallerySearch(BuildContext context) async {
  final cubit = context.read<GalleryCubit>();
  final value = await guardBirdNavigation(
    context,
    () => showDialog<String>(
      context: context,
      builder: (_) => GallerySearchDialog(initialValue: cubit.state.query.search ?? ''),
    ),
  );
  if (value == null || !context.mounted) return;
  await cubit.refresh(query: cubit.state.query.copyWith(search: value, clearCursor: true));
}

class _GalleryEmptyState extends StatelessWidget {
  const _GalleryEmptyState({
    required this.onReset,
    required this.filtering,
    required this.waitingForFirstPage,
    required this.incomplete,
    required this.fromCache,
    this.onRetry,
  });
  final VoidCallback onReset;
  final bool filtering;
  final bool waitingForFirstPage;
  final bool incomplete;
  final bool fromCache;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(filtering ? Icons.manage_search_rounded : Icons.photo_library_outlined, size: 52),
        const SizedBox(height: 12),
        Text(
          filtering
              ? waitingForFirstPage
                    ? '正在读取照片列表…'
                    : '正在筛选照片…'
              : incomplete
              ? fromCache
                    ? '已缓存照片中没有符合条件的结果'
                    : '筛选未完成'
              : '没有符合条件的照片',
        ),
        const SizedBox(height: 8),
        if (!filtering)
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (onRetry != null) OutlinedButton(onPressed: onRetry, child: Text(fromCache ? '刷新' : '重新筛选')),
              OutlinedButton(onPressed: onReset, child: const Text('清除筛选')),
            ],
          ),
      ],
    ),
  );
}

// Only a user-initiated query sets filtering. Don't flash progress for a
// quick category change, but allow a genuinely slow request to be stopped.
class _SlowFilterCancel extends StatefulWidget {
  const _SlowFilterCancel({required this.onCancel});
  final VoidCallback onCancel;
  @override
  State<_SlowFilterCancel> createState() => _SlowFilterCancelState();
}

class _SlowFilterCancelState extends State<_SlowFilterCancel> {
  late final Timer _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1200), () => setState(() => _visible = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _visible
      ? Center(
          child: FilledButton.tonal(onPressed: widget.onCancel, child: const Text('取消筛选')),
        )
      : const SizedBox.shrink();
}

class _FilterScanProgress extends StatelessWidget {
  const _FilterScanProgress({
    required this.scannedCount,
    required this.matchedCount,
    required this.onCancel,
    this.compact = false,
  });

  final int scannedCount;
  final int matchedCount;
  final VoidCallback onCancel;
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
    decoration: BoxDecoration(
      color: AppColors.brandSoft,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.brand.withValues(alpha: .22)),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                scannedCount == 0 ? '正在读取照片列表…' : '已扫描 $scannedCount 张 · 当前命中 $matchedCount 张',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(onPressed: onCancel, child: const Text('取消')),
          ],
        ),
        if (!compact) ...[
          const SizedBox(height: 6),
          const LinearProgressIndicator(minHeight: 3),
        ],
      ],
    ),
  );
}

Future<void> _batchAction(BuildContext context, String batchId, List<String> ids, String action) async {
  final selection = context.read<SelectionCubit>();
  final gallery = context.read<GalleryCubit>();
  final dependencies = BirdCompanionScope.of(context);
  final deviceId = dependencies.deviceSessionCubit.state.device?.id.trim();
  if (selection.state.submitting) return;
  final previousById = {
    for (final photo in gallery.state.items.where((photo) => ids.contains(photo.id))) photo.id: KeepStateWireValue.fromWire(photo.keepState),
  };
  selection.begin();
  final outcome = await _batchOperationByPhotoVersion(
    context,
    batchId,
    ids,
    action,
  );
  selection.complete(succeededIds: outcome.succeededIds, failed: outcome.failed);
  final keepState = _keepStateForOperation(action);
  final transitions = keepState == null
      ? const <ReviewStateTransition>[]
      : [
          for (final id in outcome.succeededIds)
            ReviewStateTransition(
              fileId: id,
              before: previousById[id] ?? KeepState.pending,
              after: keepState,
            ),
        ];
  if (!gallery.isClosed && transitions.isNotEmpty) {
    gallery.applyReviewTransitions(transitions);
  }
  _publishBatchReviewChange(
    dependencies.dataChangeBus,
    deviceId: deviceId,
    projectId: batchId,
    transitions: transitions,
    queued: outcome.queued,
  );
  if (!outcome.queued) {
    final grouped = <KeepState, List<String>>{};
    for (final id in outcome.succeededIds) {
      final previous = previousById[id] ?? KeepState.pending;
      grouped.putIfAbsent(previous, () => []).add(id);
    }
    selection.setUndoActions([
      for (final entry in grouped.entries)
        BatchUndoAction(
          operation: entry.key.wireValue,
          ids: entry.value,
          transitionFromOperation: keepState?.wireValue,
        ),
    ]);
  }
  if (!gallery.isClosed) await gallery.refresh();
  if (!context.mounted) return;
  if (outcome.conflict) {
    BirdFeedback.error(context, '批次已有其他修改，未覆盖失败项；请先处理同步冲突，再重新确认');
  } else if (outcome.errorCode == 'PROJECT_VERSION_UNAVAILABLE') {
    BirdFeedback.error(context, '无法核实批次最新状态，修改未提交；请连接盒子刷新后再试');
  } else if (outcome.queued) {
    BirdFeedback.queued(context, '修改已保存在手机上，重新连接后会自动更新');
  } else if (outcome.succeededIds.isEmpty) {
    BirdFeedback.error(context, '${outcome.failed.length} 张照片操作失败，请重试');
  } else if (outcome.failed.isNotEmpty) {
    BirdFeedback.error(
      context,
      '已更新 ${outcome.succeededIds.length} 张，${outcome.failed.length} 张失败',
    );
  } else {
    BirdFeedback.undo(
      context,
      '已更新 ${outcome.succeededIds.length} 张照片',
      onUndo: () => _undoBatch(context, batchId),
    );
  }
}

Future<void> _requestBatchAction(
  BuildContext context,
  String batchId,
  List<String> ids,
  String action,
) async {
  if (action == 'discard') {
    final approved = await guardBirdNavigation(
      context,
      () => showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.remove_circle_outline, color: AppColors.inkMuted),
          title: Text('将 ${ids.length} 张标为「不选」？'),
          content: Text(['不会删除原片。标记会影响后续筛选和复制范围。', context.read<GalleryCubit>().state.items.where((p) => ids.contains(p.id)).take(3).map((p) => p.filename).join('、')].join('\n\n')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('取消')),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              child: const Text('确认标记'),
            ),
          ],
        ),
      ),
    );
    if (approved != true || !context.mounted) return;
  }
  await _batchAction(context, batchId, ids, action);
}

Future<void> _showTagDialog(BuildContext context, String batchId, List<String> ids, {required bool remove}) async {
  final dependencies = BirdCompanionScope.of(context);

  Future<List<PhotoSummary>> loadPhotos() async {
    final photos = <PhotoSummary>[];
    for (var start = 0; start < ids.length; start += 6) {
      final chunk = ids.skip(start).take(6);
      final details = await Future.wait(chunk.map(dependencies.reviewRepository.detail));
      for (final detail in details) {
        photos.add(
          PhotoSummary.fromJson({
            ...detail.photo.summary.toJson(),
            'user_tags': detail.userTags,
            'version': detail.decision?.version ?? detail.photo.summary.version,
          }),
        );
      }
    }
    return photos;
  }

  final change = await guardBirdNavigation(
    context,
    () => showDialog<BatchTagChange>(
      context: context,
      builder: (_) => remove ? BatchRemoveTagsDialog(loadPhotos: loadPhotos) : BatchAddTagsDialog(loadPhotos: loadPhotos),
    ),
  );
  if (change == null || change.groups.isEmpty || !context.mounted) return;
  final selection = context.read<SelectionCubit>();
  if (selection.state.submitting) return;
  selection.begin();

  final coordinator = PhotoVersionBatchCoordinator(dependencies.photoRepository, dependencies.reviewRepository);
  final operation = remove ? 'remove_tags' : 'add_tags';
  final succeeded = <String>[];
  final failed = <String, String>{};
  var queued = false;
  var projectConflict = false, versionUnavailable = false;
  final undoActions = <BatchUndoAction>[];
  for (final group in change.groups) {
    if (projectConflict || versionUnavailable) {
      failed.addAll({for (final id in group.ids) id: '批次状态需要核对，此项尚未提交'});
      continue;
    }
    final result = await coordinator.apply(
      projectId: batchId,
      fileIds: group.ids,
      currentPhotos: group.photos,
      operation: operation,
      value: group.tags,
      // Business tag groups keep exact undo data; CAS is always project scoped.
    );
    succeeded.addAll(result.succeededIds);
    failed.addAll(result.failed);
    queued = queued || result.queued;
    projectConflict = projectConflict || result.conflict;
    versionUnavailable = versionUnavailable || result.errorCode == 'PROJECT_VERSION_UNAVAILABLE';
    if (result.succeededIds.isNotEmpty) {
      undoActions.add(BatchUndoAction(operation: remove ? 'add_tags' : 'remove_tags', ids: result.succeededIds, value: group.tags));
    }
  }

  if (selection.isClosed) return;
  selection.complete(succeededIds: succeeded, failed: failed);
  if (!queued) {
    selection.setUndoActions(undoActions);
  }
  if (!context.mounted) return;
  await context.read<GalleryCubit>().refresh();
  if (!context.mounted) return;
  if (projectConflict) {
    BirdFeedback.error(context, '批次已有其他修改，未继续提交其余标签；请处理同步冲突后重新确认');
  } else if (versionUnavailable) {
    BirdFeedback.error(context, '无法核实批次最新状态，其余标签未提交；请连接盒子刷新后再试');
  } else if (queued && failed.isNotEmpty) {
    BirdFeedback.error(context, '有标签修改等待同步，${failed.length} 张照片操作失败');
  } else if (queued) {
    BirdFeedback.queued(context, '标签已保存在手机上，重新连接后会自动更新');
  } else if (succeeded.isEmpty) {
    BirdFeedback.error(context, '${failed.length} 张照片标签操作失败');
  } else if (failed.isNotEmpty) {
    BirdFeedback.error(
      context,
      '已${remove ? '删除' : '添加'} ${succeeded.length} 张的标签，${failed.length} 张失败',
    );
  } else {
    BirdFeedback.undo(
      context,
      '已${remove ? '删除' : '添加'} ${succeeded.length} 张照片的标签',
      onUndo: () => _undoBatch(context, batchId),
    );
  }
}

Future<void> _undoBatch(BuildContext context, String batchId) async {
  if (!context.mounted) return;
  final selection = context.read<SelectionCubit>();
  final gallery = context.read<GalleryCubit>();
  final dependencies = BirdCompanionScope.of(context);
  final deviceId = dependencies.deviceSessionCubit.state.device?.id.trim();
  final actions = selection.takeUndoActions();
  if (actions.isEmpty) return;
  selection.begin(preserveUndo: true);
  final failed = <String, String>{};
  final succeeded = <String>[];
  final transitions = <ReviewStateTransition>[];
  var queued = false;
  var projectConflict = false;
  for (final action in actions) {
    if (projectConflict) {
      failed.addAll({for (final id in action.ids) id: '批次状态需要核对，此项尚未撤销'});
      continue;
    }
    final outcome = await _batchOperationByPhotoVersion(
      context,
      batchId,
      action.ids,
      action.operation,
      value: action.value,
    );
    succeeded.addAll(outcome.succeededIds);
    failed.addAll(outcome.failed);
    queued = queued || outcome.queued;
    projectConflict = projectConflict || outcome.conflict || outcome.errorCode == 'PROJECT_VERSION_UNAVAILABLE';
    final after = _keepStateForOperation(action.operation);
    final before = _keepStateForOperation(action.transitionFromOperation ?? '');
    if (after != null) {
      transitions.addAll([
        for (final id in outcome.succeededIds)
          ReviewStateTransition(
            fileId: id,
            before: before ?? _visibleKeepState(gallery, id) ?? after,
            after: after,
          ),
      ]);
    }
  }
  if (!gallery.isClosed && transitions.isNotEmpty) {
    gallery.applyReviewTransitions(transitions);
  }
  _publishBatchReviewChange(
    dependencies.dataChangeBus,
    deviceId: deviceId,
    projectId: batchId,
    transitions: transitions,
    queued: queued,
  );
  selection.complete(succeededIds: succeeded, failed: failed);
  if (!gallery.isClosed) await gallery.refresh();
  if (!context.mounted) return;
  if (projectConflict) {
    BirdFeedback.error(context, '批次状态需要核对，未继续撤销其余照片；请处理同步冲突后重新确认');
  } else if (queued) {
    BirdFeedback.queued(context, '撤销已保存在手机上，重新连接后会自动更新');
  } else if (failed.isEmpty) {
    BirdFeedback.success(context, '已撤销最近一次批量操作');
  } else {
    BirdFeedback.error(
      context,
      '已撤销 ${succeeded.length} 张，${failed.length} 张撤销失败',
    );
  }
}

KeepState? _visibleKeepState(GalleryCubit gallery, String fileId) {
  for (final photo in gallery.state.items) {
    if (photo.id == fileId) return KeepStateWireValue.fromWire(photo.keepState);
  }
  return null;
}

void _publishBatchReviewChange(
  AppDataChangeBus dataChanges, {
  required String? deviceId,
  required String projectId,
  required List<ReviewStateTransition> transitions,
  required bool queued,
}) {
  final normalizedDeviceId = deviceId?.trim();
  if (normalizedDeviceId == null || normalizedDeviceId.isEmpty || transitions.isEmpty) {
    return;
  }
  dataChanges.publishChange(
    BatchReviewDecisionChanged(
      deviceId: normalizedDeviceId,
      projectId: projectId,
      transitions: List.unmodifiable(transitions),
      queued: queued,
    ),
  );
}

KeepState? _keepStateForOperation(String operation) => switch (operation) {
  'pending' => KeepState.pending,
  'keep' => KeepState.keep,
  'discard' => KeepState.discard,
  'featured' => KeepState.featured,
  _ => null,
};

Future<BatchOperationOutcome> _batchOperationByPhotoVersion(
  BuildContext context,
  String batchId,
  List<String> ids,
  String operation, {
  Object? value,
}) async {
  final dependencies = BirdCompanionScope.of(context);
  return PhotoVersionBatchCoordinator(
    dependencies.photoRepository,
    dependencies.reviewRepository,
  ).apply(
    projectId: batchId,
    fileIds: ids,
    currentPhotos: context.read<GalleryCubit>().state.items,
    operation: operation,
    value: value,
  );
}
