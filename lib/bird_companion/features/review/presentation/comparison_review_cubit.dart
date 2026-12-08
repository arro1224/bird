import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/domain/review_save_receipt.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class ComparisonReviewState {
  const ComparisonReviewState({
    this.items = const [],
    this.loading = false,
    this.savingId,
    this.savingBoth = false,
    this.error,
    this.message,
    this.messageIsError = false,
  });
  final List<ReviewDetail> items;
  final bool loading;
  final String? savingId;
  final bool savingBoth;
  final Object? error;
  final String? message;
  final bool messageIsError;

  bool get saving => savingId != null || savingBoth;
}

class ComparisonReviewCubit extends Cubit<ComparisonReviewState> {
  ComparisonReviewCubit(
    this._repository, [
    this._refreshCoordinator,
    this._dataChanges,
    this.projectId,
  ]) : super(const ComparisonReviewState());
  final ReviewRepository _repository;
  final SessionRefreshCoordinator? _refreshCoordinator;
  final AppDataChangeBus? _dataChanges;
  final String? projectId;

  int _loadGeneration = 0;

  Future<void> load(List<String> ids) async {
    if (isClosed || state.saving) return;
    final generation = ++_loadGeneration;
    emit(const ComparisonReviewState(loading: true));
    try {
      final items = await Future.wait(ids.take(2).map(_repository.detail));
      if (isClosed || generation != _loadGeneration) return;
      emit(ComparisonReviewState(items: items));
    } catch (error) {
      if (isClosed || generation != _loadGeneration) return;
      emit(ComparisonReviewState(error: error));
    }
  }

  Future<void> mark(String fileId, KeepState value) async {
    if (isClosed || state.saving || !state.items.any((item) => item.photo.summary.id == fileId)) return;
    final nextStates = <String, KeepState>{fileId: value};
    // A comparison can have only one featured photo, but changing a normal
    // keep/discard state must never rewrite the other photo's decision.
    if (value == KeepState.featured) {
      for (final item in state.items) {
        final id = item.photo.summary.id;
        if (id != fileId && _decisionState(item) == KeepState.featured) {
          nextStates[id] = KeepState.keep;
        }
      }
    }
    await _saveStates(nextStates, savingId: fileId);
  }

  Future<void> keepBoth() async {
    if (isClosed || state.saving || state.items.length < 2) return;
    final nextStates = {
      for (final item in state.items.take(2)) item.photo.summary.id: _decisionState(item) == KeepState.featured ? KeepState.featured : KeepState.keep,
    };
    await _saveStates(
      nextStates,
      savingBoth: true,
      successMessage: '已保留两张照片',
    );
  }

  Future<void> keepAll() async {
    if (isClosed || state.saving || state.items.length < 2) return;
    final nextStates = {
      for (final item in state.items) item.photo.summary.id: _decisionState(item) == KeepState.featured ? KeepState.featured : KeepState.keep,
    };
    await _saveStates(
      nextStates,
      savingBoth: true,
      successMessage: '已保留全部对比照片',
    );
  }

