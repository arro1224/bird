import 'dart:async';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/models/tag_input.dart';
import 'package:aves/bird_companion/core/sync/project_write_guard.dart';
import 'package:aves/bird_companion/features/review/domain/review_repository.dart';
import 'package:aves/bird_companion/features/review/domain/review_save_receipt.dart';
import 'package:aves/bird_companion/features/review/domain/review_undo_entry.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class PhotoDetailState {
  const PhotoDetailState({
    this.detail,
    this.loading = false,
    this.saving = false,
    this.message,
    this.messageIsError = false,
    this.error,
    this.conflict = false,
    this.pendingConflictDecision,
    this.undoEntry,
  });
  final ReviewDetail? detail;
  final bool loading, saving, conflict;
  final String? message;
  final bool messageIsError;
  final Object? error;
  final UserDecision? pendingConflictDecision;
  final ReviewUndoEntry? undoEntry;
  bool get canUndo => undoEntry != null && !saving;
  PhotoDetailState copyWith({
    ReviewDetail? detail,
    bool? loading,
    bool? saving,
    String? message,
    bool? messageIsError,
    Object? error,
    bool? conflict,
    UserDecision? pendingConflictDecision,
    ReviewUndoEntry? undoEntry,
    bool clearConflict = false,
    bool clearUndo = false,
  }) => PhotoDetailState(
    detail: detail ?? this.detail,
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    message: message,
    messageIsError: messageIsError ?? this.messageIsError,
    error: error ?? this.error,
    conflict: clearConflict ? false : conflict ?? this.conflict,
    pendingConflictDecision: clearConflict ? null : pendingConflictDecision ?? this.pendingConflictDecision,
    undoEntry: clearUndo ? null : undoEntry ?? this.undoEntry,
  );
}

class PhotoDetailCubit extends Cubit<PhotoDetailState> {
  PhotoDetailCubit(
    this._repository, [
    SessionRefreshCoordinator? refreshCoordinator,
    this._dataChanges,
    this.projectId,
    this._deviceId,
  ]) : super(const PhotoDetailState()) {
    _owner = _deviceId?.call();
    _refreshSubscription = refreshCoordinator?.changes.listen((_) => _reload());
    _changeSubscription = _dataChanges?.changes.listen((change) {
      bool owned(String device, String project) => project == projectId && (_owner == null || device == _owner);
      final relevant = switch (change) {
        ProjectFilesChanged() => owned(change.deviceId, change.projectId),
        RecognitionFactsChanged() => owned(change.deviceId, change.projectId) && change.fileIds.contains(_activeId),
        AnalysisCompleted() => owned(change.deviceId, change.projectId),
        _ => change.affects(AppDataResource.cache),
      };
      if (relevant) _reload();
    });
  }
  final ReviewRepository _repository;
  final AppDataChangeBus? _dataChanges;
  final String? projectId;
  final String? Function()? _deviceId;
  String? _owner, _activeId;
  StreamSubscription<int>? _refreshSubscription;
  StreamSubscription<AppDataChange>? _changeSubscription;
  int _loadGeneration = 0;
  bool _reloadAfterRead = false;
  bool get _currentOwner => _deviceId == null || _deviceId() == _owner;
  void _emitIfOpen(PhotoDetailState next) {
    if (!isClosed && _currentOwner) {
      emit(next);
      if (!next.saving && !next.loading && _reloadAfterRead && !_loadInFlight) scheduleMicrotask(_reload);
    }
  }

  void _reload() {
    if (isClosed || !_currentOwner || _activeId == null) return;
    if (_loadInFlight || state.saving) {
      _reloadAfterRead = true;
      return;
    }
    _reloadAfterRead = false;
    unawaited(load(_activeId!, preserveDetail: true));
  }

  bool _loadInFlight = false;
  void invalidateUndoForExternalChange({int? photoVersion}) {
    final entry = state.undoEntry;
    if (isClosed || entry == null) return;
    final version = entry.after.version;
    if (version == null || photoVersion == null || photoVersion >= version) _emitIfOpen(state.copyWith(clearUndo: true));
  }

