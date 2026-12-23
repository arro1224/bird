import 'package:hive_flutter/hive_flutter.dart';
import 'package:aves/bird_companion/core/storage/cache_schema_migrator.dart';
import 'dart:convert';
import 'package:aves/bird_companion/core/storage/diagnostic_storage.dart';

class LocalCache implements DiagnosticStorage {
  LocalCache._(this._box);

  static const _boxName = 'bird_companion_cache';
  final Box<dynamic> _box;

  static Future<LocalCache> open() async {
    await Hive.initFlutter();
    final box = await Hive.openBox<dynamic>(_boxName);
    final migrationWrites = CacheSchemaMigrator.writesFor(box.toMap());
    if (migrationWrites.isNotEmpty) {
      await box.putAll(migrationWrites);
    }
    return LocalCache._(box);
  }

  @override
  T? read<T>(String key) => _box.get(key) as T?;

  List<String> keysWithPrefix(String prefix) => _box.keys.map((key) => key.toString()).where((key) => key.startsWith(prefix)).toList(growable: false);

  @override
  Future<void> write(String key, Object? value) => _box.put(key, value);

  @override
  Future<void> remove(String key) => _box.delete(key);

  Iterable<String> cachedBatchIds(String device) sync* {
    for (final key in keysWithPrefix('album:batches:$device:')) {
      final page = read<Object>(key);
      if (page is! Map) continue;
      if (page['project_id'] case final String id) yield id;
      if (page['items'] case final List items) {
        for (final item in items.whereType<Map>()) {
          if (item['project_id'] case final String id) yield id;
        }
      }
    }
  }

  /// Evict only cached reads. Never discard pending edits, copy receipts,
  /// files outside the app, or infer deletion from a missing page.
  Future<void> invalidateDeletedRecords(String device, Set<String> projects) async {
    if (projects.isEmpty) return;
    for (final key in keysWithPrefix('album:batches:$device:')) {
      final page = read<Map>(key);
      if (page == null) continue;
      if (projects.contains(page['project_id'])) {
        await remove(key);
      } else if (page['items'] is List) {
        final items = (page['items'] as List).where((r) => r is! Map || !projects.contains(r['project_id'])).toList();
        if (items.length != (page['items'] as List).length) await write(key, {...page, 'items': items});
      }
    }
    for (final id in projects) {
      await remove('review:checkpoint:${Uri.encodeComponent(device)}:${Uri.encodeComponent(id)}');
      for (final prefix in ['photos', 'query-candidates', 'scenes', 'groups']) {
        for (final key in keysWithPrefix('album:$prefix:$device:$id:')) {
          final page = read<Object>(key);
          if (page is Map && page['items'] is List && (prefix == 'photos' || prefix == 'query-candidates')) {
            for (final row in (page['items'] as List).whereType<Map>()) {
              final fileId = row['file_id'];
              if (fileId is String && fileId.isNotEmpty) await remove('album:detail:$device:$fileId');
            }
          }
          await remove(key);
        }
      }
      for (final prefix in ['multibird-gallery:v1', 'review-undo']) {
        for (final key in keysWithPrefix('album:$prefix:${Uri.encodeComponent(device)}:${Uri.encodeComponent(id)}:')) {
          await remove(key);
        }
      }
      for (final prefix in ['view', 'project-version', 'batch-summary', 'scenes']) {
        await remove('album:$prefix:$device:$id');
      }
    }
  }

  Future<void> clearImageMetadata() async {
    final keys = _box.keys.where((key) => key.toString().startsWith('image:')).toList();
    await _box.deleteAll(keys);
  }

  Future<void> clearAlbumSnapshots() async {
    final keys = _box.keys.where((key) => key.toString().startsWith('album:')).toList();
    await _box.deleteAll(keys);
  }

  int estimateBytes() => _box.toMap().entries.fold(0, (sum, entry) => sum + utf8.encode('${entry.key}:${entry.value}').length);

  int estimateBytesWithPrefix(String prefix) => _box
      .toMap()
      .entries
      .where((entry) => entry.key.toString().startsWith(prefix))
      .fold(
        0,
        (sum, entry) => sum + utf8.encode('${entry.key}:${entry.value}').length,
      );

  Future<void> close() => _box.close();
}

/// 相册「上次浏览的筛选」缓存键。任务页复制入口复用同一份视图，
/// 两个入口才会得到同一集合（F07）。
String albumViewCacheKey({
  required String? deviceNamespace,
  required String projectId,
}) {
  final normalized = deviceNamespace?.trim();
  final namespace = normalized == null || normalized.isEmpty ? 'unbound' : normalized;
  return 'album:view:$namespace:$projectId';
}
