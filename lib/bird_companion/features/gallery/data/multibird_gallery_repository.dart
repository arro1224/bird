import 'dart:convert';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:aves/bird_companion/core/models/scene_models.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/storage/diagnostic_storage.dart';
import 'package:aves/bird_companion/features/gallery/domain/multibird_gallery_models.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_local_filter_engine.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_summaries.dart';
import 'multibird_gallery_api.dart';

/// Keeps the frozen list/local query path untouched for every other category.
class MultibirdGalleryRepository implements PhotoRepository, PhotoQueryExecutionRepository, PhotoFreshQueryRepository, PhotoCachedQueryRepository, ProjectBatchReviewRepository {
  MultibirdGalleryRepository({required this.legacy, required this.summaries, required this.api, required this.cache, required this.deviceId, required this.connected});
  final PhotoRepository legacy;
  final MultiBirdSummaries summaries;
  final MultibirdGalleryApi api;
  final DiagnosticStorage cache;
  final String? Function() deviceId;
  final bool Function() connected;
  final _cursors = <String, (_GalleryRead, int)>{};
  int _sequence = 0;
  static const _maxPhotos = 50000;
  static const _filter = PhotoLocalFilterEngine();
  String get _scope => '${deviceId()}|${api.generation}';
  String _key(String project, PhotoQuery query) => 'album:multibird-gallery:v1:${Uri.encodeComponent(deviceId() ?? '')}:${Uri.encodeComponent(project)}:${base64Url.encode(utf8.encode(jsonEncode(query.toJson())))}';
  final _cacheKeys = <String, Set<String>>{};
  final _projectEpochs = <String, int>{};

