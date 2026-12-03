import 'package:aves/bird_companion/core/storage/diagnostic_storage.dart';
import 'package:aves/bird_companion/core/storage/local_cache.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_repository.dart';
import 'package:aves/bird_companion/features/gallery/domain/gallery_copy_scope.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('B4-01 任务页复制范围复用相册快照', () {
    test('读回相册上次筛选，并按 filtered_assets 传递同一份 filter', () async {
      final cache = _MemoryStorage()
        ..put(albumViewCacheKey(deviceNamespace: 'box-1', projectId: 'batch-1'), {
          ...const PhotoQuery(keepState: 'pending', species: '白鹭', minConfidence: 0.8, pageSize: 60).toJson(),
          'view_saved_at': DateTime.now().toUtc().toIso8601String(),
        });

      final query = readSavedAlbumQuery(cache: cache, deviceId: 'box-1', batchId: 'batch-1');
      expect(query, isNotNull);
      expect(query!.species, '白鹭');

      final args = await galleryCopyArgsForQuery(
        batchId: 'batch-1',
        query: query,
        photos: _UnusedPhotos(),
        copies: _UnusedCopies(),
        isCurrent: () => true,
        deviceId: 'box-1',
      );
      expect(args.scope, 'filtered_assets');
      expect(args.filter?['keep_state'], 'pending');
      expect(args.filter?['species'], '白鹭');
      expect(args.filter?['min_confidence'], 0.8);
      expect(args.sourceDeviceId, 'box-1');
    });

    test('筛选为空（默认视图）时 scope 为空，由确认页按偏好选择', () async {
      final args = await galleryCopyArgsForQuery(
        batchId: 'batch-1',
        query: const PhotoQuery(),
        photos: _UnusedPhotos(),
        copies: _UnusedCopies(),
        isCurrent: () => true,
      );
      expect(args.scope, isNull);
      expect(args.filter, isNull);
    });

    test('没有保存过视图时返回 null，调用方必须自己问一次范围', () {
      expect(readSavedAlbumQuery(cache: _MemoryStorage(), deviceId: 'box-1', batchId: 'batch-1'), isNull);
    });

    test('缓存损坏时按没有快照处理，不抛出', () {
      final cache = _MemoryStorage()..put(albumViewCacheKey(deviceNamespace: 'box-1', projectId: 'batch-1'), 'not-a-map');
      expect(readSavedAlbumQuery(cache: cache, deviceId: 'box-1', batchId: 'batch-1'), isNull);
    });

    test('同一 batch 的另一台盒子不能复用对方的视图', () {
      final cache = _MemoryStorage()
        ..put(albumViewCacheKey(deviceNamespace: 'box-1', projectId: 'batch-1'), {
          ...const PhotoQuery(species: '白鹭').toJson(),
          'view_saved_at': DateTime.now().toUtc().toIso8601String(),
        });
      expect(readSavedAlbumQuery(cache: cache, deviceId: 'box-2', batchId: 'batch-1'), isNull);
    });

    test('超过 30 分钟的旧筛选不当作这次复制范围', () {
      final cache = _MemoryStorage()
        ..put(albumViewCacheKey(deviceNamespace: 'box-1', projectId: 'batch-1'), {
          ...const PhotoQuery(keepState: 'keep').toJson(),
          'view_saved_at': DateTime.utc(2026, 12, 1).toIso8601String(),
        });
      expect(readSavedAlbumQuery(cache: cache, deviceId: 'box-1', batchId: 'batch-1', now: DateTime.utc(2026, 12, 3)), isNull);
    });

    test('旧版本缓存没有时间戳时按没有快照处理', () {
      final cache = _MemoryStorage()..put(albumViewCacheKey(deviceNamespace: 'box-1', projectId: 'batch-1'), const PhotoQuery(keepState: 'keep').toJson());
      expect(readSavedAlbumQuery(cache: cache, deviceId: 'box-1', batchId: 'batch-1'), isNull);
    });
  });
}

class _MemoryStorage implements DiagnosticStorage {
  final Map<String, Object?> _values = {};

  void put(String key, Object? value) => _values[key] = value;

  @override
  T? read<T>(String key) => _values[key] as T?;

  @override
  Future<void> write(String key, Object? value) async => _values[key] = value;

  @override
  Future<void> remove(String key) async => _values.remove(key);
}

class _UnusedPhotos implements PhotoRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _UnusedCopies implements CopyRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
