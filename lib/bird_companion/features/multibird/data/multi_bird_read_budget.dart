import 'dart:async';
import '../domain/multi_bird_repository.dart';

/// App safeguards, independent of the model's negotiated target limit.
class MultiBirdReadBudget {
  const MultiBirdReadBudget({this.concurrentReads = 4, this.snapshotEntries = 48, this.summaryEntries = 512, this.cacheEntries = 512, this.cacheBytes = 16 * 1024 * 1024});
  final int concurrentReads, snapshotEntries, summaryEntries, cacheEntries, cacheBytes;
  void validate() {
    if ([concurrentReads, snapshotEntries, summaryEntries, cacheEntries, cacheBytes].any((n) => n < 1)) throw ArgumentError('多鸟读取预算必须为正数');
  }
}

class MultiBirdReadLimiter {
  MultiBirdReadLimiter(this.limit);
  final int limit;
  int active = 0, peak = 0;
  final _waiting = <({Completer<void> gate, bool Function() current})>[];
  int get queued => _waiting.length;
  Future<T> run<T>(bool Function() current, Future<T> Function() read) async {
    final gate = Completer<void>();
    _waiting.add((gate: gate, current: current));
    drain();
    await gate.future;
    try {
      if (!current()) throw const MultiBirdSessionChanged();
      return await read();
    } finally {
      active--;
      drain();
    }
  }

  void drain() {
    for (final entry in _waiting.toList()) {
      if (!entry.current()) {
        _waiting.remove(entry);
        entry.gate.completeError(const MultiBirdSessionChanged());
      } else if (active < limit) {
        _waiting.remove(entry);
        active++;
        if (active > peak) peak = active;
        entry.gate.complete();
      }
    }
  }
}