  @override
  Future<PhotoPage> page(String batchId, PhotoQuery query) => pageWithProgress(batchId, query);
  @override
  Future<PhotoPage> freshPage(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken}) =>
      _page(batchId, query, onProgress: onProgress, cancellationToken: cancellationToken, fresh: true);
  @override
  Future<PhotoPage> pageWithProgress(String batchId, PhotoQuery query, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken}) =>
      _page(batchId, query, onProgress: onProgress, cancellationToken: cancellationToken);

  Future<PhotoPage> _page(String project, PhotoQuery original, {PhotoQueryProgressCallback? onProgress, PhotoQueryCancellationToken? cancellationToken, bool fresh = false}) async {
    if (!original.multiBirdOnly) {
      if (fresh && legacy is PhotoFreshQueryRepository) return (legacy as PhotoFreshQueryRepository).freshPage(project, original, onProgress: onProgress, cancellationToken: cancellationToken);
      if (legacy is PhotoQueryExecutionRepository) return (legacy as PhotoQueryExecutionRepository).pageWithProgress(project, original, onProgress: onProgress, cancellationToken: cancellationToken);
      return legacy.page(project, original);
    }
    final query = original.copyWith(pageSize: original.pageSize.clamp(1, 60));
    final scope = _scope, device = deviceId();
    final epoch = _projectEpochs[project] ?? 0;
    void check() {
      cancellationToken?.throwIfCancelled();
      if (_scope != scope || epoch != (_projectEpochs[project] ?? 0)) throw const PhotoQueryCancelled();
    }

    check();
    if (device == null || device.trim().isEmpty) throw const MultibirdGalleryUnavailable('请先连接或选择原盒子，再查找多鸟照片');
    if (!connected()) return _offline(project, query, check);
    try {
      if (query.cursor != null) {
        final entry = _cursors[query.cursor];
        if (entry == null || entry.$1.scope != scope || entry.$1.project != project || entry.$1.capabilities != null && entry.$2 != entry.$1.items.length || !galleryEqual(entry.$1.query.toJson(), query.toJson())) {
          throw const PhotoSnapshotChanged(null);
        }
        final read = entry.$1;
        if (read.capabilities == null) return _slice(read, entry.$2);
        final page = await api.page(project, query, device: device, capabilities: read.capabilities!, cursor: read.serverCursor, version: read.version, alreadyLoaded: read.items.length);
        check();
        if (page.multiBirdCount != read.multi || page.unknownBirdCount != read.unknown || page.matchedCount != read.matched) throw const ProtocolCompatibilityException('multibird_gallery.counts', '同一项目快照的统计发生变化，请刷新');
        if (page.hasMore && page.nextCursor == read.serverCursor || page.items.any((p) => read.items.any((old) => old.id == p.id))) throw const ProtocolCompatibilityException('multibird_gallery.cursor', '分页重复或未继续前进');
        final verified = await _checkSummaries(project, page, query, check, previous: read.items.lastOrNull);
        check();
        if (read.items.length + page.items.length > _maxPhotos) throw const MultibirdGalleryUnavailable('照片较多，请缩小多鸟筛选范围后重试');
        read.items.addAll(page.items);
        read.summaries.addAll(verified);
        read.serverCursor = page.nextCursor;
        await _save(project, query, read, check);
        return _serverPage(read, page);
      }
      final caps = await api.capabilities();
      check();
      if (!caps.summaries) throw const MultibirdGalleryUnavailable('当前盒子暂不支持多鸟分类，请升级到支持逐鸟摘要的版本');
      if (!caps.filter) return await _scan(project, query, check, scope, onProgress);
      final page = await api.page(project, query, device: device, capabilities: caps);
      check();
      final verified = await _checkSummaries(project, page, query, check);
      check();
      final read = _GalleryRead(scope, project, query, page.projectVersion!, List.of(page.items), capabilities: caps, multi: page.multiBirdCount, unknown: page.unknownBirdCount, matched: page.matchedCount, serverCursor: page.nextCursor);
      read.summaries.addAll(verified);
      await _save(project, query, read, check);
      return _serverPage(read, page);
    } on MultiBirdSummarySnapshotChanged catch (error) {
      check();
      throw PhotoSnapshotChanged(error.projectVersion);
    } on ApiException catch (error) {
      check();
      if (error.statusCode == 409 || error.statusCode == 410) throw PhotoSnapshotChanged(error.details['current_project_version'] is int ? error.details['current_project_version'] as int : null);
      if (error.statusCode == 401 || error.statusCode == 403) rethrow;
      if (error.statusCode == 404) throw const MultibirdGalleryUnavailable('当前盒子暂不支持多鸟分类');
      if (error.statusCode == 422 && query.cursor == null) return await _scan(project, query, check, scope, onProgress);
      if (error.isTransportFailure || error.statusCode == 408 || error.statusCode == 429 || (error.statusCode ?? 0) >= 500) {
        final cached = cachedPage(project, query);
        if (cached != null) return cached;
      }
      rethrow;
    }
  }

  Future<Map<String, MultiBirdSummary>> _checkSummaries(String project, PhotoPage page, PhotoQuery query, void Function() check, {PhotoSummary? previous}) async {
    if (page.items.isEmpty) return {};
    final result = await summaries.summaries(project, expectedProjectVersion: page.projectVersion!, photoVersions: {for (final p in page.items) p.id: p.version!}, forceRefresh: true);
    check();
    if (result.source != MultiBirdReadSource.remote || result.items.length != page.items.length || page.items.any((p) => result.items[p.id]?.photoVersion != p.version || !isMultiBirdPhoto(result.items[p.id]!))) {
      throw const ProtocolCompatibilityException('multibird_gallery.membership', '多鸟列表与当前识别结果不一致，请刷新');
    }
    final original = [?previous, ...page.items];
    final matches = await _matching(original, query, check, {});
    if (!galleryEqual(original.map((p) => p.id).toList(), matches.map((p) => p.id).toList())) throw const ProtocolCompatibilityException('multibird_gallery.filter', '多鸟列表与筛选或稳定排序不一致');
    return result.items;
  }

  Future<PhotoPage> _scan(String project, PhotoQuery query, void Function() check, String scope, PhotoQueryProgressCallback? progress) async {
    final all = <PhotoSummary>[], multi = <PhotoSummary>[];
    final ids = <String>{}, cursors = <String>{};
    final verified = <String, MultiBirdSummary>{};
    final aliasCache = <String, Set<String>>{};
    int? version;
    var unknown = 0;
    String? cursor;
    do {
      check();
      final q = PhotoQuery(pageSize: 60, cursor: cursor);
      final page = legacy is PhotoFreshQueryRepository ? await (legacy as PhotoFreshQueryRepository).freshPage(project, q) : await legacy.page(project, q);
      check();
      if (page.fromCache || !page.resultComplete || page.projectVersion == null || page.projectVersion! < 0 || page.projectVersion! > 9007199254740991 || version != null && page.projectVersion != version) {
        throw PhotoSnapshotChanged(version, receivedVersion: page.projectVersion);
      }
      version ??= page.projectVersion;
      if (page.items.length > 60 || page.items.any((p) => p.version == null || p.version! < 0 || p.version! > 9007199254740991 || !ids.add(p.id))) throw const ProtocolCompatibilityException('multibird_gallery.scan', '扫描照片版本缺失或分页重复');
      if (all.length + page.items.length > _maxPhotos) throw const MultibirdGalleryUnavailable('照片较多，暂时无法完成全项目多鸟统计，请使用支持多鸟筛选的盒子');
      if (page.items.isNotEmpty) {
        final result = await summaries.summaries(project, expectedProjectVersion: version!, photoVersions: {for (final p in page.items) p.id: p.version!}, forceRefresh: true);
        check();
        if (result.source != MultiBirdReadSource.remote || result.items.length != page.items.length) throw const MultibirdGalleryUnavailable('多鸟摘要暂不可用，尚未完成全项目查找');
        for (final photo in page.items) {
          final summary = result.items[photo.id];
          if (summary == null || summary.photoVersion != photo.version || summary.availability == MultiBirdSummaryAvailability.notFound) throw PhotoSnapshotChanged(version);
          if (isMultiBirdPhoto(summary)) {
            multi.add(photo);
            verified[photo.id] = summary;
          }
          if (summary.availability != MultiBirdSummaryAvailability.ready) unknown++;
        }
      }
      all.addAll(page.items);
      final preview = await _matching(multi, query, check, aliasCache);
      check();
      progress?.call(PhotoQueryProgress(scannedCount: all.length, matchedCount: preview.length, projectVersion: version, previewItems: preview.take(query.pageSize).toList()));
      if (!page.hasMore) {
        if (page.nextCursor != null) throw const ProtocolCompatibilityException('multibird_gallery.scan', '最终页仍携带游标');
        break;
      }
      cursor = page.nextCursor;
      if (page.items.isEmpty || cursor == null || !cursors.add(cursor)) throw const ProtocolCompatibilityException('multibird_gallery.scan', '扫描分页未继续前进');
    } while (true);
    // A final version read detects changes after an empty last page as well.
    if (legacy is ProjectBatchReviewRepository) {
      final current = await (legacy as ProjectBatchReviewRepository).readProjectVersion(project);
      check();
      if (current != version) throw PhotoSnapshotChanged(current, receivedVersion: version);
    }
    final matches = await _matching(multi, query, check, aliasCache);
    check();
    final read = _GalleryRead(scope, project, query, version!, matches, multi: multi.length, unknown: unknown, matched: matches.length, scanned: all.length);
    read.summaries.addAll(verified);
    await _save(project, query, read, check);
    return _slice(read, 0);
  }

  Future<List<PhotoSummary>> _matching(List<PhotoSummary> photos, PhotoQuery query, void Function() check, Map<String, Set<String>> aliasCache) async {
    Future<Set<String>> aliases(String? text) async {
      if (text?.trim().isNotEmpty != true) return {};
      if (aliasCache.containsKey(text)) return aliasCache[text]!;
      final candidates = await legacy.searchSpecies(text!.trim());
      check();
      return aliasCache[text] = {
        for (final c in candidates) ...[c.name, c.speciesId, c.englishName, c.latinName].whereType<String>().map((s) => s.trim().toLowerCase()).where((s) => s.isNotEmpty),
      };
    }

    final species = await aliases(query.species), search = await aliases(query.search);
    final result = photos.where((photo) => _filter.matches(photo, query, speciesAliases: species, searchAliases: search)).toList();
    result.sort((a, b) {
      double score(PhotoSummary p) => p.rating?.totalScore ?? -1;
      double confidence(PhotoSummary p) => p.recognition?.candidates.firstOrNull?.confidence ?? -1;
      int time(PhotoSummary p) => p.capturedAt?.millisecondsSinceEpoch ?? 0;
      final d = switch (query.sort) {
        'filename_asc' => galleryCodePointCompare(a.filename.trim().toLowerCase(), b.filename.trim().toLowerCase()),
        'filename_desc' => galleryCodePointCompare(b.filename.trim().toLowerCase(), a.filename.trim().toLowerCase()),
        'score_desc' => score(b).compareTo(score(a)),
        'score_asc' => score(a).compareTo(score(b)),
        'confidence_desc' => confidence(b).compareTo(confidence(a)),
        'confidence_asc' => confidence(a).compareTo(confidence(b)),
        'captured_at_asc' => time(a).compareTo(time(b)),
        'recommended_desc' =>
          a.isRecommended == b.isRecommended
              ? score(b).compareTo(score(a))
              : a.isRecommended
              ? -1
              : 1,
        _ => time(b).compareTo(time(a)),
      };
      return d == 0 ? galleryCodePointCompare(a.id, b.id) : d;
    });
    return result;
  }

  String _next(_GalleryRead read, int offset) {
    final key = 'multibird-gallery-${++_sequence}';
    _cursors[key] = (read, offset);
    final reads = _cursors.values.map((e) => e.$1).toSet();
    var retained = reads.fold(0, (n, r) => n + r.items.length);
    for (final old in reads) {
      if (reads.length <= 4 && retained <= 100000) break;
      if (identical(old, read)) continue;
      _cursors.removeWhere((_, e) => identical(e.$1, old));
      retained -= old.items.length;
    }
    // Bound retained query sessions, without evicting the newest read.
    if (_cursors.length > 1000) _cursors.remove(_cursors.keys.first);
    return key;
  }

  PhotoPage _serverPage(_GalleryRead read, PhotoPage page) => PhotoPage(
    items: page.items,
    hasMore: page.hasMore,
    nextCursor: page.hasMore ? _next(read, read.items.length) : null,
    projectVersion: read.version,
    matchedCount: page.matchedCount,
    multiBirdCount: page.multiBirdCount,
    unknownBirdCount: page.unknownBirdCount,
    multiBirdMessage: page.matchedCount == null ? '已按整个项目筛选；当前盒子未提供项目统计' : null,
  );
  PhotoPage _slice(_GalleryRead read, int offset) {
    final items = read.items.skip(offset).take(read.query.pageSize).toList(), more = offset + read.query.pageSize < read.items.length;
    return PhotoPage(
      items: items,
      hasMore: more,
      nextCursor: more ? _next(read, offset + items.length) : null,
      projectVersion: read.version,
      fromCache: read.cached,
      cachedAt: read.cachedAt,
      resultComplete: !read.cached,
      cacheScope: read.cached ? PhotoCacheScope.partial : PhotoCacheScope.none,
      scannedCount: read.scanned,
      matchedCount: read.cached ? null : read.matched,
      multiBirdCount: read.cached ? null : read.multi,
      unknownBirdCount: read.cached ? null : read.unknown,
      multiBirdMessage: read.cached ? '仅显示已缓存范围内的多鸟照片，连接原盒子后可查找整个项目' : null,
    );
  }

  Future<void> _save(String project, PhotoQuery query, _GalleryRead read, void Function() check) async {
    check();
    final key = _key(project, query);
    (_cacheKeys[project] ??= {}).add(key);
    try {
      await cache.write(key, {
        'schema_version': 1,
        'device_id': deviceId(),
        'project_id': project,
        'version': read.version,
        'saved_at': DateTime.now().toUtc().toIso8601String(),
        'items': read.items.map((p) => p.toJson()).toList(),
        'summaries': {for (final p in read.items) p.id: read.summaries[p.id]!.toJson()},
      });
    } catch (_) {
      /* Storage failure does not invalidate a verified online result. */
    }
    check();
  }

  @override
  PhotoPage? cachedPage(String projectId, PhotoQuery query) {
    if (!query.multiBirdOnly) return legacy is PhotoCachedQueryRepository ? (legacy as PhotoCachedQueryRepository).cachedPage(projectId, query) : null;
    try {
      final normalized = query.copyWith(pageSize: query.pageSize.clamp(1, 60));
      final raw = cache.read<Map>(_key(projectId, normalized));
      if (raw == null || raw['schema_version'] != 1 || raw['device_id'] != deviceId() || raw['project_id'] != projectId) return null;
      final version = galleryInt(Map<String, dynamic>.from(raw), 'version');
      final photos = (raw['items'] as List).map((p) => PhotoSummary.fromJson(galleryObject(p))).toList();
      final summaries = galleryObject(raw['summaries']);
      if (photos.any((p) {
        final s = MultiBirdSummary.fromJson(galleryObject(summaries[p.id]));
        return s.fileId != p.id || s.photoVersion != p.version || !isMultiBirdPhoto(s);
      })) {
        return null;
      }
      if (photos.any((p) => p.version == null) || photos.map((p) => p.id).toSet().length != photos.length) return null;
      (_cacheKeys[projectId] ??= {}).add(_key(projectId, normalized));
      return _slice(_GalleryRead(_scope, projectId, normalized, version, photos, cached: true, cachedAt: DateTime.tryParse(raw['saved_at']?.toString() ?? '')), 0);
    } catch (_) {
      return null;
    }
  }

  Future<PhotoPage> _offline(String project, PhotoQuery query, void Function() check) async {
    if (query.cursor != null) {
      final entry = _cursors[query.cursor];
      if (entry != null && entry.$1.cached && entry.$1.scope == _scope && entry.$1.project == project && galleryEqual(entry.$1.query.toJson(), query.toJson())) return _slice(entry.$1, entry.$2);
      throw const MultibirdGalleryUnavailable('离线分页已失效，请重新加载已缓存范围');
    }
    final cached = cachedPage(project, query);
    if (cached != null) return cached;
    throw const MultibirdGalleryUnavailable('尚无已核对的多鸟缓存，请连接原盒子查找整个项目');
  }

  @override
  Future<void> invalidateLocalQueries(String batchId, {Iterable<AppDataChange> changes = const []}) async {
    _projectEpochs[batchId] = (_projectEpochs[batchId] ?? 0) + 1;
    _cursors.removeWhere((_, entry) => entry.$1.project == batchId);
    if (changes.isNotEmpty) {
      for (final key in _cacheKeys.remove(batchId) ?? <String>{}) {
        await cache.remove(key);
      }
    }
    if (legacy is PhotoQueryExecutionRepository) await (legacy as PhotoQueryExecutionRepository).invalidateLocalQueries(batchId, changes: changes);
  }

  @override
  Future<List<SceneSummary>> scenes(String batchId) => legacy.scenes(batchId);
  @override
  Future<List<SpeciesCandidate>> searchSpecies(String query) => legacy.searchSpecies(query);
  @override
  Future<BatchOperationOutcome> batchOperation(String batchId, List<String> ids, String operation, {required int version, Object? value}) => legacy.batchOperation(batchId, ids, operation, version: version, value: value);
  @override
  Future<int> readProjectVersion(String projectId) => (legacy as ProjectBatchReviewRepository).readProjectVersion(projectId);
  @override
  Future<BatchOperationOutcome> reviewBatch(String projectId, List<String> ids, String operation, {Object? value}) => (legacy as ProjectBatchReviewRepository).reviewBatch(projectId, ids, operation, value: value);
}

class _GalleryRead {
  _GalleryRead(this.scope, this.project, this.query, this.version, this.items, {this.capabilities, this.multi, this.unknown, this.matched, this.scanned = 0, this.serverCursor, this.cached = false, this.cachedAt});
  final String scope, project;
  final PhotoQuery query;
  final int version, scanned;
  final List<PhotoSummary> items;
  final summaries = <String, MultiBirdSummary>{};
  final MultibirdGalleryCapabilities? capabilities;
  final int? multi, unknown, matched;
  String? serverCursor;
  final bool cached;
  final DateTime? cachedAt;
}
