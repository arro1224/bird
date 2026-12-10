import 'package:aves/bird_companion/app/bird_route_args.dart';
import 'package:aves/bird_companion/core/storage/diagnostic_storage.dart';
import 'package:aves/bird_companion/core/storage/local_cache.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_repository.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/gallery/domain/retained_copy_selection.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/features/copy/domain/photo_copy_selection_repository.dart';

/// 相册视图最多被任务页复用这么久；更早的筛选不算「这次要复制的范围」。
const copyScopeViewMaxAge = Duration(minutes: 30);

/// 相册上次浏览/筛选的快照。相册在每次成功读取后把 `PhotoQuery` 写进同一
/// 个缓存键，任务页用这份快照构造复制范围，两个入口才能得到同一集合（F07）。
PhotoQuery? readSavedAlbumQuery({
  required DiagnosticStorage cache,
  required String? deviceId,
  required String batchId,
  DateTime? now,
}) {
  try {
    final raw = cache.read<Map>(albumViewCacheKey(deviceNamespace: deviceId, projectId: batchId));
    if (raw == null) return null;
    final savedAt = DateTime.tryParse(raw['view_saved_at']?.toString() ?? '');
    if (savedAt == null) return null;
    final age = (now ?? DateTime.now()).toUtc().difference(savedAt.toUtc());
    if (age.isNegative || age > copyScopeViewMaxAge) return null;
    return PhotoQuery.fromJson(Map<String, dynamic>.from(raw));
  } catch (_) {
    // 旧版本或损坏的视图缓存不应让复制入口直接失败，按「没有快照」处理。
    return null;
  }
}

/// 相册复制入口的构造规则，任务页复制入口复用同一份实现：
/// - 普通筛选 → `filtered_assets` + filter 快照；
/// - 「精选/保留」视图 → 用现有选择接口冻结集合（keep_state=keep 会把 featured 排除，
///   不能直接当复制筛选）；
/// - 没有任何限制 → scope 为 null，由确认页按偏好选择，不在这里猜。
Future<CopyConfirmationArgs> galleryCopyArgsForQuery({
  required String batchId,
  required PhotoQuery query,
  required PhotoRepository photos,
  required CopyRepository copies,
  required bool Function() isCurrent,
  String? deviceId,
  bool enableSmartFollow = false,
}) async {
  if (query.multiBirdOnly) {
    if (copies is! PhotoCopySelectionRepository) throw StateError('当前复制服务暂不支持核对多鸟照片范围');
    final selected = <PhotoSummary>[], ids = <String>{}, cursors = <String>{};
    int? version;
    String? cursor;
    do {
      if (!isCurrent()) throw StateError('盒子或筛选已变化，请重试');
      final q = query.copyWith(pageSize: 60, cursor: cursor, clearCursor: cursor == null);
      final page = cursor == null && photos is PhotoFreshQueryRepository ? await (photos as PhotoFreshQueryRepository).freshPage(batchId, q) : await photos.page(batchId, q);
      if (!isCurrent() || page.fromCache || !page.resultComplete || page.projectVersion == null || version != null && version != page.projectVersion) throw StateError('多鸟筛选尚未完成一致枚举，请连接盒子并刷新');
      version ??= page.projectVersion;
      for (final photo in page.items) {
        if (photo.version == null || !ids.add(photo.id)) throw StateError('照片版本缺失或分页重复，请重试');
        selected.add(photo);
      }
      if (!page.hasMore) break;
      cursor = page.nextCursor;
      if (cursor == null || !cursors.add(cursor) || page.items.isEmpty) throw StateError('多鸟筛选分页未完成，请重试');
    } while (selected.length <= 50000);
    if (selected.isEmpty || selected.length > 50000) throw StateError('当前范围为空或过大，请调整多鸟筛选');
    final selection = await (copies as PhotoCopySelectionRepository).createPhotoSelection(batchId, selected, projectVersion: version!, isCurrent: isCurrent);
    if (!isCurrent()) throw StateError('盒子或筛选已变化，请重试');
    return CopyConfirmationArgs(batchId, scope: 'selected_assets', selectionId: selection.selectionId, selectionPhotoCount: selection.assetCount, sourceDeviceId: deviceId);
  }
  if (query.keepState != 'keep') {
    final filter = query.toCopyFilterV1();
    return CopyConfirmationArgs(
      batchId,
      scope: filter == null ? null : 'filtered_assets',
      filter: filter,
      sourceDeviceId: deviceId,
      enableSmartFollow: enableSmartFollow,
    );
  }
  final selection = await createRetainedCopySelection(
    batchId: batchId,
    query: query,
    photos: photos,
    copies: copies,
    isCurrent: isCurrent,
  );
  return CopyConfirmationArgs(
    batchId,
    scope: 'selected_assets',
    selectionId: selection.selectionId,
    selectionPhotoCount: selection.assetCount,
    selectionDiscardedCount: 0,
    sourceDeviceId: deviceId,
    enableSmartFollow: enableSmartFollow,
  );
}