  Future<void> load(String id, {bool preserveDetail = false}) async {
    if (isClosed || !_currentOwner || _loadInFlight && id == _activeId || state.saving) return;
    final generation = ++_loadGeneration;
    _activeId = id;
    _loadInFlight = true;
    _emitIfOpen(PhotoDetailState(detail: preserveDetail && state.detail?.photo.summary.id == id ? state.detail : null, loading: true, undoEntry: state.undoEntry));
    try {
      final detail = await _repository.detail(id);
      if (generation != _loadGeneration || isClosed || !_currentOwner) return;
      final before = state.detail?.photo.summary;
      final changed = before?.id == id && before?.version != detail.photo.summary.version;
      _emitIfOpen(PhotoDetailState(detail: detail, undoEntry: changed ? null : state.undoEntry));
    } catch (error) {
      if (generation == _loadGeneration) _emitIfOpen(PhotoDetailState(detail: state.detail?.photo.summary.id == id ? state.detail : null, error: error, undoEntry: state.undoEntry));
    } finally {
      if (generation == _loadGeneration) {
        _loadInFlight = false;
        if (_reloadAfterRead) _reload();
      }
    }
  }

  Future<void> addTags(String fileId, List<String> tags) async {
    final detail = state.detail;
    if (detail == null || detail.photo.summary.id != fileId) return;
    final existingTags = detail.userTags;
    final existingNames = normalizeUserTags(existingTags).toSet();
    final additions = normalizeUserTags(tags).where((tag) => !existingNames.contains(tag)).toList();
    if (additions.isEmpty) return;

    final decision = detail.decision;
    await save(
      UserDecision(
        fileId: fileId,
        keepState: decision?.keepState ?? KeepStateWireValue.fromWire(detail.photo.summary.keepState),
        userScore: decision?.userScore,
        userSpeciesId: decision?.userSpeciesId,
        userSpecies: decision?.userSpecies,
        userTags: [...existingTags, ...additions],
        updatedAt: DateTime.now(),
        version: decision?.version ?? detail.photo.summary.version,
      ),
      successMessage: '标签添加成功',
    );
  }

  Future<void> save(
    UserDecision decision, {
    String successMessage = '修改已保存',
  }) async {
    if (isClosed || state.saving) return;
    if (state.conflict) {
      _emitIfOpen(
        state.copyWith(
          message: '请先载入盒子最新版本，或保留当前本机草稿。',
          messageIsError: true,
        ),
      );
      return;
    }
    final previous =
        state.detail?.decision ??
        UserDecision(
          fileId: decision.fileId,
          keepState: KeepStateWireValue.fromWire(state.detail?.photo.summary.keepState),
          userTags: state.detail?.userTags ?? const [],
          updatedAt: DateTime.now(),
          version: state.detail?.photo.summary.version,
        );
    _emitIfOpen(state.copyWith(saving: true));
    try {
      final receipt = await _saveWithReceipt(
        decision,
        projectId: projectId,
      );
      if (receipt.conflict) {
        final current = state.detail;
        _emitIfOpen(
          state.copyWith(
            detail: current == null ? null : _withDecision(current, decision),
            saving: false,
            conflict: true,
            pendingConflictDecision: decision,
          ),
        );
        return;
      }
      final accepted = receipt.authoritativeDecision ?? decision;
      final undo = ReviewUndoEntry(before: previous, after: accepted, confirmed: !receipt.queued && receipt.authoritativePhoto != null);
      final updated = await _detailAfterSave(receipt, accepted);
      _emitIfOpen(
        state.copyWith(
          detail: updated,
          saving: false,
          message: receipt.queued ? receipt.message : successMessage,
          messageIsError: false,
          undoEntry: undo,
        ),
      );
    } catch (error) {
      _emitIfOpen(
        state.copyWith(
          saving: false,
          message: error is ProjectWriteBlocked
              ? '当前项目有待处理的逐鸟修改，请先完成同步或撤销'
              : error is ProtocolCompatibilityException
              ? '照片缺少有效版本，请刷新后重试'
              : '保存失败，请稍后重试',
          messageIsError: true,
          error: error,
        ),
      );
    }
  }

