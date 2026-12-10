import 'package:flutter/foundation.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import '../domain/multi_bird_actions.dart';
import '../domain/multi_bird_models.dart';
import '../domain/multi_bird_repository.dart';

enum MultiBirdEditPhase { editing, saving, queued, uncertain, conflict, blocked, saved }

class MultiBirdEditController extends ChangeNotifier {
  MultiBirdEditController({required this.repository, required this.actions, required this.snapshot, required this.subjectId, this.isCurrent}) {
    draft = subject.displaySpecies ?? '';
    speciesId = subject.humanDecision.hasOverride ? subject.humanDecision.speciesId : subject.classification.candidates.firstOrNull?.speciesId;
    try {
      final pending = actions.pendingDecision(snapshot.projectId, snapshot.fileId);
      if (pending != null) {
        intent = pending.intent;
        snapshot = pending.intent.baseline;
        subjectId = pending.intent.subjectId;
        draft = pending.intent.species ?? '';
        speciesId = pending.intent.speciesId;
        phase = pending.delivery == MultiBirdDelivery.unsent
            ? MultiBirdEditPhase.queued
            : pending.rejected
            ? MultiBirdEditPhase.conflict
            : MultiBirdEditPhase.uncertain;
        message = pending.delivery == MultiBirdDelivery.unsent
            ? '修改仅保存在本机，连接原盒子后会自动同步。'
            : pending.rejected
            ? '上次修改未提交，请载入最新结果后重新确认。'
            : pending.receipt == null
            ? '上次请求结果待确认，请用原请求重试。'
            : '盒子已确认修改，请继续更新本机显示。';
        dirty = true;
      }
    } catch (_) {
      phase = MultiBirdEditPhase.blocked;
      message = '本机逐鸟请求记录暂不可用，请保留资料后重试。';
    }
  }
  final MultiBirdRepository repository;
  final MultiBirdActions actions;
  final bool Function()? isCurrent;
  MultiBirdSnapshot snapshot;
  String subjectId;
  MultiBirdSubject get subject => snapshot.subject(subjectId)!;
  String draft = '';
  String? speciesId, message;
  bool dirty = false, invalidated = false, _closed = false;
  bool queuedSaved = false;
  MultiBirdOfflineActions? get offline => actions is MultiBirdOfflineActions ? actions as MultiBirdOfflineActions : null;
  MultiBirdEditPhase phase = MultiBirdEditPhase.editing;
  MultiBirdDecisionIntent? intent;
  MultiBirdDecisionResult? result;
  bool get busy => phase == MultiBirdEditPhase.saving;
  bool get editable => phase == MultiBirdEditPhase.editing && !invalidated;
  void _notify() {
    if (!_closed) notifyListeners();
  }

  bool _current() => !_closed && !invalidated && isCurrent?.call() != false;
  void invalidate() {
    invalidated = true;
    phase = MultiBirdEditPhase.blocked;
    message = '连接已变化，请返回原盒子的照片重新打开。草稿和原请求不会转交给其他盒子。';
    _notify();
  }

  void change(String value, {String? id}) {
    if (!editable) return;
    draft = value;
    speciesId = id;
    dirty = true;
    message = null;
    _notify();
  }

