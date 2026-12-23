import 'dart:convert';
import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/connection/domain/request_id_factory.dart';
import 'package:flutter/services.dart';

typedef Payload = Map<String, dynamic>;
Payload objectOf(Object? value) => value is Map ? Map<String, dynamic>.from(value) : {};
List<Payload> rows(Object? value) => value is List ? value.map((v) => v is String ? <String, dynamic>{'project_id': v} : objectOf(v)).toList() : [];
String? validId(Object? id) => id is String && id.isNotEmpty && id.length <= 200 && id.trim() == id && id != '.' && id != '..' && !RegExp(r'[/\\?#\x00-\x1f]').hasMatch(id) ? id : null;
String segment(Object? value) => Uri.encodeComponent(validId(value) ?? (throw const FormatException()));
int? amount(Object? value) => value is int && value >= 0 ? value : null;
String bytesText(Object? bytes) {
  final n = amount(bytes);
  if (n == null) return '暂不可统计';
  if (n < 1024) return '$n B';
  final d = n >= 1073741824
      ? 1073741824
      : n >= 1048576
      ? 1048576
      : 1024;
  return '约 ${(n / d).toStringAsFixed(1)} ${d == 1024
      ? "KB"
      : d == 1048576
      ? "MB"
      : "GB"}';
}

enum Cleaning {
  records('record-deletions', '删除拍摄记录'),
  previews('preview-cleanups', '释放大图预览空间');

  const Cleaning(this.route, this.title);
  final String route, title;
  bool get deleting => this == records;
  String? taskId(Payload data) => validId(deleting ? data['group_id'] ?? data['task_id'] : data['task_id']);
}

class HistoryNotice implements Exception {
  const HistoryNotice(this.message);
  final String message;
}

String reasonText(Object? code) => switch (code) {
  'process_table_unverified' => '等待盒子完成安全核验',
  'in_use' || 'busy' || 'project_busy' || 'active_job' || 'running' => '有任务正在使用，请在任务页查看',
  'waiting_idle' => '等待盒子空闲',
  'frozen' || 'deleting' => '记录已锁定，正在删除',
  'copy_archived' => '已整理复制凭证',
  'files_pending' => '正在清理浏览图片',
  'files_completed' => '浏览图片已处理',
  'database_purged' => '正在移除拍摄记录',
  'copy_finalized' => '正在整理复制摘要',
  'completed' => '已完成',
  'failed' => '处理失败',
  'checking' || 'waiting' => '等待核验',
  'queued' => '排队中',
  'accepted' => '已受理',
  'changed' || 'resource_changed' => '内容已变化',
  'protected' => '已设置不自动清理',
  'deleted' => '记录已删除',
  'not_found' => '暂未找到，请刷新核对',
  'cache_source_unavailable' => '请插回对应相机卡以查看大图',
  'cache_source_changed' => '原文件已变化，无法按原记录恢复大图',
  'cache_capacity_blocked' => '盒子空间不足，请先清理旧大图',
  'queue_full' => '准备队列较忙，请稍后再试',
  'publication_recovery' => '图片正在恢复，请稍后再试',
  _ => '暂时无法处理，请查看相关任务或稍后核对',
};
String historyError(Object e) {
  if (e is HistoryNotice) return e.message;
  if (e is PlatformException) return '无法安全保存操作信息，请检查手机存储后重试';
  if (e is ApiException) {
    final code = e.code ?? '';
    if (code == 'cache_budget_busy') return '盒子正在整理空间，请稍后刷新';
    if (e.statusCode == 401 || e.statusCode == 403) return '请重新连接并验证盒子';
    if (e.statusCode == 501 || code == 'history_management_unavailable') return '盒子尚未启用清理功能';
    if (e.statusCode == 503) return '盒子暂不可用，请稍后刷新';
    if (e.statusCode == 404) return '未找到对应功能或记录，请检查盒子版本并刷新';
    if (e.statusCode == 410) return '记录或核对信息已失效，请重新核对';
    if (code.contains('stale') || code.endsWith('version_conflict')) return '内容或设置已变化，请刷新并重新核对';
    if (code == 'idempotency_conflict') return '操作编号冲突，请保留原任务并联系维护人员';
    if (code.contains('too_large') || code == 'bounded_statistics_limit') return '选中范围过大，请分批处理';
    if (e.statusCode == 409) return reasonText(code);
    if (e.statusCode == 422) return '盒子未接受请求，请核对设备版本';
    if (e.isTransportFailure) return '连接中断，重新连接后更新进度';
  }
  return '暂时无法核实盒子返回的信息，请刷新核对';
}

