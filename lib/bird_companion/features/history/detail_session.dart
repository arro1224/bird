import 'dart:async';

import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'history_api.dart';

/// Only the foreground detail route owns the viewer for an authenticated client.
class DetailSession {
  DetailSession(this.api, {required this.reload, required this.notice, required this.visible});
  final HistoryApi api;
  final void Function(String id) reload;
  final void Function(String message) notice;
  final bool Function() visible;
  static final _owners = Expando<DetailSession>();
  static final _writes = Expando<Future<void>>();
  static const _stable = Duration(milliseconds: 550);
  String? _path, _file, _failure;
  int? _authGeneration;
  int _sequence = 0, _generation = 0, _attempt = 0, _resync = 0;
  bool _synced = false;
  bool _active = false, _missing = false, _seen = false, _sent = false, _busy = false, _reloaded = false;
  Timer? _timer;
  bool _owns(int epoch) => epoch == _generation && _owners[api.client] == this;
  Payload get _body => {'sequence': _sequence, 'file_id': _file};

  void show(String id) {
    if (_owners[api.client] != this || _authGeneration != api.client.sessionGeneration) _path = null;
    _owners[api.client] = this;
    _file = id;
    _seen = _missing = _reloaded = false;
    _resync = 0;
    _update();
  }

  void close() {
    _timer?.cancel();
    _file = null;
    if (_owners[api.client] == this) _update();
  }

  void _update() {
    _timer?.cancel();
    _synced = _active = _busy = _sent = false;
    _attempt = 0;
    _failure = null;
    final epoch = ++_generation;
    final client = api.client;
    _writes[client] = (_writes[client] ?? Future<void>.value()).then((_) async {
      if (!_owns(epoch)) return;
      try {
        if (_authGeneration != client.sessionGeneration) _path = null;
        if (_path == null) {
          if (_file == null) return;
          final open = await api.call('detail-sessions', body: {});
          _authGeneration = client.sessionGeneration;
          _sequence = amount(open['sequence']) ?? (throw const FormatException());
          _path = 'detail-sessions/${segment(open["viewer_id"])}';
        }
        if (!_owns(epoch)) return;
        _sequence++;
        final response = await api.call('$_path/current', body: _body, put: true);
        if (!_owns(epoch)) return;
        if ((response.containsKey('sequence') && response['sequence'] != _sequence) || (response.containsKey('file_id') && response['file_id'] != _file)) {
          _reopen(epoch);
          return;
        }
        if (_file != null) {
          _synced = true;
          _schedule(epoch, _stable);
        }
      } catch (e) {
        await _handle(epoch, e);
      } finally {
        if (_owns(epoch) && _file == null) _owners[client] = null;
      }
    });
  }

  void missing(String id) {
    if (id != _file || _seen || _missing) return;
    if (_reloaded) {
      _missing = true;
      _stop('大图仍不可用，请稍后重试');
      return;
    }
    _missing = true;
    notice(_failure ?? '正在准备大图…');
    _drive(_generation);
  }

  void presented(String id) {
    if (id != _file || _seen) return;
    _seen = true;
    _missing = false;
    if (_synced) _schedule(_generation, _stable);
  }

  void retry() {
    if (_file == null || !_owns(_generation)) return;
    _resync = 0;
    if (!_missing) {
      reload(_file!);
      return;
    }
    _reloaded = false;
    notice('正在准备大图…');
    _path = null;
    _update();
  }

  void _schedule(int epoch, Duration delay) {
    _timer?.cancel();
    _active = false;
    _timer = Timer(delay, () {
      if (!_owns(epoch) || _file == null) return;
      _active = true;
      _drive(epoch);
    });
  }

  Future<void> _drive(int epoch) async {
    if (!_owns(epoch) || !_synced || !_active || _busy || _file == null || _sent || (!_missing && !_seen)) return;
    if (_authGeneration != api.client.sessionGeneration) {
      _reopen(epoch);
      return;
    }
    if (!visible()) {
      _schedule(epoch, _stable);
      return;
    }
    final viewing = _seen;
    _busy = true;
    try {
      final r = await api.call('$_path/${viewing ? "viewed" : "prepare"}', body: _body);
      if (!_owns(epoch) || _file == null) return;
      if (viewing) {
        _sent = true;
        return;
      }
      if (_seen) return;
      if ((r.containsKey('sequence') && r['sequence'] != _sequence) || (r.containsKey('file_id') && r['file_id'] != _file)) {
        _reopen(epoch);
        return;
      }
      final status = r['reason_code'] ?? r['reason'] ?? r['status'] ?? r['state'] ?? r['prepare_status'];
      if (status == 'ready' || r['ready'] == true) {
        if (!_reloaded) {
          _reloaded = true;
          _missing = false;
          reload(_file!);
        } else {
          _stop('大图仍不可用，请稍后重试');
        }
      } else {
        _status(epoch, status);
      }
    } catch (e) {
      if (!_seen || viewing) await _handle(epoch, e);
    } finally {
      if (_owns(epoch)) {
        _busy = false;
        if (!viewing && _seen && _active) _schedule(epoch, _stable);
      }
    }
  }

  void _status(int epoch, Object? status) {
    if (const {'session_expired', 'detail_session_expired', 'detail_sequence_stale'}.contains(status)) {
      _reopen(epoch);
      return;
    }
    if (const {'queued', 'cooldown', 'publication_recovery', 'detail_not_stable', 'preparing', 'pending', 'running'}.contains(status) && _attempt < 5) {
      _schedule(epoch, Duration(milliseconds: 600 << (_attempt++).clamp(0, 3)));
      return;
    }
    _stop(switch (status) {
      'cache_source_unavailable' => '盒子预览已清理，请插回对应相机卡',
      'cache_source_changed' || 'cache_capacity_blocked' || 'queue_full' || 'publication_recovery' => reasonText(status),
      _ => '暂时无法准备大图，请稍后重试',
    });
  }

  void _reopen(int epoch) {
    if (!_owns(epoch) || _file == null) return;
    if (_resync++ >= 1) {
      _stop('请重新打开照片');
      return;
    }
    _path = null;
    _update();
  }

  Future<void> _handle(int epoch, Object error) async {
    if (!_owns(epoch) || _file == null) return;
    if (error is ApiException) {
      if (error.isTransportFailure) {
        if (_path != null && _attempt++ < 2) {
          try {
            final actual = await api.call(_path!);
            if (!_owns(epoch) || _file == null) return;
            if (actual['sequence'] == _sequence && actual['file_id'] == _file) {
              _synced = true;
              _schedule(epoch, _stable);
              return;
            }
            _reopen(epoch);
            return;
          } catch (_) {
            if (!_owns(epoch)) return;
          }
        }
        _stop('连接中断，请重新连接盒子');
        return;
      }
      _status(epoch, error.details['reason_code'] ?? error.details['reason'] ?? error.code);
    } else {
      _stop('暂时无法连接盒子，请检查连接');
    }
  }

  void _stop(String message) {
    _failure = message;
    if (_missing && !_seen) notice(message);
  }
}
