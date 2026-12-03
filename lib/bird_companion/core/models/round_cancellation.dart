/// App confirmation state, separate from the persisted AI job cancellation.
enum RoundCancellationState { unsupported, noRecord, stopping, confirmed, unconfirmed }

extension RoundCancellationPresentation on RoundCancellationState {
  String get label => switch (this) {
    RoundCancellationState.unsupported => '整轮停止无法确认',
    RoundCancellationState.noRecord => '尚无整轮停止记录',
    RoundCancellationState.stopping => '正在停止本轮处理',
    RoundCancellationState.confirmed => '本轮已安全停止',
    RoundCancellationState.unconfirmed => '停止结果待确认',
  };

  String get description => switch (this) {
    RoundCancellationState.unsupported => 'AI 子任务已取消；盒子暂不支持确认关联处理是否停止，请手动核对。',
    RoundCancellationState.noRecord => 'AI 子任务已取消，尚未查询到本轮停止记录，请核对原任务。',
    RoundCancellationState.stopping => '盒子正在等待本轮关联处理安全退出，已完成成果和原片会保留。',
    RoundCancellationState.confirmed => '本轮关联处理已安全停止，已完成成果和原片保留。',
    RoundCancellationState.unconfirmed => '整轮停止结果暂时无法确认，请重新核对。',
  };

  bool get canPoll => this == RoundCancellationState.stopping || this == RoundCancellationState.unconfirmed;

  static RoundCancellationState? parse(Object? value) {
    if (value == null) return null;
    return RoundCancellationState.values.where((state) => state.name == value).firstOrNull ?? RoundCancellationState.unconfirmed;
  }
}

/// The first observation starts the budget. A server refreshing updated_at
/// cannot extend it forever; manual reads remain available after it expires.
final class CancellationPollWindow {
  CancellationPollWindow({this.budget = const Duration(seconds: 90), DateTime Function()? clock}) : clock = clock ?? DateTime.now;
  final Duration budget;
  final DateTime Function() clock;
  final _started = <String, DateTime>{};

  bool shouldPoll(String id, {required bool pending, required bool pollable}) {
    if (!pending) {
      _started.remove(id);
      return false;
    }
    if (!pollable) return false;
    final now = clock();
    final first = _started.putIfAbsent(id, () => now);
    return now.difference(first) < budget;
  }

  void reset() => _started.clear();
}
