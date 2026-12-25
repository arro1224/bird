import 'dart:async';

import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class GroupReviewState {
  const GroupReviewState({this.groups = const [], this.loading = false, this.actingGroupId, this.error, this.message});
  final List<BirdGroup> groups;
  final bool loading;
  final String? actingGroupId;
  final Object? error;
  final String? message;
  GroupReviewState copyWith({List<BirdGroup>? groups, bool? loading, String? actingGroupId, Object? error, String? message, bool clearAction = false, bool clearError = false, bool clearMessage = false}) => GroupReviewState(
    groups: groups ?? this.groups,
    loading: loading ?? this.loading,
    actingGroupId: clearAction ? null : actingGroupId ?? this.actingGroupId,
    error: clearError ? null : error ?? this.error,
    message: clearMessage ? null : message ?? this.message,
  );
}

class GroupReviewCubit extends Cubit<GroupReviewState> {
  GroupReviewCubit(
    this._repository, [
    SessionRefreshCoordinator? refreshCoordinator,
    this._dataChanges,
  ]) : super(const GroupReviewState()) {
    _refreshSubscription = refreshCoordinator?.changes.listen((_) => _reload());
    _dataSubscription = _dataChanges?.changes
        .where(
          (change) => change.affects(AppDataResource.photos) && !_localChangeReasons.contains(change.reason),
        )
        .listen((_) => _reload());
  }
  final ReviewRepository _repository;
  final AppDataChangeBus? _dataChanges;
  static const _localChangeReasons = {
    'group_review_saved',
    'group_photo_review_saved',
    'top_recommendations_saved',
  };
  StreamSubscription<int>? _refreshSubscription;
  StreamSubscription<AppDataChange>? _dataSubscription;
  String? _batchId;
  String? _sceneId;
  int _loadGeneration = 0;
  int _scopeGeneration = 0;
  bool _reloadAfterAction = false;

  bool _isCurrentScope(int generation) => !isClosed && generation == _scopeGeneration;

  Future<void> load(String batchId, {String? sceneId}) async {
    if (isClosed) return;
    final scopeChanged = _batchId != batchId || _sceneId != sceneId;
    if (!scopeChanged && state.actingGroupId != null) {
      _reloadAfterAction = true;
      return;
    }
    if (scopeChanged) {
      ++_scopeGeneration;
      _reloadAfterAction = false;
    }
    _batchId = batchId;
    _sceneId = sceneId;
    final generation = ++_loadGeneration;
    emit(GroupReviewState(groups: scopeChanged ? const [] : state.groups, loading: true));
    try {
      final groups = await _repository.groups(batchId, sceneId: sceneId);
      if (isClosed || generation != _loadGeneration) return;
      emit(GroupReviewState(groups: groups));
    } catch (error) {
      if (isClosed || generation != _loadGeneration) return;
      emit(state.copyWith(loading: false, error: error));
    }
  }

  Future<void> _reload() async {
    final batchId = _batchId;
    if (batchId == null || batchId.isEmpty || isClosed) return;
    await load(batchId, sceneId: _sceneId);
  }

  Future<void> markGroup(BirdGroup group, KeepState keepState) async {
    if (isClosed || state.actingGroupId != null) return;
    if (group.memberFileIds.isEmpty) {
      emit(state.copyWith(message: '本组没有可操作的照片'));
      return;
    }
    await _saveStates(
      {for (final id in group.memberFileIds) id: keepState},
      actingGroupId: group.id,
      successMessage: '整组状态已更新',
      reason: 'group_review_saved',
    );
  }

  Future<void> keepSuggested(BirdGroup group, Iterable<String> ids) async {
    if (isClosed || state.actingGroupId != null || !state.groups.contains(group)) return;
    final eligible = {
      for (final photo in group.members)
        if (!KeepStateWireValue.fromWire(photo.keepState).isRetained) photo.id,
    };
    final decisions = {
      for (final id in ids)
        if (group.memberFileIds.contains(id) && eligible.contains(id)) id: KeepState.keep,
    };
    if (decisions.isEmpty) return;
    await _saveStates(decisions, actingGroupId: group.id, successMessage: '已保留 ${decisions.length} 张推荐照片', reason: 'album_quick_selection');
  }

  Future<void> markFile(BirdGroup group, String fileId, KeepState keepState) async {
    if (isClosed || state.actingGroupId != null || !group.memberFileIds.contains(fileId) || fileId.isEmpty) return;
    await _saveStates(
      {fileId: keepState},
      actingGroupId: group.id,
      successMessage: '照片状态已更新',
      reason: 'group_photo_review_saved',
    );
  }