  Future<void> undo() async {
    final entry = state.undoEntry;
    if (isClosed || !_currentOwner || state.loading || state.saving || state.conflict || entry == null) return;
    if (_activeId != entry.after.fileId || state.detail?.photo.summary.id != entry.after.fileId || entry.before.fileId != entry.after.fileId) return;
    final currentVersion = state.detail?.decision?.version ?? state.detail?.photo.summary.version ?? entry.after.version;
    if (entry.after.version != null && currentVersion != entry.after.version) {
      _emitIfOpen(state.copyWith(clearUndo: true, message: '照片已更新，请重新核对修改记录', messageIsError: true));
      return;
    }
    final desired = _decisionWithVersion(entry.before, currentVersion);
    _emitIfOpen(state.copyWith(saving: true));
    try {
      final receipt = await _saveWithReceipt(
        desired,
        projectId: projectId,
      );
      if (receipt.conflict) {
        final current = state.detail;
        _emitIfOpen(
          state.copyWith(
            detail: current == null ? null : _withDecision(current, desired),
            saving: false,
            conflict: true,
            pendingConflictDecision: desired,
          ),
        );
        return;
      }
      final accepted = receipt.authoritativeDecision ?? desired;
      final updated = await _detailAfterSave(receipt, accepted);
      _emitIfOpen(state.copyWith(detail: updated, saving: false, message: '已撤销最近一次修改', messageIsError: false, clearUndo: true));
    } catch (error) {
      _emitIfOpen(state.copyWith(saving: false, message: '撤销失败，请稍后重试', messageIsError: true, error: error));
    }
  }

  Future<String> undoConfirmed(ReviewUndoEntry entry) async {
    final repository = _repository;
    if (isClosed || !_currentOwner || state.loading || state.saving || state.conflict || state.detail?.photo.summary.id != entry.after.fileId || repository is! PhotoUndoWriter) {
      throw const ReviewUndoUnavailable('最近修改已变化，请重新核对修改记录');
    }
    final writer = repository as PhotoUndoWriter;
    if (state.undoEntry != entry && writer.recentPhotoUndo(entry.after.fileId, projectId: projectId) != entry) throw const ReviewUndoUnavailable('缺少这项修改的确认记录');
    _emitIfOpen(state.copyWith(saving: true));
    try {
      final receipt = await writer.undoConfirmedReview(entry, projectId: projectId);
      final accepted = receipt.authoritativeDecision;
      if (accepted != null) {
        final updated = await _detailAfterSave(receipt, accepted);
        _emitIfOpen(state.copyWith(detail: updated, saving: false, clearUndo: true));
        return '已撤销最近一次修改';
      }
      _emitIfOpen(state.copyWith(saving: false, clearUndo: receipt.queued));
      return receipt.message ?? '暂时无法确认撤销结果';
    } catch (_) {
      _emitIfOpen(state.copyWith(saving: false));
      rethrow;
    }
  }

  Future<void> restoreAiSpecies() async {
    final detail = state.detail;
    final current = detail?.decision;
    final repository = _repository;
    if (isClosed || state.saving || state.conflict || current == null || (current.userSpecies?.trim().isNotEmpty != true && current.userSpeciesId?.isNotEmpty != true)) return;
    if (repository is! AiSpeciesRestorer) {
      _emitIfOpen(state.copyWith(message: '当前来源暂不支持恢复 AI 鸟种', messageIsError: true));
      return;
    }
    _emitIfOpen(state.copyWith(saving: true));
    try {
      final receipt = await (repository as AiSpeciesRestorer).restoreAiSpecies(current, projectId: projectId);
      if (receipt.conflict) {
        final latest = await _refreshedDetail(current.fileId);
        _emitIfOpen(state.copyWith(detail: latest, saving: false, conflict: true, pendingConflictDecision: current, clearUndo: true, message: '盒子内容已变化，已重新读取；请核对最新内容后再操作。', messageIsError: true));
        return;
      }
      final accepted = receipt.authoritativeDecision ?? UserDecision(fileId: current.fileId, keepState: current.keepState, userScore: current.userScore, userTags: current.userTags, version: current.version);
      _emitIfOpen(
        state.copyWith(
          detail: await _detailAfterSave(receipt, accepted),
          saving: false,
          message: receipt.queued ? receipt.message : '已恢复 AI 鸟种，其他审阅信息保持不变',
          messageIsError: false,
          undoEntry: ReviewUndoEntry(before: current, after: accepted, confirmed: !receipt.queued && receipt.authoritativePhoto != null),
        ),
      );
    } catch (error) {
      _emitIfOpen(state.copyWith(saving: false, message: '恢复未完成，请刷新后重试', messageIsError: true, error: error));
    }
  }