/// Never infer completed deletions from an absent row or partial result.
Set<String> completedRecords(Payload ticket, Payload result) {
  if (ticket['kind'] != Cleaning.records.name) return {};
  final requested = (ticket['ids'] as List? ?? []).whereType<String>().toSet();
  final children = rows(result['children']);
  final ids = <String>{};
  for (final child in children) {
    final id = validId(child['project_id']);
    if (id == null || (requested.isNotEmpty && !requested.contains(id)) || !ids.add(id) || (result['state'] == 'completed' && child['state'] != 'completed')) {
      throw const FormatException();
    }
  }
  if (result['state'] == 'completed' && children.isEmpty) return requested;
  return {
    for (final c in children)
      if (c['state'] == 'completed') c['project_id'] as String,
  };
}

class HistoryPlan {
  HistoryPlan(this.kind, this.ids, this.data) {
    if (ids.isEmpty || ids.length > 200 || ids.toSet().length != ids.length || ids.any((id) => validId(id) == null)) throw const FormatException();
    segment(data['plan_id']);
    if (data['blocked_projects'] is! List) throw const FormatException();
    final all = [...blocked, if (kind.deleting || data.containsKey('eligible_projects')) ...eligible];
    final found = all.map((r) => validId(r['project_id'])).toSet();
    if (found.length != all.length || found.any((v) => !ids.contains(v)) || ((kind.deleting || data.containsKey('eligible_projects')) && found.length != ids.length)) throw const FormatException();
    if (kind.deleting) {
      if (eligible.isNotEmpty && (amount(data['photo_count'] ?? data['file_count']) == null || amount(data['manual_result_count'] ?? data['manual_count']) == null)) {
        throw const HistoryNotice('未能核对照片或人工标记数量，暂时不能删除。请刷新重试。');
      }
      if (data['eligible_projects'] is! List || (eligible.isNotEmpty && !RegExp(r'^[0-9a-f]{64}$').hasMatch(data['confirmation_token']?.toString() ?? ''))) throw const FormatException();
    } else if (amount(data['candidate_count']) == null || amount(data['automatic_exemption_count']) == null) {
      throw const FormatException();
    }
  }
  final Cleaning kind;
  final List<String> ids;
  final Payload data;
  String get id => data['plan_id'] as String;
  List<Payload> get blocked => rows(data['blocked_projects']);
  List<Payload> get eligible => rows(data['eligible_projects']);
  List<String> get available => ids.where((id) => !blocked.any((r) => r['project_id'] == id)).toList();
  int get count => kind.deleting ? eligible.length : data['candidate_count'] as int;
  int get protectedCount => kind.deleting ? 0 : data['automatic_exemption_count'] as int;
  bool allowed(bool partial, bool exemptions) => count > 0 && available.isNotEmpty && (blocked.isEmpty || partial) && (protectedCount == 0 || exemptions);
  Payload body(bool partial, bool exemptions) {
    if (!allowed(partial, exemptions)) throw const HistoryNotice('请先核对可处理范围及保护名单');
    return {'accept_available': blocked.isNotEmpty && partial, if (kind.deleting) 'confirmation_token': data['confirmation_token'] else 'acknowledge_exemptions': protectedCount > 0 && exemptions};
  }
}

// The journal is stored separately from login credentials. It never enters
// diagnostics, album snapshots, route arguments or ordinary preferences.
abstract interface class HistoryJournal {
  Future<Payload?> read(String device);
  Future<void> save(String device, Payload? item);
}

class SecureHistoryJournal implements HistoryJournal {
  static const _channel = MethodChannel('bird_companion/secure_session');
  @override
  Future<Payload?> read(String device) async {
    final raw = await _channel.invokeMethod<String>('read', {'deviceId': 'history/v1/$device'});
    return raw == null ? null : objectOf(jsonDecode(raw));
  }