  /// Keeps one recommendation per group, acknowledging each result separately.
  Future<void> keepTopRecommendations() async {
    if (isClosed || state.actingGroupId != null || state.groups.isEmpty) return;
    final decisions = <String, KeepState>{};
    for (final group in state.groups) {
      final id = group.rankOrder.isNotEmpty ? group.rankOrder.first : group.representativeFileId;
      if (id.isNotEmpty && group.memberFileIds.contains(id)) decisions[id] = KeepState.keep;
    }
    if (decisions.isEmpty) return;
    await _saveStates(
      decisions,
      actingGroupId: '__top_recommendations__',
      successMessage: '每组首选照片已保留',
      reason: 'top_recommendations_saved',
    );
  }

  Future<void> _saveStates(
    Map<String, KeepState> decisions, {
    required String actingGroupId,
    required String successMessage,
    required String reason,
  }) async {
    final generation = _scopeGeneration;
    final projectId = _batchId;
    ++_loadGeneration; // A read begun before this write cannot undo its result.
    emit(state.copyWith(loading: false, actingGroupId: actingGroupId, clearError: true, clearMessage: true));
    try {
      final outcomes = await Future.wait(
        decisions.entries.map((entry) async {
          try {
            // A group summary does not contain the full user decision (notably
            // user_score). Read it before changing one field, preserving the
            // remaining fields and the latest version for repeated actions.
            final detail = await _repository.detail(entry.key);
            if (!_isCurrentScope(generation)) throw StateError('审阅范围已切换');
            final previous = detail.decision;
            final photo = detail.photo.summary;
            if (reason == 'album_quick_selection' && (previous?.keepState ?? KeepStateWireValue.fromWire(photo.keepState)).isRetained) {
              throw StateError('该照片的标记已变更，请刷新后确认');
            }
            final result = await _repository.save(
              UserDecision(
                fileId: entry.key,
                keepState: entry.value,
                userScore: previous?.userScore,
                userSpeciesId: previous == null ? photo.userSpeciesId : previous.userSpeciesId,
                userSpecies: previous == null ? photo.userSpecies : previous.userSpecies,
                userTags: detail.userTags,
                updatedAt: DateTime.now(),
                version: previous?.version ?? photo.version,
              ),
              projectId: projectId,
            );
            return _GroupSaveOutcome(fileId: entry.key, result: result);
          } catch (error) {
            return _GroupSaveOutcome(fileId: entry.key, error: error);
          }
        }),
      );
      final succeeded = <String, KeepState>{
        for (final outcome in outcomes)
          if (outcome.result != null && !outcome.result!.conflict) outcome.fileId: decisions[outcome.fileId]!,
      };
      if (succeeded.isNotEmpty) {
        _dataChanges?.publish({AppDataResource.photos, AppDataResource.batches}, reason: reason);
      }
      if (!_isCurrentScope(generation)) return;
      final failed = outcomes.where((outcome) => outcome.error != null).toList();
      if (failed.length == outcomes.length) {
        emit(state.copyWith(error: failed.first.error, clearAction: true));
        return;
      }
      final results = outcomes.map((outcome) => outcome.result).whereType<ReviewSaveResult>().toList();
      final conflicts = results.where((result) => result.conflict).length;
      final message = failed.isEmpty
          ? _resultMessage(results, success: successMessage)
          : [
              '已更新 ${succeeded.length}/${outcomes.length} 张',
              '${failed.length} 张失败，请重试',
              if (conflicts > 0) '$conflicts 张存在版本冲突',
            ].join('；');
      emit(state.copyWith(groups: _withDecisions(succeeded), clearAction: true, message: message));
    } finally {
      if (_isCurrentScope(generation) && _reloadAfterAction) {
        _reloadAfterAction = false;
        await _reload();
      }
    }
  }

  String _resultMessage(List<ReviewSaveResult> results, {required String success}) {
    final conflict = results.where((result) => result.conflict).firstOrNull;
    if (conflict != null) return conflict.message ?? '盒子端已有更新，请打开照片详情处理冲突';
    final queued = results.where((result) => result.queued).firstOrNull;
    if (queued != null) return queued.message ?? '设备离线，修改将在重连后同步';
    return success;
  }

  List<BirdGroup> _withDecisions(Map<String, KeepState> decisions) => state.groups
      .map(
        (group) => group.copyWith(
          members: group.members.map((photo) => decisions[photo.id] == null ? photo : photo.copyWith(keepState: decisions[photo.id]!.wireValue)).toList(growable: false),
        ),
      )
      .toList(growable: false);

  @override
  Future<void> close() async {
    ++_scopeGeneration;
    ++_loadGeneration;
    await _refreshSubscription?.cancel();
    await _dataSubscription?.cancel();
    return super.close();
  }
}

class _GroupSaveOutcome {
  const _GroupSaveOutcome({
    required this.fileId,
    this.result,
    this.error,
  });

  final String fileId;
  final ReviewSaveResult? result;
  final Object? error;
}
