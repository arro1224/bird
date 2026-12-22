import 'dart:async';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/app_router.dart';
import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/widgets/bird_feedback.dart';
import 'package:aves/bird_companion/core/widgets/error_notice.dart';
import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/review/data/review_checkpoint_store.dart';
import 'package:aves/bird_companion/features/review/domain/review_checkpoint.dart';
import 'package:aves/bird_companion/features/review/presentation/group_review_cubit.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/review/presentation/widgets/review_v5_group_widgets.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// V5 屏 3：连拍组列表（纯白缩进细线高密列表 + 三栏分账 + 一键留首推 + 底部存盘栏）。
class GroupReviewPage extends StatelessWidget {
  const GroupReviewPage({
    super.key,
    required this.batchId,
    this.sceneId,
    this.sceneName,
    this.reviewContext,
  });

  final String batchId;
  final String? sceneId;
  final String? sceneName;
  final ReviewContext? reviewContext;

  ReviewContext get _reviewContext =>
      reviewContext ??
      ReviewContext(
        batchId: batchId,
        sceneId: sceneId,
        sceneName: sceneName,
      );

  @override
  Widget build(BuildContext context) {
    final dependencies = BirdCompanionScope.of(context);
    final media = resolveReviewMediaContext(dependencies);
    return BlocProvider(
      create: (_) => GroupReviewCubit(
        dependencies.reviewRepository,
        dependencies.refreshCoordinator,
        dependencies.dataChangeBus,
      )..load(batchId, sceneId: sceneId),
      child: _GroupReviewV5View(
        sceneName: sceneName,
        reviewContext: _reviewContext,
        checkpointStore: dependencies.reviewCheckpointStore,
        deviceId: media.deviceNamespace,
        media: media,
      ),
    );
  }
}

class _GroupReviewV5View extends StatefulWidget {
  const _GroupReviewV5View({
    this.sceneName,
    required this.reviewContext,
    required this.checkpointStore,
    required this.media,
    this.deviceId,
  });

  final String? sceneName;
  final ReviewContext reviewContext;
  final ReviewCheckpointStore checkpointStore;
  final String? deviceId;
  final ReviewMediaContext media;

  @override
  State<_GroupReviewV5View> createState() => _GroupReviewV5ViewState();
}

class _GroupReviewV5ViewState extends State<_GroupReviewV5View> {
  GroupReviewBucket _bucket = GroupReviewBucket.uncertain;
  bool _bucketInitialized = false;
  int _quota = 1;
  bool _batchUpdating = false;
  List<({BirdGroup group, String fileId, KeepState previous})> _lastBatchUndo = const [];
  String? _inlineBannerText;

  String get _quotaLabel => switch (_quota) {
    1 => '每组 1 张首选 · 保留手选',
    2 => '每组 2 张首选 · 保留手选',
    _ => '不限张数 · 组内自行挑选',
  };

