import 'dart:math';

typedef MockHistoryData = Map<String, dynamic>;

/// Synthetic maintenance fixtures. Never touches a file, a card or a disk.
/// Progress is clock-based so leaving a page doesn't pause the demo job.
class MockHistory {
  MockHistory(this.now);
  final DateTime Function() now;
  MockHistoryData state = {
    'plans': <MockHistoryData>[],
    'tasks': <MockHistoryData>[],
    'deleted': <String>[],
    'cleared': <String>[],
    'protected': <String>['mock-batch-history-02'],
    'version': 1,
    'policy': <String, dynamic>{'age_enabled': false, 'age_days': 90, 'version': 1, 'capacity_protection_enabled': true},
  };
  List get _tasks => state['tasks'] as List;
  List get _plans => state['plans'] as List;
  List get _protected => state['protected'] as List;
  List get _deleted => state['deleted'] as List;
  List get _cleared => state['cleared'] as List;
  static const _previewLimitPerBatch = 12;

  int _previewCount(MockHistoryData batch) => _cleared.contains(batch['project_id']) ? 0 : min(_previewLimitPerBatch, batch['total_files'] as int);

  MockHistoryData withPreviewCounts(MockHistoryData batch) => {
    ...batch,
    'preview_count': _previewCount(batch),
    'thumbnail_count': batch['total_files'],
  };