  Future<void> _saveStates(
    Map<String, KeepState> nextStates, {
    String? savingId,
    bool savingBoth = false,
    String successMessage = '照片状态已更新',
  }) async {
    final originalItems = state.items;
    final generation = ++_loadGeneration;
    emit(ComparisonReviewState(items: originalItems, savingId: savingId, savingBoth: savingBoth));
    final changedItems = originalItems.where((item) {
      final nextState = nextStates[item.photo.summary.id];
      return nextState != null && _decisionState(item) != nextState;
    }).toList();
    // Demote the previous featured photo before promoting another. A failed
    // demotion must not leave two featured photos on the box.
    changedItems.sort((a, b) => (nextStates[a.photo.summary.id] == KeepState.featured ? 1 : 0).compareTo(nextStates[b.photo.summary.id] == KeepState.featured ? 1 : 0));
    final updatedAt = DateTime.now();
    final outcomes = <({String id, ReviewSaveReceipt? receipt, Object? error})>[];
    for (final item in changedItems) {
      if (isClosed) break;
      final blockedBy = outcomes.where((outcome) => outcome.error != null || outcome.receipt?.conflict == true).firstOrNull;
      if (nextStates[item.photo.summary.id] == KeepState.featured && blockedBy != null) {
        outcomes.add((id: item.photo.summary.id, receipt: blockedBy.receipt, error: blockedBy.error));
        continue;
      }
      try {
        final decision = _decisionWithState(item, nextStates[item.photo.summary.id]!, updatedAt);
        final repository = _repository;
        final receipt = repository is AuthoritativeReviewWriter
            ? await (repository as AuthoritativeReviewWriter).saveAuthoritative(decision, projectId: projectId)
            : ReviewSaveReceipt.fromLegacy(await repository.save(decision, projectId: projectId));
        outcomes.add((id: item.photo.summary.id, receipt: receipt, error: null));
      } catch (error) {
        outcomes.add((id: item.photo.summary.id, receipt: null, error: error));
      }
    }
    final succeeded = <String, ReviewSaveReceipt>{
      for (final outcome in outcomes)
        if (outcome.receipt != null && !outcome.receipt!.conflict) outcome.id: outcome.receipt!,
    };
    if (succeeded.isNotEmpty) {
      _refreshCoordinator?.requestRefresh();
      _dataChanges?.publish({AppDataResource.photos, AppDataResource.batches}, reason: 'comparison_review_saved');
    }
    if (isClosed || generation != _loadGeneration) return;
    final updated = originalItems.map((item) {
      final id = item.photo.summary.id;
      final receipt = succeeded[id];
      return receipt == null ? item : _detailWithState(item, nextStates[id]!, updatedAt, receipt);
    }).toList();
    final failure = outcomes.where((outcome) => outcome.error != null).firstOrNull;
    final conflict = outcomes.any((outcome) => outcome.receipt?.conflict == true);
    if (failure != null || conflict) {
      emit(
        ComparisonReviewState(
          items: updated,
          error: failure?.error,
          message: conflict ? '照片状态已在盒子端更新，请重新加载后再试。' : '已更新 ${succeeded.length}/${changedItems.length} 张，其余照片保存失败，请重试。',
          messageIsError: true,
        ),
      );
      return;
    }
    emit(
      ComparisonReviewState(
        items: updated,
        message: outcomes.map((outcome) => outcome.receipt).whereType<ReviewSaveReceipt>().where((receipt) => receipt.queued).firstOrNull?.message ?? successMessage,
      ),
    );
  }
}

KeepState _decisionState(ReviewDetail detail) => detail.decision?.keepState ?? KeepStateWireValue.fromWire(detail.photo.summary.keepState);

UserDecision _decisionWithState(
  ReviewDetail detail,
  KeepState keepState,
  DateTime updatedAt,
) {
  final previous = detail.decision;
  final photo = detail.photo.summary;
  return UserDecision(
    fileId: detail.photo.summary.id,
    keepState: keepState,
    userScore: previous?.userScore,
    userSpeciesId: previous == null ? photo.userSpeciesId : previous.userSpeciesId,
    userSpecies: previous == null ? photo.userSpecies : previous.userSpecies,
    userTags: detail.userTags,
    updatedAt: updatedAt,
    version: previous?.version ?? photo.version,
  );
}

ReviewDetail _detailWithState(
  ReviewDetail detail,
  KeepState keepState,
  DateTime updatedAt,
  ReviewSaveReceipt receipt,
) => ReviewDetail(
  photo: PhotoDetail(
    summary: receipt.authoritativePhoto ?? detail.photo.summary.copyWith(keepState: keepState.wireValue),
    subjects: detail.photo.subjects,
    tags: detail.photo.tags,
    exif: detail.photo.exif,
  ),
  decision: receipt.authoritativeDecision ?? _decisionWithState(detail, keepState, updatedAt),
  history: detail.history,
);