  @override
  Future<void> save(String device, Payload? item) => _channel.invokeMethod<void>(item == null ? 'delete' : 'write', {'deviceId': 'history/v1/$device', if (item != null) 'payload': jsonEncode(item)});
}

class HistoryApi {
  HistoryApi(this.client, this.device, this.connected, {HistoryJournal? journal}) : journal = journal ?? SecureHistoryJournal();
  final ApiClient client;
  final String device;
  final bool Function() connected;
  final HistoryJournal journal;
  static const root = '/api/v1/history-management';
  static final _busy = <String>{};
  static final _uuid = SecureRequestIdFactory();
  void check() {
    if (device.isEmpty || !connected()) throw const HistoryNotice('请连接原来的盒子后再操作');
  }

  Future<Payload> call(String path, {Payload? body, String? key, bool put = false, Payload? query}) async {
    check();
    final n = client.sessionGeneration;
    final r = await (body == null
        ? client.get('$root/$path', queryParameters: query)
        : put
        ? client.putJson('$root/$path', data: body, idempotencyKey: key ?? _uuid.create())
        : client.post('$root/$path', data: body, idempotencyKey: key ?? _uuid.create()));
    check();
    if (n != client.sessionGeneration) throw const HistoryNotice('连接已变化，请重新核对');
    return r;
  }

  Future<void> ready([Cleaning? kind]) async {
    Payload caps;
    try {
      caps = await call('capabilities');
    } on ApiException catch (e) {
      if (e.statusCode == 404) throw const HistoryNotice('这台盒子还不支持清理，请更新盒子');
      rethrow;
    }
    if (caps['supported'] == false) throw const HistoryNotice('这台盒子还不支持清理');
    if (caps['enabled'] == false) throw const HistoryNotice('盒子尚未启用清理功能');
    if (caps['available'] == false ||
        caps['worker_ready'] == false ||
        caps['ready'] == false ||
        caps['storage_ready'] == false ||
        (caps['enabled'] != true && caps['available'] != true && caps['supported'] != true) ||
        (kind != null && caps[kind.route.replaceAll('-', '_')] == false)) {
      throw const HistoryNotice('盒子暂时无法执行此项清理，请稍后刷新');
    }
  }

  Future<Map<String, String>> recordStates(Iterable<String> references) async {
    final ids = references.where((id) => validId(id) != null).toSet().toList();
    final states = <String, String>{};
    for (var i = 0; i < ids.length; i += 200) {
      final chunk = ids.skip(i).take(200).toList();
      final response = await call('record-states/query', body: {'project_ids': chunk});
      for (final row in rows(response['items'] ?? response['records'])) {
        final id = validId(row['project_id']);
        if (id == null || !chunk.contains(id) || states.containsKey(id)) throw const FormatException();
        final state = row['state'] ?? row['record_state'];
        if (row['record_state'] != null && state != row['record_state']) throw const FormatException();
        states[id] = state == 'deleted'
            ? 'deleted'
            : row['hide_from_history'] == true || state == 'deleting'
            ? 'deleting'
            : state == 'active' && row['record_available'] == true
            ? 'active'
            : state == 'not_found'
            ? 'not_found'
            : 'checking';
      }
      if (chunk.any((id) => !states.containsKey(id))) throw const FormatException();
    }
    return states;
  }

  Future<T> _lock<T>(Future<T> Function() work) async {
    if (!_busy.add(device)) throw const HistoryNotice('正在核对上次操作，请稍候');
    try {
      return await work();
    } finally {
      _busy.remove(device);
    }
  }