  bool hidden(String id) => _deleted.contains(id);
  static const _size = 1024 * 1024;
  String _token() => List.generate(32, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  void advance() {
    for (final t in _tasks.cast<MockHistoryData>()) {
      if (!['accepted', 'running'].contains(t['state'])) continue;
      final elapsed = now().difference(DateTime.parse(t['created_at'])).inMilliseconds;
      if (elapsed < 1500) continue;
      t['state'] = elapsed < 4000 ? 'running' : 'completed';
      for (final child in (t['children'] as List).cast<MockHistoryData>()) {
        child['state'] = t['state'];
        child['phase'] = elapsed < 4000 ? 'files_pending' : 'completed';
        if (elapsed < 4000) continue;
        final id = child['project_id'];
        if (t['kind'] == 'record_deletion' && !_deleted.contains(id)) {
          _deleted.add(id);
          _protected.remove(id);
        }
        if (!_cleared.contains(id)) _cleared.add(id);
      }
      if (t['state'] == 'completed' && t['kind'] == 'preview_cleanup') {
        t.addAll({'removed': t['candidate_count'], 'already_absent': 0, 'skipped': 0, 'remaining': 0, 'failed': 0, 'unlinked_allocated_bytes': t['candidate_count'] * _size, 'reason_counts': {}});
      }
    }
  }

  (int, MockHistoryData) handle(String method, String path, MockHistoryData body, List<MockHistoryData> projects) {
    advance();
    final ids = {
      for (final p in projects)
        if (!hidden(p['project_id'])) p['project_id'] as String: p,
    };
    final previewCount = ids.values.fold<int>(0, (total, batch) => total + _previewCount(batch));
    final thumbnailCount = ids.values.fold<int>(0, (total, batch) => total + (batch['total_files'] as int));
    final parts = path.split('/');
    final policy = state['policy'] as MockHistoryData;
    (int, MockHistoryData) fail(String code, [int status = 409]) => (status, {'error_code': code, 'error_message': 'Mock history request rejected'});
    if (path == 'capabilities') return (200, {'supported': true, 'enabled': true, 'available': true, 'worker_ready': true});
    if (path == 'storage') {
      return (
        200,
        {
          'collected_at': now().toUtc().toIso8601String(),
          'internal_disk': {'total_bytes': 512 * 1024 * _size, 'available_bytes': 338 * 1024 * _size + _cleared.length * 12 * _size},
          'cache': {
            'preview': {'count': previewCount, 'allocated_bytes': previewCount * _size},
            'thumbnail': {'count': thumbnailCount, 'allocated_bytes': thumbnailCount * 10 * 1024},
          },
        },
      );
    }
    if (path == 'policy') return (200, policy);
    if (path == 'protections') {
      return (
        200,
        {
          'items': [
            for (final id in _protected) {'project_id': id, 'exempt': true},
          ],
        },
      );
    }
    if (parts.first == 'projects' && parts.last == 'protection') {
      final id = parts[1];
      if (!ids.containsKey(id)) return fail('not_found', 404);
      if (method == 'PUT') {
        if (body['expected_version'] != state['version']) return fail('protection_version_conflict');
        if (body['exempt'] == true) {
          if (!_protected.contains(id)) _protected.add(id);
        } else {
          _protected.remove(id);
        }
        state['version']++;
      }
      return (200, {'exempt': _protected.contains(id), 'version': state['version']});
    }
    if (path == 'tasks') return (200, {'items': _tasks.reversed.toList()});
    if (parts.first == 'tasks') {
      final task = _tasks.cast<MockHistoryData>().where((t) => t['task_id'] == parts.last).firstOrNull;
      return task == null ? fail('not_found', 404) : (200, task);
    }
    if (path == 'record-states/query') {
      return (
        200,
        {
          'items': [
            for (final id in body['project_ids'])
              {
                'project_id': id,
                'state': hidden(id)
                    ? 'deleted'
                    : ids.containsKey(id)
                    ? 'active'
                    : 'not_found',
                'record_available': ids.containsKey(id),
              },
          ],
        },
      );
    }
    if (parts.first == 'archived-copy-history') {
      final archive = <MockHistoryData>[
        if (hidden('mock-batch-history-01')) {'history_key': 'demo-copy-1', 'kind': 'copy_job', 'source_id': 'demo-1', 'created_at': '2026-07-10T17:00:00Z', 'copied_count': 734, 'verified': true},
      ];
      if (parts.length == 1) return (200, {'items': archive, 'index_state': 'ready'});
      return archive.isEmpty ? fail('not_found', 404) : (200, archive.first);
    }
    if (parts.length < 2 || parts[1] != 'plans') return fail('not_found', 404);
    final deleting = parts.first == 'record-deletions';
    if (parts.length == 2 && method == 'POST') {
      final plan = <String, dynamic>{'plan_id': 'plan-${_plans.length + 1}', 'route': parts.first, 'state': 'planned', 'version': state['version']};
      if (parts.first == 'policy') {
        if (body['expected_version'] != policy['version']) return fail('policy_version_conflict');
        plan.addAll({...body, 'candidate_preview_count': 0, 'estimated_allocated_bytes': 0, 'confirmation_token': _token()});
      } else {
        final requested = body['project_ids'];
        if (requested is! List || requested.isEmpty || requested.length > 200 || body.length != 1) return fail('invalid_scope', 422);
        final ok = <MockHistoryData>[], blocked = <MockHistoryData>[];
        int count = 0, photos = 0, marks = 0, exempt = 0;
        for (final id in requested) {
          final p = ids[id];
          if (p == null || const {'analyzing', 'running', 'importing', 'queued', 'waiting', 'paused', 'copying', 'generating'}.contains(p['state']) || p['active_job_id'] != null) {
            blocked.add({'project_id': id, 'reason': p == null ? 'not_found' : 'busy'});
            continue;
          }
          ok.add({'project_id': id, 'name': p['name']});
          photos += p['total_files'] as int;
          marks += p['keep_count'] as int? ?? 0;
          final previews = _previewCount(p);
          if (previews > 0) {
            count += previews;
            if (_protected.contains(id)) exempt++;
          }
        }
        plan.addAll({
          'eligible_projects': ok,
          'blocked_projects': blocked,
          'candidate_count': count,
          'photo_count': photos,
          'manual_result_count': marks,
          'automatic_exemption_count': exempt,
          'estimated_allocated_bytes': count * _size,
          if (deleting) 'confirmation_token': _token(),
        });
      }
      _plans.add(plan);
      return (200, plan);
    }
    if (parts.length < 3) return fail('not_found', 404);
    final plan = _plans.cast<MockHistoryData>().where((p) => p['plan_id'] == parts[2] && p['route'] == parts.first).firstOrNull;
    if (plan == null) return fail('not_found', 404);
    if (method == 'GET') return (200, plan);
    if (plan['state'] != 'planned' || plan['version'] != state['version']) return fail('plan_stale');
    if ((deleting || parts.first == 'policy') && body['confirmation_token'] != plan['confirmation_token']) return fail('plan_stale');
    if (parts.first == 'policy') {
      if (policy['version'] != plan['expected_version']) return fail('policy_version_conflict');
      policy.addAll({'age_days': plan['age_days'], 'age_enabled': plan['age_enabled'], 'version': policy['version'] + 1});
      plan['state'] = 'completed';
      return (200, policy);
    }
    if ((plan['blocked_projects'] as List).isNotEmpty && body['accept_available'] != true) return fail('explicit_partial_scope_required');
    if (!deleting && plan['automatic_exemption_count'] > 0 && body['acknowledge_exemptions'] != true) return fail('manual_exemption_acknowledgement_required');
    final children = (plan['eligible_projects'] as List).cast<MockHistoryData>();
    if (children.isEmpty || (!deleting && plan['candidate_count'] == 0)) return fail('plan_stale');
    final task = '${deleting ? "group" : "hct"}-${_tasks.length + 1}';
    plan[deleting ? 'group_id' : 'task_id'] = task;
    plan['state'] = 'accepted';
    state['version']++;
    _tasks.add({
      'task_id': task,
      if (deleting) 'group_id': task,
      'kind': deleting ? 'record_deletion' : 'preview_cleanup',
      'created_at': now().toUtc().toIso8601String(),
      'state': 'accepted',
      'candidate_count': plan['candidate_count'],
      'project_ids': [for (final r in children) r['project_id']],
      'children': [
        for (final r in children) {...r, 'state': 'queued'},
      ],
    });
    return (202, {if (deleting) 'group_id': task else 'task_id': task, 'state': 'accepted'});
  }
}