  Future<void> save({bool restoreAi = false}) async {
    if (busy || phase == MultiBirdEditPhase.saved || !_current()) {
      if (!_closed && !_current()) invalidate();
      return;
    }
    if (phase != MultiBirdEditPhase.editing && phase != MultiBirdEditPhase.uncertain && phase != MultiBirdEditPhase.queued) return;
    if (intent == null) {
      try {
        intent = MultiBirdDecisionIntent(baseline: snapshot, subjectId: subjectId, speciesId: restoreAi ? null : speciesId, species: restoreAi ? null : draft.trim());
      } catch (_) {
        message = '请输入 1–256 个字符的鸟种名称。';
        _notify();
        return;
      }
    }
    phase = MultiBirdEditPhase.saving;
    message = null;
    _notify();
    try {
      if (offline != null && _pending() == null) await offline!.queueDecision(intent!);
      if (offline != null && !offline!.canSynchronizeDecisions) {
        final pending = _pending();
        if (pending?.delivery == MultiBirdDelivery.unsent) {
          phase = MultiBirdEditPhase.queued;
          queuedSaved = true;
          dirty = false;
          message = '修改已保存在本机，连接原盒子后自动同步。';
          _notify();
          return;
        }
      }
      final accepted = await actions.submitDecision(intent!);
      if (!_current()) {
        if (!_closed) invalidate();
        return;
      }
      result = accepted;
      phase = MultiBirdEditPhase.saved;
      dirty = false;
    } catch (error) {
      if (!_current()) {
        if (!_closed) invalidate();
        return;
      }
      MultiBirdPendingWrite? pending;
      try {
        pending = actions.pendingDecision(snapshot.projectId, snapshot.fileId);
      } catch (_) {
        phase = MultiBirdEditPhase.uncertain;
        message = '原请求记录暂不可读，结果尚未确认。请保留本机资料，只能重试原请求。';
        _notify();
        return;
      }
      if (pending?.delivery == MultiBirdDelivery.unsent) {
        phase = MultiBirdEditPhase.queued;
        queuedSaved = true;
        dirty = false;
        message = '修改已保存在本机，等待连接原盒子后同步。';
      } else if (pending?.rejected == true) {
        phase = MultiBirdEditPhase.conflict;
        message = error is ApiException && (error.code == 'REVISION_CHANGED' || error.statusCode == 410) ? '识别结果已变化，草稿保留；请载入最新结果核对目标。' : '修改未提交，版本或目标状态已变化。请载入最新结果后重新确认草稿。';
      } else if (pending != null) {
        phase = MultiBirdEditPhase.uncertain;
        message = pending.receipt != null ? '盒子已确认修改，本机显示尚未更新。请继续更新显示，不会重复写入。' : '保存结果尚未确认。请重试原请求，不能修改内容后直接再次提交。';
      } else {
        intent = null;
        phase = MultiBirdEditPhase.editing;
        message = error is MultiBirdWriteUnavailable
            ? error.message
            : error is MultiBirdSessionUnavailable
            ? '请先连接盒子；本批不进行离线提交。'
            : '保存前检查未通过，请检查连接后重试。';
      }
    }
    _notify();
  }

  MultiBirdPendingWrite? _pending() {
    try {
      return actions.pendingDecision(snapshot.projectId, snapshot.fileId);
    } catch (_) {
      return null;
    }
  }

  Future<void> refreshConflict() async {
    if (phase != MultiBirdEditPhase.conflict || !_current()) return;
    phase = MultiBirdEditPhase.saving;
    _notify();
    try {
      final fresh = await repository.read(snapshot.projectId, snapshot.fileId, forceRefresh: true);
      if (!_current()) {
        if (!_closed) invalidate();
        return;
      }
      final next = fresh.snapshot;
      if (fresh.source != MultiBirdReadSource.remote || next == null) throw const MultiBirdWriteUnavailable('需要在线取得最新识别结果');
      if (next.revision != snapshot.revision || next.subject(subjectId)?.classification.canEditSpecies != true) {
        phase = MultiBirdEditPhase.blocked;
        message = '识别已重跑或旧目标已不可编辑。草稿保留，请返回照片重新选择目标；不会按编号迁移修改。';
      } else {
        await actions.clearRejectedDecision(intent!);
        if (!_current()) {
          if (!_closed) invalidate();
          return;
        }
        snapshot = next;
        intent = null;
        phase = MultiBirdEditPhase.editing;
        message = '已载入最新版本，草稿仍保留。请核对当前目标及盒子结果，再点击保存。';
      }
    } catch (_) {
      if (_current()) {
        phase = MultiBirdEditPhase.conflict;
        message = '暂时无法取得最新结果，草稿和原请求已保留。';
      } else if (!_closed) {
        invalidate();
        return;
      }
    }
    _notify();
  }

  bool get canDiscardRejected => !busy && !invalidated && _pending()?.rejected == true;
  bool get hasConfirmedReceipt => _pending()?.receipt != null;
  bool get canCancelQueued => offline != null && !busy && !invalidated && _pending()?.delivery == MultiBirdDelivery.unsent;
  Future<bool> cancelQueued() async {
    if (!canCancelQueued || !_current()) return false;
    try {
      await offline!.cancelDecision(intent!);
      if (!_current()) return false;
      dirty = false;
      return true;
    } catch (_) {
      message = '请求状态已变化，请先确认同步结果。';
      _notify();
      return false;
    }
  }

  Future<bool> discardRejected() async {
    if (!canDiscardRejected || !_current()) return false;
    try {
      await actions.clearRejectedDecision(intent!);
      if (!_current()) return false;
      dirty = false;
      return true;
    } catch (_) {
      message = '无法清除旧草稿，请稍后重试。';
      _notify();
      return false;
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