  Future<Payload?> pending() => journal.read(device);
  Future<HistoryPlan> plan(Cleaning kind, Iterable<String> selected) => _lock(() async {
    final ids = selected.toSet().toList();
    if (ids.isEmpty || ids.length > 200 || ids.any((s) => validId(s) == null)) throw const HistoryNotice('一次请选择 1 至 200 条记录');
    await ready(kind);
    final saved = await pending();
    if (saved != null && saved['step'] != 'plan') throw const HistoryNotice('上次清理仍需核对，请先打开清理记录');
    final body = {'project_ids': ids};
    final key = saved?['kind'] == kind.name && jsonEncode(saved?['body']) == jsonEncode(body) ? saved!['key'] as String : _uuid.create();
    await journal.save(device, {'device': device, 'step': 'plan', 'kind': kind.name, 'key': key, 'body': body});
    final Payload result;
    try {
      result = await call('${kind.route}/plans', body: body, key: key);
    } on ApiException catch (e) {
      if (e.code != 'idempotency_conflict' && [409, 410, 422].contains(e.statusCode)) await journal.save(device, null);
      rethrow;
    }
    await journal.save(device, null);
    return HistoryPlan(kind, ids, result);
  });
  Future<Payload> submit(HistoryPlan plan, bool partial, bool exemptions, {Map<String, String> labels = const {}}) => _lock(() async {
    await ready(plan.kind);
    if (await pending() != null) throw const HistoryNotice('已有待核对的操作，请查看清理记录');
    final ticket = <String, dynamic>{
      'device': device,
      'step': 'confirm',
      'labels': labels,
      'kind': plan.kind.name,
      'plan': plan.id,
      'ids': plan.available,
      'selected': plan.ids,
      'key': _uuid.create(),
      'body': plan.body(partial, exemptions),
    };
    check();
    await journal.save(device, ticket);
    return _send(ticket);
  });
  Future<Payload> _send(Payload t) async {
    final kind = Cleaning.values.byName(t['kind']);
    try {
      final data = await call('${kind.route}/plans/${segment(t['plan'])}/confirm', body: objectOf(t['body']), key: t['key']);
      return await _accepted(t, data);
    } on ApiException catch (e) {
      // Definite rejection only. Timeouts and uncertain replies keep identity.
      if (e.code != 'idempotency_conflict' && [409, 410, 422].contains(e.statusCode)) await journal.save(device, null);
      rethrow;
    }
  }

  Future<Payload> _accepted(Payload t, Payload data) async {
    final id = Cleaning.values.byName(t['kind']).taskId(data);
    if (id == null) throw const HistoryNotice('正在核对盒子是否已受理，请查询原任务');
    final task = {...t, 'step': 'task', 'task': id}..remove('body');
    await journal.save(device, task);
    return task;
  }

  Future<Payload> recover({bool resend = false}) => _lock(() async {
    final t = await pending();
    if (t == null || t['device'] != device || t['step'] == 'plan') throw const HistoryNotice('请在清理记录中查看最新任务');
    if (t['step'] == 'task') return t;
    final kind = Cleaning.values.byName(t['kind']);
    final data = await call('${kind.route}/plans/${segment(t['plan'])}');
    if (kind.taskId(data) != null) return _accepted(t, data);
    if (['expired', 'rejected', 'stale'].contains(data['state'])) {
      await journal.save(device, null);
      throw const HistoryNotice('原核对信息已失效，请返回重新核对');
    }
    if (resend && ['planned', 'ready', 'prepared', 'pending'].contains(data['state'])) return _send(t);
    throw const HistoryNotice('暂未查到原任务，请稍后查询。只可重试原确认，不能另建任务。');
  });
  Future<void> finish(String task) => _lock(() async {
    final t = await pending();
    if (t?['task'] == task) await journal.save(device, null);
  });
}

String historyTimestamp(Object? value) {
  final n = num.tryParse(value.toString());
  final date = n == null
      ? DateTime.tryParse(value.toString())?.toLocal()
      : n.isFinite && n > 0 && n < 253402300800
      ? DateTime.fromMillisecondsSinceEpoch((n * 1000).round())
      : null;
  if (date == null || date.year < 1970 || date.year > 9999) return '时间未知';
  return date.toString().substring(0, 16);
}

String copyReceiptSummary(Payload r) {
  final counts = [r['copied_count'], r['success_count'], objectOf(r['stats'])['copied_files']].where((e) => e != null).map(amount).toSet();
  final count = counts.length == 1 ? counts.single : null;
  final integrity = r['receipt_integrity'];
  final verified = r['verified'];
  final state = integrity == 'failed' || integrity == 'invalid'
      ? '凭证验证失败'
      : (integrity == 'verified' || verified == true) && (integrity == null || integrity == 'verified') && (verified == null || verified == true)
      ? '凭证已验证'
      : verified == false || integrity == 'unverified'
      ? '凭证未验证'
      : '凭证状态待核对';
  return '${count == null ? "复制数量待核对" : "已复制 $count 个文件"}\n$state';
}
