import 'dart:async';
import '../domain/multi_bird_actions.dart';

/// Transport wakes this service; only the authenticated repository determines
/// whether a box can be used. Queue replay never uses the legacy photo enum.
class MultiBirdSyncService {
  MultiBirdSyncService(this.actions, {required Stream<void> sessions, required Stream<void> transports, required Stream<void> refreshes, required Stream<void> legacyChanges, this.onApplied, DateTime Function()? now})
    : _wakeups = [sessions, transports, refreshes, legacyChanges, actions.decisionChanges],
      _now = now ?? DateTime.now;
  final MultiBirdOfflineActions actions;
  final List<Stream<void>> _wakeups;
  final DateTime Function() _now;
  final Future<void> Function()? onApplied;
  final _subscriptions = <StreamSubscription<void>>[];
  Timer? _timer;
  bool _closed = false, _again = false, _forceAgain = false;
  Future<MultiBirdSyncReport>? _running;
  void start() {
    if (_closed || _subscriptions.isNotEmpty) return;
    for (final stream in _wakeups) {
      _subscriptions.add(stream.listen((_) => _request()));
    }
    _request();
  }

  void _request() {
    unawaited(synchronize().then<void>((_) {}, onError: (Object _, StackTrace _) {}));
  }

  Future<MultiBirdSyncReport> synchronize({bool force = false}) {
    if (_closed) return Future.value(const MultiBirdSyncReport());
    if (_running != null) {
      _again = true;
      _forceAgain |= force;
      return _running!;
    }
    late final Future<MultiBirdSyncReport> task;
    task = _drain(force).whenComplete(() {
      if (identical(_running, task)) _running = null;
      if (_again && !_closed) {
        _again = false;
        _schedule(_now().add(const Duration(milliseconds: 100)));
      }
    });
    _running = task;
    return task;
  }

  Future<MultiBirdSyncReport> _drain(bool force) async {
    var report = const MultiBirdSyncReport(), passes = 0, applied = 0;
    try {
      do {
        _again = false;
        final requestedForce = force || _forceAgain;
        _forceAgain = false;
        force = false;
        report = await actions.synchronizeDecisions(force: requestedForce);
        applied += report.applied;
        if (_closed) return report;
        if (report.applied > 0) await onApplied?.call();
      } while (_again && ++passes < 2 && !_closed);
      _schedule(report.nextRetryAt);
      return MultiBirdSyncReport(applied: applied, remaining: report.remaining, conflicts: report.conflicts, nextRetryAt: report.nextRetryAt);
    } catch (_) {
      _schedule(actions.canSynchronizeDecisions ? _now().add(const Duration(seconds: 30)) : null);
      rethrow;
    }
  }

  void _schedule(DateTime? at) {
    _timer?.cancel();
    _timer = null;
    if (_closed || at == null || !actions.canSynchronizeDecisions) return;
    final delay = at.difference(_now());
    _timer = Timer(delay.isNegative ? const Duration(milliseconds: 100) : delay, _request);
  }

  Future<void> dispose() async {
    _closed = true;
    _timer?.cancel();
    await Future.wait(_subscriptions.map((s) => s.cancel()));
    _subscriptions.clear();
    await _running?.then<void>((_) {}, onError: (Object _, StackTrace _) {});
  }
}