  Future<void> useRemote(String fileId) async {
    if (isClosed || state.saving) return;
    _emitIfOpen(state.copyWith(saving: true));
    try {
      final repository = _repository;
      if (repository is RemoteReviewConflictResolver) {
        await (repository as RemoteReviewConflictResolver).acceptRemoteDecision(
          fileId,
          projectId: projectId,
        );
      }
      final remote = await _repository.detail(fileId);
      _emitIfOpen(
        state.copyWith(
          detail: remote,
          saving: false,
          clearConflict: true,
          clearUndo: true,
          message: '已使用盒子中的最新内容',
          messageIsError: false,
        ),
      );
      _dataChanges?.publish(
        {AppDataResource.photos, AppDataResource.batches},
        reason: 'photo_review_remote_accepted',
      );
    } catch (error) {
      _emitIfOpen(
        state.copyWith(
          saving: false,
          message: '无法获取盒子中的最新内容，请稍后重试',
          messageIsError: true,
          error: error,
        ),
      );
    }
  }

  Future<void> keepLocal() async {
    _emitIfOpen(
      state.copyWith(
        message: '本机草稿已保留，但尚未写入盒子。载入盒子最新版本前不会再次提交。',
        messageIsError: false,
      ),
    );
  }

  Future<ReviewSaveReceipt> _saveWithReceipt(
    UserDecision decision, {
    String? projectId,
  }) async {
    final repository = _repository;
    if (repository is AuthoritativeReviewWriter) {
      return (repository as AuthoritativeReviewWriter).saveAuthoritative(
        decision,
        projectId: projectId,
      );
    }
    return ReviewSaveReceipt.fromLegacy(
      await repository.save(decision, projectId: projectId),
    );
  }

  Future<ReviewDetail?> _detailAfterSave(
    ReviewSaveReceipt receipt,
    UserDecision decision,
  ) async {
    final authoritativePhoto = receipt.authoritativePhoto;
    final current = state.detail;
    if (authoritativePhoto != null && current != null) {
      return ReviewDetail(
        photo: PhotoDetail(
          summary: authoritativePhoto.copyWith(
            keepState: decision.keepState.wireValue,
          ),
          subjects: current.photo.subjects,
          tags: current.photo.tags,
          exif: current.photo.exif,
        ),
        decision: decision,
        history: current.history,
      );
    }
    final refreshed = await _refreshedDetail(decision.fileId);
    return refreshed == null ? null : _withDecision(refreshed, decision);
  }

  UserDecision _decisionWithVersion(
    UserDecision decision,
    int? version,
  ) => UserDecision(
    fileId: decision.fileId,
    keepState: decision.keepState,
    userScore: decision.userScore,
    userSpeciesId: decision.userSpeciesId,
    userSpecies: decision.userSpecies,
    userTags: decision.userTags,
    updatedAt: DateTime.now(),
    version: version,
  );

  Future<ReviewDetail?> _refreshedDetail(String fileId) async {
    try {
      return await _repository.detail(fileId);
    } catch (_) {
      return state.detail;
    }
  }

  @override
  Future<void> close() async {
    _loadGeneration++;
    await _refreshSubscription?.cancel();
    await _changeSubscription?.cancel();
    await super.close();
  }

  ReviewDetail _withDecision(ReviewDetail detail, UserDecision decision) {
    final remoteDecision = detail.decision;
    final effectiveDecision = UserDecision(
      fileId: decision.fileId,
      keepState: decision.keepState,
      userScore: decision.userScore,
      userSpeciesId: decision.userSpeciesId,
      userSpecies: decision.userSpecies,
      userTags: decision.userTags,
      updatedAt: decision.updatedAt ?? remoteDecision?.updatedAt,
      version: remoteDecision?.version ?? decision.version,
    );
    final photo = detail.photo;
    final hasManualSpecies = decision.userSpecies?.trim().isNotEmpty == true || decision.userSpeciesId?.trim().isNotEmpty == true;
    return ReviewDetail(
      photo: PhotoDetail(
        summary: PhotoSummary.fromJson({
          ...photo.summary.toJson(),
          'keep_state': decision.keepState.wireValue,
          'user_species_id': decision.userSpeciesId,
          'user_species': decision.userSpecies,
          // 保存后立刻按新决定标来源，否则本页还会显示「AI 建议」和把握档。
          'species_source': hasManualSpecies ? 'human' : (photo.summary.recognition == null ? 'none' : 'ai'),
        }),
        subjects: photo.subjects,
        tags: photo.tags,
        exif: photo.exif,
      ),
      decision: effectiveDecision,
      history: detail.history,
    );
  }
}
