import 'dart:async';

import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../domain/multi_bird_models.dart';
import '../domain/multi_bird_repository.dart';

enum MultiBirdDetailPhase { loading, ready, unsupported, unavailable, failed, sessionChanged }

class MultiBirdDetailState {
  const MultiBirdDetailState({this.phase = MultiBirdDetailPhase.loading, this.result, this.selectedId, this.error, this.showBoxes = true, this.detailsExpanded = false});
  final MultiBirdDetailPhase phase;
  final MultiBirdReadResult? result;
  final String? selectedId;
  final Object? error;
  final bool showBoxes, detailsExpanded;
  MultiBirdSnapshot? get snapshot => result?.snapshot;
  MultiBirdSubject? get selected => selectedId == null ? null : snapshot?.subject(selectedId!);
  MultiBirdDetailState controls({String? selectedId, bool? showBoxes, bool? detailsExpanded}) => MultiBirdDetailState(
    phase: phase,
    result: result,
    selectedId: selectedId ?? this.selectedId,
    error: error,
    showBoxes: showBoxes ?? this.showBoxes,
    detailsExpanded: detailsExpanded ?? this.detailsExpanded,
  );
}

/// Read-only page state. Selection never mutates the snapshot or photo review.
class MultiBirdDetailCubit extends Cubit<MultiBirdDetailState> {
  MultiBirdDetailCubit(
    this.repository, {
    required this.projectId,
    required this.fileId,
    required this.photoVersion,
    this.ownerDeviceId,
    this.isCurrent,
    bool showBoxes = true,
    Stream<AppDataChange>? changes,
    Stream<void>? refreshes,
    Stream<String?>? devices,
  }) : super(MultiBirdDetailState(showBoxes: showBoxes)) {
    _changes = changes?.listen((change) {
      if (_affects(change)) unawaited(load(forceRefresh: true, silent: true));
    });
    _refreshes = refreshes?.listen((_) => unawaited(load(forceRefresh: true, silent: true)));
    _devices = devices?.listen((device) {
      if (ownerDeviceId != null && device != ownerDeviceId) {
        _generation++;
        if (!isClosed) emit(MultiBirdDetailState(phase: MultiBirdDetailPhase.sessionChanged, showBoxes: state.showBoxes));
      }
    });
  }
  final MultiBirdRepository repository;
  final String projectId, fileId;
  int? photoVersion;
  final String? ownerDeviceId;
  final bool Function()? isCurrent;
  StreamSubscription<AppDataChange>? _changes;
  StreamSubscription<void>? _refreshes;
  StreamSubscription<String?>? _devices;
  int _generation = 0;
  MultiBirdDetailState? _lastReady;

  bool _affects(AppDataChange change) {
    bool owned(String device, String project) => project == projectId && (ownerDeviceId == null || device == ownerDeviceId);
    if (change is ProjectFilesChanged) return owned(change.deviceId, change.projectId);
    if (change is RecognitionFactsChanged) return owned(change.deviceId, change.projectId) && change.fileIds.contains(fileId);
    if (change is AnalysisCompleted) return owned(change.deviceId, change.projectId);
    if (change is ReviewDecisionChanged) return change.projectId != null && owned(change.deviceId, change.projectId!) && change.fileId == fileId;
    if (change is BatchReviewDecisionChanged) return owned(change.deviceId, change.projectId);
    return change.affects(AppDataResource.cache);
  }

  Future<void> load({bool forceRefresh = false, bool silent = false}) async {
    if (isClosed || state.phase == MultiBirdDetailPhase.sessionChanged) return;
    final generation = ++_generation;
    final old = state;
    final previous = old.snapshot == null ? _lastReady : old;
    bool current() => !isClosed && generation == _generation;
    if (!silent || old.snapshot == null) {
      emit(MultiBirdDetailState(showBoxes: old.showBoxes, detailsExpanded: old.detailsExpanded));
    }
    try {
      final result = await repository.read(projectId, fileId, forceRefresh: forceRefresh, expectedPhotoVersion: photoVersion);
      if (!current()) return;
      if (isCurrent?.call() == false) {
        emit(MultiBirdDetailState(phase: MultiBirdDetailPhase.sessionChanged, showBoxes: old.showBoxes));
        return;
      }
      final snapshot = result.snapshot;
      final sameRevision = previous?.snapshot?.revision == snapshot?.revision;
      final selected = sameRevision && previous?.selectedId != null && snapshot?.subject(previous!.selectedId!) != null ? previous!.selectedId : snapshot?.primarySubjectId;
      final next = MultiBirdDetailState(
        phase: result.source == MultiBirdReadSource.unsupported
            ? MultiBirdDetailPhase.unsupported
            : snapshot == null
            ? MultiBirdDetailPhase.unavailable
            : MultiBirdDetailPhase.ready,
        result: result,
        selectedId: selected,
        showBoxes: old.showBoxes,
        detailsExpanded: old.detailsExpanded,
      );
      if (snapshot != null) _lastReady = next;
      emit(next);
    } catch (error) {
      if (!current()) return;
      emit(
        MultiBirdDetailState(
          phase: isCurrent?.call() == false ? MultiBirdDetailPhase.sessionChanged : MultiBirdDetailPhase.failed,
          error: error,
          showBoxes: old.showBoxes,
          detailsExpanded: old.detailsExpanded,
        ),
      );
    }
  }

  void select(String id) {
    if (!isClosed && state.phase == MultiBirdDetailPhase.ready && state.snapshot?.subject(id) != null) {
      final next = state.controls(selectedId: id);
      _lastReady = next;
      emit(next);
    }
  }

  void updatePhotoVersion(int? value) {
    if (value == photoVersion) return;
    photoVersion = value;
    unawaited(load(forceRefresh: true));
  }

  void setBoxes(bool value) {
    if (!isClosed) emit(state.controls(showBoxes: value));
  }

  void setDetails(bool value) {
    if (!isClosed) emit(state.controls(detailsExpanded: value));
  }

  @override
  Future<void> close() async {
    _generation++;
    await _changes?.cancel();
    await _refreshes?.cancel();
    await _devices?.cancel();
    await super.close();
  }
}
