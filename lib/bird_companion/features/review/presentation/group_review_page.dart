import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/features/review/presentation/comparison_review_cubit.dart';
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

part 'album_bursts.dart';

/// V5 屏 3：连拍组列表（纯白缩进细线高密列表 + 三栏分账 + 快选模式 + 底部存盘栏）。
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
  bool _quickMode = false;
  int _quota = 1;

  String get _quotaLabel => switch (_quota) {
    1 => '每组默认留 1 张精选',
    2 => '每组默认留 2 张精选',
    _ => '不限张数，组内自行选',
  };

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: BlocConsumer<GroupReviewCubit, GroupReviewState>(
      listenWhen: (previous, current) => (previous.message != current.message && current.message != null) || (previous.error != current.error && current.error != null),
      listener: (context, state) {
        if (state.error != null) {
          final message = UserMessageMapper.fromError(state.error!);
          BirdFeedback.error(context, message.message);
        } else if (state.message != null) {
          BirdFeedback.success(context, state.message!);
        }
      },
      builder: (context, state) {
        final groups = state.groups;
        if (widget.reviewContext.albumLabel != null) {
          return _AlbumBursts(state: state, media: widget.media, open: (g) => _openGroupDarkroom(context, g), copy: () => _openCopyConfirmation(context, groups), project: widget.reviewContext);
        }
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
        final hasAnyBurst = groups.any((g) => g.memberFileIds.length > 1 || g.members.length > 1);
        final title = widget.sceneName?.trim().isNotEmpty == true ? widget.sceneName!.trim() : (widget.reviewContext.batchName?.trim().isNotEmpty == true ? widget.reviewContext.batchName!.trim() : '挑选连拍照片');

        return Scaffold(
          key: const Key('group-review-v5-page'),
          backgroundColor: TaskUi.canvas,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _topBar(context, title: title, totalCount: groups.length),
              GroupReviewV5TabsLine(
                active: _bucket,
                uncertainCount: uncertain.length,
                recommendedCount: recommended.length,
                allCount: groups.length,
                onSelect: (next) => setState(() => _bucket = next),
              ),
              GroupReviewV5RuleStrip(
                text: hasAnyBurst ? _quotaLabel : '当前批次按单张展示，逐张确认即可',
                showQuotaButton: hasAnyBurst,
                onOpenQuota: () async {
                  final picked = await showGroupQuotaV5Sheet(context, currentQuota: _quota);
                  if (picked != null && mounted) setState(() => _quota = picked);
                },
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

  Widget _topBar(BuildContext context, {required String title, required int totalCount}) {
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
                style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: TaskUi.ink, height: 1.18),
              ),
              Text(
                _quickMode ? '快选模式' : '共 $totalCount 处',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16.5,
                  color: TaskUi.ink3,
                  height: 1.18,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          trailing: TextButton(
            key: const Key('group-review-v5-toggle-quick'),
            onPressed: () => setState(() => _quickMode = !_quickMode),
            style: TextButton.styleFrom(
              foregroundColor: TaskUi.brandInk,
              minimumSize: const Size(0, TaskUi.minTouch),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
            ),
            child: Text(_quickMode ? '回组看' : '切快选'),
          ),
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
                _bucket == GroupReviewBucket.uncertain ? '「拿不准」这一栏已经清完了' : '这一栏暂时没有照片',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: TaskUi.ink),
              ),
              const SizedBox(height: 6),
              Text(
                _bucket == GroupReviewBucket.uncertain ? '可以去看看推荐精选，或直接把已确认的照片存进硬盘。' : '可以切到「全部」翻看本批所有连拍组。',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14.5, color: TaskUi.ink2, height: 1.45),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => setState(
                  () => _bucket = _bucket == GroupReviewBucket.uncertain && hasRecommended ? GroupReviewBucket.recommended : GroupReviewBucket.all,
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: TaskUi.brand,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(160, TaskUi.minTouch),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TaskUi.buttonRadius)),
                  textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                ),
                child: Text(_bucket == GroupReviewBucket.uncertain && hasRecommended ? '去看推荐精选' : '查看全部'),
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
          quickMode: _quickMode,
          busy: state.actingGroupId != null,
          showDivider: index != visible.length - 1,
          onOpenGroup: () => _openGroupDarkroom(context, group),
          onQuickKeep: () => _quickKeepGroup(context, group),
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

  Future<void> _quickKeepGroup(BuildContext context, BirdGroup group) async {
    final orderedIds = _orderedPhotoIds(group);
    if (orderedIds.isEmpty) return;
    final cubit = context.read<GroupReviewCubit>();
    final takeCount = _quota == 0 ? 1 : _quota.clamp(1, orderedIds.length);
    for (final id in orderedIds.take(takeCount)) {
      await cubit.markFile(group, id, KeepState.keep);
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

List<String> _orderedPhotoIds(BirdGroup group) => group.rankOrder.isNotEmpty ? group.rankOrder : group.memberFileIds;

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
  final groupTitle = (firstSpecies != null && firstSpecies.isNotEmpty && firstSpecies != '未知鸟种') ? firstSpecies : _displayGroupName(group.id);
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