  int _countTotalPhotos(List<BirdGroup> groups) {
    final ids = <String>{};
    for (final g in groups) {
      if (g.memberFileIds.isNotEmpty) {
        ids.addAll(g.memberFileIds);
      } else {
        for (final m in g.members) {
          ids.add(m.id);
        }
      }
    }
    return ids.length;
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: BlocConsumer<GroupReviewCubit, GroupReviewState>(
      listenWhen: (previous, current) =>
          (previous.message != current.message && current.message != null) ||
          (previous.error != current.error && current.error != null),
      listener: (context, state) {
        if (state.error != null) {
          final message = UserMessageMapper.fromError(state.error!);
          BirdFeedback.error(context, message.message);
        } else if (state.message != null && !_batchUpdating) {
          // 顶部内联提示，彻底避开底部固定的存盘操作栏。
          setState(() => _inlineBannerText = state.message);
        }
      },
      builder: (context, state) {
        final groups = state.groups;
        final uncertain = groups.where((g) => classifyBirdGroupBucket(g) == GroupReviewBucket.uncertain).toList(growable: false);
        final recommended = groups.where((g) => classifyBirdGroupBucket(g) == GroupReviewBucket.recommended).toList(growable: false);
        if (!_bucketInitialized && groups.isNotEmpty) {
          _bucketInitialized = true;
          if (uncertain.isEmpty && recommended.isNotEmpty) {
            _bucket = GroupReviewBucket.recommended;
          } else if (uncertain.isEmpty) {
            _bucket = GroupReviewBucket.all;
          }
        }
        final visible = switch (_bucket) {
          GroupReviewBucket.uncertain => uncertain,
          GroupReviewBucket.recommended => recommended,
          GroupReviewBucket.all => groups,
        };
        final confirmedCount = countConfirmedPhotosInGroups(groups);
        final totalPhotos = _countTotalPhotos(groups);
        final hasAnyBurst = groups.any((g) => g.memberFileIds.length > 1 || g.members.length > 1);
        final title = widget.sceneName?.trim().isNotEmpty == true
            ? widget.sceneName!.trim()
            : (widget.reviewContext.batchName?.trim().isNotEmpty == true ? widget.reviewContext.batchName!.trim() : '挑选连拍照片');

        return Scaffold(
          key: const Key('group-review-v5-page'),
          backgroundColor: TaskUi.canvas,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _topBar(
                context,
                title: title,
                totalPhotos: totalPhotos,
                totalGroups: groups.length,
                showQuota: hasAnyBurst,
                onOpenQuota: () async {
                  final picked = await showGroupQuotaV5Sheet(context, currentQuota: _quota);
                  if (picked != null && mounted) setState(() => _quota = picked);
                },
              ),
              GroupReviewV5TabsLine(
                active: _bucket,
                uncertainCount: uncertain.length,
                recommendedCount: recommended.length,
                allCount: groups.length,
                onSelect: (next) => setState(() => _bucket = next),
              ),
              GroupReviewV5RuleStrip(
                text: hasAnyBurst ? _quotaLabel : '当前批次按单张展示，逐张确认即可',
                showBatchAction: visible.isNotEmpty,
                busy: state.actingGroupId != null || _batchUpdating,
                onKeepRecommended: visible.isNotEmpty && state.actingGroupId == null && !_batchUpdating
                    ? () => unawaited(_confirmAndKeepVisibleRecommended(context, visible))
                    : null,
              ),
              if (_inlineBannerText != null)
                _batchFeedbackBanner(
                  context,
                  message: _inlineBannerText!,
                  canUndo: _lastBatchUndo.isNotEmpty && !_batchUpdating,
                  onUndo: () => unawaited(_undoLastBatch(context)),
                  onDismiss: () => setState(() {
                    _inlineBannerText = null;
                    _lastBatchUndo = const [];
                  }),
                ),
              Expanded(
                child: _buildBody(context, state, visible, recommended.isNotEmpty),
              ),
              GroupReviewV5StickyBar(
                confirmedCount: confirmedCount,
                onOpenCopy: () => _openCopyConfirmation(context, state.groups),
              ),
            ],
          ),
        );
      },
    ),
  );

  Widget _batchFeedbackBanner(
    BuildContext context, {
    required String message,
    required bool canUndo,
    required VoidCallback onUndo,
    required VoidCallback onDismiss,
  }) => Container(
    key: const Key('group-review-batch-undo-bar'),
    padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 8, 8, 8),
    decoration: const BoxDecoration(
      color: TaskUi.brandSoft,
      border: Border(bottom: BorderSide(color: TaskUi.brandBorder, width: 1)),
    ),
    child: Row(
      children: [
        const Icon(Icons.check_circle_outline_rounded, size: 18, color: TaskUi.brandInk),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: TaskUi.brandInk, height: 1.35),
          ),
        ),
        if (canUndo)
          TextButton(
            key: const Key('group-review-batch-undo-btn'),
            onPressed: onUndo,
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.brandInk,
              minimumSize: const Size(48, 44),
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            child: const Text('撤销'),
          ),
        IconButton(
          tooltip: '关闭提示',
          onPressed: onDismiss,
          icon: const Icon(Icons.close_rounded, size: 19, color: TaskUi.ink2),
        ),
      ],
    ),
  );

  Widget _topBar(
    BuildContext context, {
    required String title,
    required int totalPhotos,
    required int totalGroups,
    required bool showQuota,
    required VoidCallback onOpenQuota,
  }) {
    final topPad = MediaQuery.paddingOf(context).top;
    return Container(
      color: TaskUi.canvas,
      padding: EdgeInsets.fromLTRB(4, topPad + 2, 4, 2),
      child: SizedBox(
        height: 60,
        child: NavigationToolbar(
          centerMiddle: true,
          middleSpacing: 4,
          leading: TextButton.icon(
            key: const Key('group-review-v5-back'),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.chevron_left_rounded, size: 26),
            label: const Text('返回'),
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.ink,
              minimumSize: const Size(0, TaskUi.minTouch),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
            ),
          ),
          middle: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: TaskUi.ink, height: 1.18),
              ),
              Text(
                totalPhotos > 0 ? '共 $totalPhotos 张 · $totalGroups 组连拍' : '共 $totalGroups 组连拍',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.5,
                  color: TaskUi.ink2,
                  height: 1.18,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          trailing: showQuota
              ? TextButton(
                  key: const Key('group-review-v5-quota-btn'),
                  onPressed: onOpenQuota,
                  style: TextButton.styleFrom(
                    foregroundColor: TaskUi.brandInk,
                    minimumSize: const Size(0, TaskUi.minTouch),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('留多少'),
                      Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                    ],
                  ),
                )
              : const SizedBox(width: 48),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    GroupReviewState state,
    List<BirdGroup> visible,
    bool hasRecommended,
  ) {
    if (state.loading && state.groups.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(strokeWidth: 2.5),
            SizedBox(height: 12),
            Text('正在读取连拍缩略图…', style: TextStyle(fontSize: 15, color: TaskUi.ink2)),
          ],
        ),
      );
    }
    if (state.error != null && state.groups.isEmpty) {
      final message = UserMessageMapper.fromError(state.error!);
      return ErrorNotice(
        title: '暂时无法加载连拍照片',
        message: message.message,
        onRetry: () => context.read<GroupReviewCubit>().load(
          widget.reviewContext.batchId,
          sceneId: widget.reviewContext.sceneId,
        ),
      );
    }
    if (visible.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _bucket == GroupReviewBucket.uncertain ? '待挑选的连拍组已经看完' : '这一栏暂时没有照片',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: TaskUi.ink),
              ),
              const SizedBox(height: 6),
              Text(
                _bucket == GroupReviewBucket.uncertain
                    ? '可以去看看推荐组，或直接把已确认的照片复制到 U 盘。'
                    : '可以切到「全部」翻看本批所有连拍组。',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14.5, color: TaskUi.ink2, height: 1.45),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => setState(
                  () => _bucket = _bucket == GroupReviewBucket.uncertain && hasRecommended
                      ? GroupReviewBucket.recommended
                      : GroupReviewBucket.all,
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: TaskUi.brand,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(160, TaskUi.minTouch),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
                  textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                ),
                child: Text(_bucket == GroupReviewBucket.uncertain && hasRecommended ? '去看推荐组' : '查看全部'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      key: const Key('group-review-v5-list'),
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final group = visible[index];
        return GroupReviewV5BurstRow(
          group: group,
          media: widget.media,
          showDivider: index != visible.length - 1,
          onOpenGroup: () => _openGroupDarkroom(context, group),
        );
      },
    );
  }

  Future<void> _openGroupDarkroom(BuildContext context, BirdGroup group) async {
    final orderedIds = _orderedPhotoIds(group);
    if (orderedIds.isEmpty) return;
    final membersById = {for (final m in group.members) m.id: m};
    final orderedMembers = <PhotoSummary>[
      for (final id in orderedIds)
        if (membersById[id] != null) membersById[id]!,
    ];
    final targetId = orderedIds.first;
    final groupContext = _contextForGroup(widget.reviewContext, group, initialIndex: 0);
    _saveCheckpoint(groupContext);
    await guardBirdNavigation<void>(
      context,
      () => Navigator.of(context).pushNamed<void>(
        BirdRoutes.photoDetail,
        arguments: PhotoDetailArgs.fromReview(
          groupContext,
          fileId: targetId,
          totalCount: orderedIds.length,
          groupMembers: orderedMembers,
        ),
      ),
    );
    if (mounted && context.mounted) {
      unawaited(
        context.read<GroupReviewCubit>().load(
          widget.reviewContext.batchId,
          sceneId: widget.reviewContext.sceneId,
        ),
      );
    }
  }

  Future<void> _confirmAndKeepVisibleRecommended(BuildContext context, List<BirdGroup> groups) async {
    if (groups.isEmpty) return;
    final planned = <({BirdGroup group, String fileId, KeepState previous})>[];
    final affectedGroupIds = <String>{};
    var existingKept = 0;
    for (final group in groups) {
      final memberMap = {for (final m in group.members) m.id: m};
      for (final m in group.members) {
        if (m.keepState == 'keep' || m.keepState == 'featured') existingKept++;
      }
      final orderedIds = _orderedPhotoIds(group);
      if (orderedIds.isEmpty) continue;
      final takeCount = _quota == 0 ? 1 : _quota.clamp(1, orderedIds.length);
      for (final id in orderedIds.take(takeCount)) {
        final rawState = memberMap[id]?.keepState;
        final prev = rawState == null || rawState.isEmpty ? KeepState.pending : KeepStateWireValue.fromWire(rawState);
        if (prev == KeepState.keep || prev == KeepState.featured) continue;
        planned.add((group: group, fileId: id, previous: prev));
        affectedGroupIds.add(group.id);
      }
    }
    if (planned.isEmpty) {
      setState(() {
        _inlineBannerText = '当前 ${groups.length} 组的首选照片都已保留，无需新增（这 ${groups.length} 组内已留的 $existingKept 张保持不变）。';
        _lastBatchUndo = const [];
      });
      return;
    }

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: TaskUi.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            key: const Key('group-review-batch-preview-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '每组保留首选照片？',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: TaskUi.ink),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: TaskUi.band,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: TaskUi.sep),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '涉及范围：${affectedGroupIds.length} 组连拍',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: TaskUi.ink),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '将新增保留：${planned.length} 张首选照片',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: TaskUi.brandInk),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '将取消保留：0 张${existingKept > 0 ? '（你已手选的 $existingKept 张保持不变）' : '（不会取消任何已选照片）'}',
                      style: const TextStyle(fontSize: 16, color: TaskUi.ink2, height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                '只做保留标记，相机卡原片不变；执行后可立即撤销。',
                style: TextStyle(fontSize: 15, color: TaskUi.ink2),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: TaskUi.primaryButtonHeight,
                child: FilledButton(
                  key: const Key('group-review-batch-preview-confirm'),
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: TaskUi.brand,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
                    textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  child: Text('确认新增保留 ${planned.length} 张'),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(sheetContext).pop(false),
                style: TextButton.styleFrom(
                  foregroundColor: TaskUi.ink2,
                  minimumSize: const Size(double.infinity, TaskUi.minTouch),
                  textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
                ),
                child: const Text('先不操作'),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted || !context.mounted) return;
    final cubit = context.read<GroupReviewCubit>();
    setState(() => _batchUpdating = true);
    final applied = <({BirdGroup group, String fileId, KeepState previous})>[];
    try {
      for (final item in planned) {
        await cubit.markFile(item.group, item.fileId, KeepState.keep);
        if (!mounted) return;
        applied.add(item);
      }
    } finally {
      if (mounted) {
        setState(() {
          _batchUpdating = false;
          _lastBatchUndo = applied;
          _inlineBannerText = applied.isEmpty
              ? null
              : '已为 ${affectedGroupIds.length} 组新增保留 ${applied.length} 张，原手选未改动。';
        });
      }
    }
  }

  Future<void> _undoLastBatch(BuildContext context) async {
    if (_lastBatchUndo.isEmpty || _batchUpdating) return;
    final toUndo = List.of(_lastBatchUndo);
    final cubit = context.read<GroupReviewCubit>();
    setState(() => _batchUpdating = true);
    try {
      for (final item in toUndo) {
        await cubit.markFile(item.group, item.fileId, item.previous);
        if (!mounted) return;
      }
    } finally {
      if (mounted) {
        setState(() {
          _batchUpdating = false;
          _lastBatchUndo = const [];
          _inlineBannerText = '已撤销刚才新增保留的 ${toUndo.length} 张照片。';
        });
      }
    }
  }

  Future<void> _openCopyConfirmation(BuildContext context, List<BirdGroup> groups) async {
    final batchId = widget.reviewContext.batchId.trim();
    if (batchId.isEmpty) return;
    final keptIds = <String>{};
    for (final group in groups) {
      for (final member in group.members) {
        if (member.keepState == 'keep' || member.keepState == 'featured') {
          keptIds.add(member.id);
        }
      }
    }
    if (keptIds.isEmpty) {
      BirdFeedback.error(context, '请先挑出要留下的照片再存盘');
      return;
    }
    final orderedIds = keptIds.toList(growable: false);
    final dependencies = BirdCompanionScope.maybeOf(context);
    CopyConfirmationArgs args;
    if (dependencies != null) {
      try {
        final snapshot = await dependencies.copyRepository.createSelection(
          batchId,
          orderedIds,
          clientRevision: DateTime.now().millisecondsSinceEpoch,
        );
        if (!context.mounted) return;
        args = CopyConfirmationArgs(
          batchId,
          scope: CopyScope.selectedAssets.wireValue,
          selectionId: snapshot.selectionId,
          selectionPhotoCount: orderedIds.length,
          sourceDeviceId: widget.deviceId,
        );
      } catch (error) {
        if (!context.mounted) return;
        final message = UserMessageMapper.fromError(error);
        BirdFeedback.error(context, message.message);
        return;
      }
    } else {
      args = CopyConfirmationArgs(
        batchId,
        scope: CopyScope.recognizedAssets.wireValue,
        sourceDeviceId: widget.deviceId,
      );
    }
    await guardBirdNavigation<void>(
      context,
      () => Navigator.of(context).pushNamed<void>(
        BirdRoutes.copyConfirmation,
        arguments: args,
      ),
    );
  }

  void _saveCheckpoint(ReviewContext reviewContext) {
    final deviceId = widget.deviceId?.trim();
    if (deviceId == null || deviceId.isEmpty) return;
    final previous = widget.checkpointStore.read(
      deviceId: deviceId,
      batchId: reviewContext.batchId,
    );
    unawaited(
      widget.checkpointStore.save(
        ReviewCheckpoint.fromContext(
          deviceId: deviceId,
          context: reviewContext,
          query: previous?.query ?? const PhotoQuery(),
        ),
      ),
    );
  }
}

List<String> _orderedPhotoIds(BirdGroup group) =>
    group.rankOrder.isNotEmpty ? group.rankOrder : group.memberFileIds;

ReviewContext _contextForGroup(
  ReviewContext baseContext,
  BirdGroup group, {
  int initialIndex = 0,
}) {
  final base = baseContext.sceneId == null && group.sceneId != null
      ? ReviewContext(
          batchId: baseContext.batchId,
          batchName: baseContext.batchName,
          sceneId: group.sceneId,
        )
      : baseContext;
  final firstSpecies = group.members.firstOrNull?.displaySpecies?.trim();
  final groupTitle = (firstSpecies != null && firstSpecies.isNotEmpty && firstSpecies != '未知鸟种')
      ? firstSpecies
      : _displayGroupName(group.id);
  return base.enterGroup(
    group.id,
    name: groupTitle,
    photos: _orderedPhotoIds(group),
    initialIndex: initialIndex,
  );
}

String _displayGroupName(String groupId) {
  final match = RegExp(r'(\d+)$').firstMatch(groupId);
  if (match == null) return '连拍照片组';
  final number = int.tryParse(match.group(1)!);
  return number == null ? '连拍照片组' : '第 $number 组';
}
