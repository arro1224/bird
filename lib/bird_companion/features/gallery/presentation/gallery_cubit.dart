import 'dart:async';
import 'dart:convert';

import 'package:aves/bird_companion/core/models/photo_models.dart';
import 'package:aves/bird_companion/core/models/review_models.dart';
import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/features/batches/domain/batch_repository.dart';
import 'package:aves/bird_companion/core/session/session_refresh_coordinator.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/features/gallery/domain/gallery_timing.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_query_plan.dart';
import 'package:aves/bird_companion/features/gallery/domain/photo_repository.dart';
import 'package:aves/bird_companion/core/storage/local_cache.dart';
// 视图缓存键已移到 core/storage；保留导出，旧调用点与测试不受影响。
export 'package:aves/bird_companion/core/storage/local_cache.dart' show albumViewCacheKey;
import 'package:aves/bird_companion/core/storage/pending_operation_store.dart';
import 'package:aves/bird_companion/core/sync/pending_operation.dart';
import 'package:aves/bird_companion/features/review/data/review_checkpoint_store.dart';
import 'package:aves/bird_companion/features/settings/data/settings_store.dart';
import 'package:aves/bird_companion/features/gallery/domain/review_count_reducer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_repository.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_summaries.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';

PhotoQuery resolveInitialPhotoQuery({
  required PhotoQuery fallback,
  required Map<dynamic, dynamic>? savedView,
  required bool restoreSavedView,
  String? preferredSort,
}) {
  var restored = !restoreSavedView || savedView == null ? fallback : PhotoQuery.fromJson(Map<String, dynamic>.from(savedView));
  if (restoreSavedView && savedView != null && !const {2, 3}.contains(savedView['view_schema_version']) && restored.keepState == 'pending') {
    restored = PhotoQuery.fromJson({...restored.toJson(), 'keep_state': null, 'analysis_state': null, 'recognition_state': 'needs_review'});
  }
  return preferredSort == null ? restored : restored.copyWith(sort: preferredSort, clearCursor: true);
}

enum GalleryCountsStatus { unread, loading, fresh, stale }

enum GalleryBirdSummaryStatus { hidden, loading, fresh, cache, unavailable, needsVersion, failed }

class GalleryState {
  const GalleryState({
    this.loading = false,
    this.recognizing = false,
    this.refreshPending = false,
    this.items = const [],
    this.query = const PhotoQuery(),
    this.hasMore = true,
    this.fromCache = false,
    this.cachedAt,
    this.pendingOperationCount = 0,
    this.conflictOperationCount = 0,
    this.conflictFileIds = const [],
    this.pendingCount,
    this.keepCount,
    this.discardCount,
    this.recognizedCount,
    this.filteredCount,
    this.countsStatus = GalleryCountsStatus.unread,
    this.countsUpdatedAt,
    this.countsNeedVersionCheck = false,
    this.error,
    this.gridColumns = 3,
    this.showRatingOverlay = true,
    this.filtering = false,
    this.scannedCount = 0,
    this.matchedCount = 0,
    this.resultComplete = true,
    this.cacheScope = PhotoCacheScope.none,
    this.countsFromLocalCache = false,
    this.projectVersion,
    this.birdSummaries = const {},
    this.birdSummaryStatus = GalleryBirdSummaryStatus.hidden,
    this.multiBirdCount,
    this.unknownBirdCount,
    this.multiBirdMessage,
  });
  final bool loading, hasMore;
  final bool recognizing, refreshPending;

  bool get liveCategory => recognizing && !query.multiBirdOnly && (query.recognitionState != null || query.analysisState == 'skipped');

  // Only a complete, batch-wide category query can replace the category
  // total. Never equate a page length or a narrowed search to the total.
  int? get categoryTotal {
    if (loading || filtering || fromCache || !resultComplete && !refreshPending || query.activeLabels.length != 1 || (hasMore && matchedCount <= items.length)) return null;
    return matchedCount;
  }

  final bool fromCache;
  final List<PhotoSummary> items;
  final PhotoQuery query;
  final DateTime? cachedAt;
  final int pendingOperationCount;
  final int conflictOperationCount;
  final List<String> conflictFileIds;
  final int? pendingCount;
  final int? keepCount;
  final int? discardCount;
  final int? recognizedCount, filteredCount;
  final GalleryCountsStatus countsStatus;
  final DateTime? countsUpdatedAt;
  final bool countsNeedVersionCheck;
  final Object? error;
  final int gridColumns;
  final bool showRatingOverlay;
  final bool filtering;
  final int scannedCount;
  final int matchedCount;
  final bool resultComplete;
  final PhotoCacheScope cacheScope;
  final bool countsFromLocalCache;
  final int? projectVersion;
  final Map<String, MultiBirdSummary> birdSummaries;
  final GalleryBirdSummaryStatus birdSummaryStatus;
  final int? multiBirdCount, unknownBirdCount;
  final String? multiBirdMessage;
  GalleryState copyWith({
    bool? loading,
    bool? recognizing,
    bool? refreshPending,
    List<PhotoSummary>? items,
    PhotoQuery? query,
    bool? hasMore,
    bool? fromCache,
    DateTime? cachedAt,
    int? pendingOperationCount,
    int? conflictOperationCount,
    List<String>? conflictFileIds,
    int? pendingCount,
    int? keepCount,
    int? discardCount,
    int? recognizedCount,
    int? filteredCount,
    GalleryCountsStatus? countsStatus,
    DateTime? countsUpdatedAt,
    bool? countsNeedVersionCheck,
    bool replaceCounts = false,
    Object? error,
    bool clearError = false,
    int? gridColumns,
    bool? showRatingOverlay,
    bool? filtering,
    int? scannedCount,
    int? matchedCount,
    bool? resultComplete,
    PhotoCacheScope? cacheScope,
    bool? countsFromLocalCache,
    int? projectVersion,
    bool clearProjectVersion = false,
    Map<String, MultiBirdSummary>? birdSummaries,
    GalleryBirdSummaryStatus? birdSummaryStatus,
    int? multiBirdCount,
    int? unknownBirdCount,
    String? multiBirdMessage,
    bool replaceMultiBird = false,
  }) => GalleryState(
    loading: loading ?? this.loading,
    recognizing: recognizing ?? this.recognizing,
    refreshPending: refreshPending ?? this.refreshPending,
    items: items ?? this.items,
    query: query ?? this.query,
    hasMore: hasMore ?? this.hasMore,
    fromCache: fromCache ?? this.fromCache,
    cachedAt: cachedAt ?? this.cachedAt,
    pendingOperationCount: pendingOperationCount ?? this.pendingOperationCount,
    conflictOperationCount: conflictOperationCount ?? this.conflictOperationCount,
    conflictFileIds: conflictFileIds ?? this.conflictFileIds,
    pendingCount: replaceCounts ? pendingCount : pendingCount ?? this.pendingCount,
    keepCount: replaceCounts ? keepCount : keepCount ?? this.keepCount,
    discardCount: replaceCounts ? discardCount : discardCount ?? this.discardCount,
    recognizedCount: replaceCounts ? recognizedCount : recognizedCount ?? this.recognizedCount,
    filteredCount: replaceCounts ? filteredCount : filteredCount ?? this.filteredCount,
    countsStatus: countsStatus ?? this.countsStatus,
    countsUpdatedAt: countsUpdatedAt ?? this.countsUpdatedAt,
    countsNeedVersionCheck: countsNeedVersionCheck ?? this.countsNeedVersionCheck,
    error: clearError ? null : error ?? this.error,
    gridColumns: gridColumns ?? this.gridColumns,
    showRatingOverlay: showRatingOverlay ?? this.showRatingOverlay,
    filtering: filtering ?? this.filtering,
    scannedCount: scannedCount ?? this.scannedCount,
    matchedCount: matchedCount ?? this.matchedCount,
    resultComplete: resultComplete ?? this.resultComplete,
    cacheScope: cacheScope ?? this.cacheScope,
    countsFromLocalCache: countsFromLocalCache ?? this.countsFromLocalCache,
    projectVersion: clearProjectVersion ? null : projectVersion ?? this.projectVersion,
    birdSummaries: birdSummaries ?? this.birdSummaries,
    birdSummaryStatus: birdSummaryStatus ?? this.birdSummaryStatus,
    multiBirdCount: replaceMultiBird ? multiBirdCount : multiBirdCount ?? this.multiBirdCount,
    unknownBirdCount: replaceMultiBird ? unknownBirdCount : unknownBirdCount ?? this.unknownBirdCount,
    multiBirdMessage: replaceMultiBird ? multiBirdMessage : multiBirdMessage ?? this.multiBirdMessage,
  );

  String? get firstConflictFileId => conflictFileIds.isEmpty ? null : conflictFileIds.first;

  GalleryReviewCounts? get reviewCounts {
    final pending = pendingCount;
    final kept = keepCount;
    final discarded = discardCount;
    if (pending == null || kept == null || discarded == null) return null;
    return GalleryReviewCounts(
      pending: pending,
      kept: kept,
      discarded: discarded,
    );
  }
}

class GalleryCubit extends Cubit<GalleryState> {
  GalleryCubit(
    this._repo,
    this.batchId, [
    SessionRefreshCoordinator? refreshCoordinator,
    AppDataChangeBus? dataChanges,
    this._cache,
    this._pendingOperations,
    this._activeDeviceId,
    this._checkpointStore,
    this._settingsStore,
    this._batchSummaries,
    this._multiBirdSummaries,
  ]) : super(
         GalleryState(
           gridColumns: _settingsGridColumns(_settingsStore),
           showRatingOverlay: _settingsShowRatingOverlay(_settingsStore),
         ),
       ) {
    _boundDevice = _currentDevice;
    _refreshSubscription = refreshCoordinator?.changes.listen((_) => _queueBackgroundRefresh());
    _dataSubscription = dataChanges?.changes
        .where(
          (change) => change.affects(AppDataResource.photos) || change.affects(AppDataResource.batches) || change.affects(AppDataResource.cache) || change.affects(AppDataResource.photoPreferences),
        )
        .listen(_handleDataChange);
  }
  final PhotoRepository _repo;
  final String batchId;
  final LocalCache? _cache;
  final PendingOperationStore? _pendingOperations;
  final String? Function()? _activeDeviceId;
  final ReviewCheckpointStore? _checkpointStore;
  final SettingsStore? _settingsStore;
  final BatchSummaryReader? _batchSummaries;
  final MultiBirdSummaries? _multiBirdSummaries;
  int _birdSummaryEpoch = 0, _birdVersionRetries = 0;
  Future<void>? _summaryRefresh;
  bool _summaryRefreshQueued = false;
  int _summaryEpoch = 0;
  int? _summaryVersion;
  int? _analyzedCount;
  bool _loadMoreQueued = false;
  StreamSubscription<int>? _refreshSubscription;
  StreamSubscription<AppDataChange>? _dataSubscription;
  Timer? _searchDebounce;
  Timer? _backgroundRefresh;
  final _pendingChanges = <AppDataChange>{};
  var _reconnectQueued = false;
  var _drainingChanges = false;
  var _closing = false;
  String? _boundDevice;
  int? _displayedProjectVersion;
  int? _highestProjectVersion;
  int _versionReadAttempts = 0;
  bool _backgroundPaused = false;
  void Function(Map<String, dynamic>)? diagnostic;

  void _record(String event, {PhotoQuery? query, int? version, String? outcome, bool? automatic, PhotoPage? page}) {
    try {
      diagnostic?.call({
        'event': event,
        'device_id': _boundDevice,
        'project_id': batchId,
        'request_generation': _requestGeneration,
        'current_project_version': _highestProjectVersion,
        'returned_project_version': version,
        'outcome': outcome,
        'automatic': ?automatic,
        if (query?.recognitionState != null) 'category': query!.recognitionState,
        if (page != null) ...{
          'visible_count': page.items.length,
          'scanned_count': page.scannedCount,
          'matched_count': page.matchedCount ?? page.items.length,
          'result_complete': page.resultComplete,
          'queued_changes': _pendingChanges.length,
        },
        if (query != null)
          'request_kind': query.keepState != null
              ? 'gallery_keep_state'
              : PhotoQueryPlan(query).requiresLocalScan
              ? 'gallery_filtered'
              : 'gallery_all',
      });
    } catch (_) {
      /* Recording cannot decide whether a snapshot is applied. */
    }
  }

  void _observeVersion(int? version) {
    if (version != null && version > (_highestProjectVersion ?? -1)) _highestProjectVersion = version;
  }

  void _deferSnapshot(PhotoSnapshotChanged error) {
    _observeVersion(error.requiredVersion);
    _reconnectQueued = true;
    _versionReadAttempts++;
    _backgroundPaused = _versionReadAttempts >= 3;
    _record('gallery_snapshot_deferred', version: error.receivedVersion, outcome: _backgroundPaused ? 'manual_retry' : 'retry');
    emit(
      state.copyWith(
        loading: false,
        filtering: false,
        hasMore: false,
        resultComplete: false,
        refreshPending: !_backgroundPaused,
        items: _backgroundPaused && state.query.multiBirdOnly ? const [] : null,
        replaceMultiBird: state.query.multiBirdOnly,
        error: _backgroundPaused ? error : null,
      ),
    );
  }

  void _checkSnapshot(PhotoPage page, {bool append = false}) {
    final version = page.projectVersion;
    if ((_highestProjectVersion != null && (version == null || version < _highestProjectVersion!)) || (append && version != _displayedProjectVersion)) {
      final highest = version == null || (_highestProjectVersion ?? -1) > version ? _highestProjectVersion : version;
      throw PhotoSnapshotChanged(highest, receivedVersion: version);
    }
  }

  String? _runningQueryKey;
  Future<void>? _runningRefresh;
  int _requestGeneration = 0;
  PhotoQueryCancellationToken? _activeCancellation;
  GalleryTiming? _visibleTiming;

  GalleryTiming? get visibleTiming => _visibleTiming;
  String? get _currentDevice => _activeDeviceId?.call()?.trim();

  int? _albumColumns;
  int get albumColumns => _albumColumns ?? (state.gridColumns == 4 ? 2 : state.gridColumns.clamp(2, 3));

  void chooseColumns(int columns) {
    _albumColumns = columns.clamp(2, 3);
    emit(state.copyWith(gridColumns: _albumColumns));
  }

  Future<void> restoreAndRefresh(
    PhotoQuery fallback, {
    bool restoreSavedView = true,
    bool exactQuery = false,
    GalleryTiming? timing,
  }) async {
    if (exactQuery) {
      await refresh(query: fallback.copyWith(clearCursor: true), timing: timing, force: true);
      return;
    }
    final raw = restoreSavedView ? _cache?.read<Map>(_viewCacheKey()) : null;
    final preferences = _settingsStore?.read();
    final newAlbum = _settingsStore is BirdSettingsStore && _cache?.read<Map>(BirdSettingsStore.cacheKey) == null;
    final preferredFallback = preferences == null || newAlbum
        ? fallback
        : _applyPhotoDefaults(
            fallback.copyWith(
              sort: photoQuerySortFromPreference(preferences.sortOrder),
              clearCursor: true,
            ),
            preferences,
          );
    final restored = resolveInitialPhotoQuery(
      fallback: preferredFallback,
      savedView: raw,
      restoreSavedView: restoreSavedView,
      preferredSort: preferences == null ? null : photoQuerySortFromPreference(preferences.sortOrder),
    );
    await refresh(query: restored, timing: timing, force: true);
  }

  /// Seeds the batch summary counters carried by the route into retained
  /// gallery state. Route values remain stale until a fresh summary arrives.
  void seedReviewCounts({
    int? pendingCount,
    int? keepCount,
    int? discardCount,
  }) {
    if (isClosed || (pendingCount == null && keepCount == null && discardCount == null)) {
      return;
    }
    emit(
      state.copyWith(
        pendingCount: pendingCount == null ? null : _nonNegative(pendingCount),
        keepCount: keepCount == null ? null : _nonNegative(keepCount),
        discardCount: discardCount == null ? null : _nonNegative(discardCount),
        countsStatus: GalleryCountsStatus.stale,
        countsNeedVersionCheck: true,
      ),
    );
  }

  void applyBatchSummary(BatchSummary summary, {required String? deviceId}) {
    if (_closing || isClosed || summary.id != batchId || deviceId != _currentDevice || summary.countsDeviceId != null && summary.countsDeviceId != deviceId) return;
    if (summary.projectVersion != null && summary.projectVersion! < (_highestProjectVersion ?? -1)) {
      emit(state.copyWith(countsStatus: GalleryCountsStatus.stale, countsNeedVersionCheck: true));
      return;
    }
    if (state.countsFromLocalCache) return;
    final previousTime = state.countsUpdatedAt;
    if (previousTime != null && (summary.countsUpdatedAt == null || summary.countsUpdatedAt!.isBefore(previousTime))) return;
    if (summary.countsFromCache && state.countsStatus != GalleryCountsStatus.unread && previousTime != null) return;
    if (_summaryVersion != null && summary.projectVersion != null && summary.projectVersion! < _summaryVersion!) return;
    final recognizing = const {'analyzing', 'recognizing', 'processing'}.contains(summary.state);
    if (recognizing && state.recognizing && summary.projectVersion == _summaryVersion && summary.analyzedCount < (_analyzedCount ?? 0)) return;
    _summaryVersion = summary.projectVersion;
    _analyzedCount = summary.analyzedCount;
    final hasPending = _operationCounts().pending > 0;
    emit(
      state.copyWith(
        recognizing: recognizing,
        pendingCount: summary.pendingReviewCount,
        recognizedCount: summary.recognizedCount,
        filteredCount: summary.filteredCount,
        keepCount: hasPending ? state.keepCount ?? summary.keepCount : summary.keepCount,
        discardCount: hasPending ? state.discardCount ?? summary.discardCount : summary.discardCount,
        replaceCounts: true,
        countsUpdatedAt: summary.countsUpdatedAt,
        countsStatus: summary.countsFromCache || hasPending ? GalleryCountsStatus.stale : GalleryCountsStatus.fresh,
        countsNeedVersionCheck: summary.recognizedCount == null || summary.filteredCount == null,
      ),
    );
  }

  Future<void> refreshSummary({bool force = false}) {
    final source = _batchSummaries;
    if (source == null || _closing || isClosed) return Future.value();
    final running = _summaryRefresh;
    if (running != null) {
      if (!force) return running;
      _summaryEpoch++;
      _summaryRefreshQueued = true;
      return () async {
        await running;
        final next = _summaryRefresh;
        if (next != null && !identical(next, running)) await next;
      }();
    }
    final updated = state.countsUpdatedAt;
    if (!force && updated != null && DateTime.now().difference(updated) < const Duration(seconds: 10) && state.countsStatus == GalleryCountsStatus.fresh) return Future.value();
    final epoch = ++_summaryEpoch;
    final device = _boundDevice;
    final startedAt = DateTime.now();
    if (state.countsUpdatedAt == null) emit(state.copyWith(countsStatus: GalleryCountsStatus.loading));
    final task = () async {
      try {
        final summary = await source.summary(batchId).timeout(const Duration(seconds: 10));
        if (_closing || isClosed || epoch != _summaryEpoch || device != _currentDevice) return;
        if (state.countsUpdatedAt?.isAfter(startedAt) == true) return;
        if (summary == null) throw StateError('No current project summary');
        applyBatchSummary(summary, deviceId: device);
      } catch (_) {
        if (!_closing && !isClosed && epoch == _summaryEpoch && device == _currentDevice) {
          emit(state.copyWith(countsStatus: state.pendingCount == null ? GalleryCountsStatus.unread : GalleryCountsStatus.stale));
        }
      }
    }();
    _summaryRefresh = task;
    unawaited(
      task.whenComplete(() {
        if (!identical(_summaryRefresh, task)) return;
        _summaryRefresh = null;
        if (_summaryRefreshQueued && !_closing) {
          _summaryRefreshQueued = false;
          unawaited(refreshSummary(force: true));
        }
      }),
    );
    return task;
  }

  void search(String value) {
    _bindCurrentDevice();
    _searchDebounce?.cancel();
    _cancelActiveQuery(invalidateGeneration: true);
    final query = state.query.copyWith(search: value.trim(), clearCursor: true);
    emit(_queryStartState(query, loading: false, filtering: false));
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _searchDebounce = null;
      unawaited(refresh(query: query));
    });
  }

  GalleryState _queryStartState(PhotoQuery query, {required bool loading, required bool filtering}) {
    final repository = _repo;
    final cached = !state.recognizing && repository is PhotoCachedQueryRepository ? (repository as PhotoCachedQueryRepository).cachedPage(batchId, query) : null;
    final changed = jsonEncode(query.toJson()) != jsonEncode(state.query.copyWith(clearCursor: true).toJson());
    final operations = _operationCounts();
    return _withCachedCounts(
      state.copyWith(
        query: query,
        refreshPending: false,
        loading: loading,
        filtering: filtering,
        items: cached?.items ?? (changed ? const [] : state.items),
        hasMore: false,
        fromCache: cached?.fromCache ?? (changed ? false : state.fromCache),
        cachedAt: cached?.cachedAt,
        scannedCount: cached?.scannedCount ?? 0,
        matchedCount: cached?.matchedCount ?? 0,
        resultComplete: false,
        cacheScope: cached?.cacheScope ?? PhotoCacheScope.none,
        pendingOperationCount: operations.pending,
        conflictOperationCount: operations.conflict,
        conflictFileIds: operations.conflictFileIds,
        clearError: true,
        birdSummaries: const {},
        birdSummaryStatus: GalleryBirdSummaryStatus.hidden,
        clearProjectVersion: true,
        replaceMultiBird: true,
      ),
      cached,
    );
  }

  GalleryState _withCachedCounts(GalleryState source, PhotoPage? page) {
    final counts = page?.cachedCounts;
    if (counts == null) return source.copyWith(countsFromLocalCache: false);
    return source.copyWith(
      countsFromLocalCache: true,
      countsStatus: GalleryCountsStatus.stale,
      recognizedCount: counts.recognized,
      pendingCount: counts.needsReview,
      filteredCount: counts.filtered,
      keepCount: counts.kept,
      discardCount: counts.discarded,
    );
  }

  Future<void> refresh({PhotoQuery? query, GalleryTiming? timing, bool force = false}) => _refresh(query: query, timing: timing, preferFresh: force);

  Future<void> _refresh({PhotoQuery? query, GalleryTiming? timing, bool preferFresh = false, bool automatic = false}) {
    if (_closing || isClosed) return Future.value();
    _bindCurrentDevice();
    if (!automatic) {
      _backgroundPaused = false;
      _versionReadAttempts = 0;
      _birdVersionRetries = 0;
    }
    final q = (query ?? state.query).copyWith(clearCursor: true);
    preferFresh = preferFresh || state.recognizing;
    final key = jsonEncode({...q.toJson(), if (preferFresh) 'fresh_read': true});
    final running = _runningRefresh;
    if (running != null && _runningQueryKey == key) {
      timing?.event('query_joined');
      return running;
    }
    _searchDebounce?.cancel();
    _searchDebounce = null;
    final queued = automatic && _loadMoreQueued;
    _cancelActiveQuery();
    _loadMoreQueued = queued;
    final device = _boundDevice;
    unawaited(refreshSummary(force: query == null));
    final task = _executeRefresh(q, device, timing, preferFresh: preferFresh, automatic: automatic);
    _runningQueryKey = key;
    _runningRefresh = task;
    unawaited(
      task.whenComplete(() {
        if (!identical(_runningRefresh, task)) return;
        _runningRefresh = null;
        _runningQueryKey = null;
        if (!_drainingChanges && _loadMoreQueued) {
          _loadMoreQueued = false;
          if (state.error == null && state.hasMore) unawaited(loadMore());
        }
        _scheduleBackgroundRefresh();
      }),
    );
    return task;
  }

  Future<void> _executeRefresh(PhotoQuery q, String? device, GalleryTiming? timing, {required bool preferFresh, required bool automatic}) async {
    final generation = ++_requestGeneration;
    final filtering = q.multiBirdOnly || PhotoQueryPlan(q).requiresLocalScan;
    final trace = timing ?? GalleryTiming.start();
    trace?.event('query_start', {
      'automatic': automatic,
      'local_scan': filtering,
      'recognized_only': q.recognitionState == 'recognized',
    });
    _record('gallery_query_started', query: q, automatic: automatic);
    final cancellationToken = PhotoQueryCancellationToken(isCurrent: () => _isCurrent(generation, device));
    _activeCancellation = cancellationToken;
    if (!automatic) emit(_queryStartState(q, loading: true, filtering: filtering));
    try {
      void progress(PhotoQueryProgress update) {
        if (!automatic) _onQueryProgress(generation, device, update, trace);
      }

      Future<PhotoPage> load() async {
        final first = await (preferFresh && _repo is PhotoFreshQueryRepository
            ? (_repo as PhotoFreshQueryRepository).freshPage(batchId, q, cancellationToken: cancellationToken, onProgress: progress)
            : _repo is PhotoQueryExecutionRepository
            ? (_repo as PhotoQueryExecutionRepository).pageWithProgress(batchId, q, cancellationToken: cancellationToken, onProgress: progress)
            : _repo.page(batchId, q));
        cancellationToken.throwIfCancelled();
        if (!automatic || state.items.isEmpty) return first;
        return _restoreWindow(first, q, cancellationToken);
      }

      final p = await (trace == null ? load() : trace.run(load));
      if (!_isCurrent(generation, device)) {
        trace?.event('superseded');
        return;
      }
      if (automatic && state.items.isNotEmpty && (!p.resultComplete || p.cacheScope == PhotoCacheScope.partial)) {
        // An incomplete fallback cannot prove that visible files disappeared.
        emit(state.copyWith(loading: false, filtering: false, hasMore: false, resultComplete: false, refreshPending: false));
        return;
      }
      _checkSnapshot(p);
      final version = p.projectVersion;
      _observeVersion(version);
      _displayedProjectVersion = version;
      if (!p.fromCache && version != null) {
        _pendingChanges.removeWhere((change) => change is ProjectFilesChanged && change.version <= version);
        trace?.event('project_snapshot_applied', {'version': version});
      }
      _versionReadAttempts = 0;
      _backgroundPaused = false;
      _record('gallery_snapshot_applied', query: q, version: version, automatic: automatic, page: p, outcome: p.fromCache ? 'cache' : 'network');
      final operationCounts = _operationCounts();
      final hadCachedCounts = state.countsFromLocalCache;
      _visibleTiming = trace;
      if (trace != null) {
        trace.event('result_ready', {
          'visible': p.items.length,
          'scanned': p.scannedCount,
          'matched': p.matchedCount ?? p.items.length,
          'requests': trace.requests,
          'from_cache': p.fromCache,
          'cache_scope': p.cacheScope.name,
          'complete': p.resultComplete,
        });
      }
      emit(
        _withCachedCounts(
          state.copyWith(
            loading: false,
            filtering: false,
            items: p.items,
            clearError: true,
            replaceMultiBird: true,
            multiBirdCount: p.multiBirdCount,
            unknownBirdCount: p.unknownBirdCount,
            multiBirdMessage: p.multiBirdMessage,
            projectVersion: p.projectVersion,
            clearProjectVersion: p.projectVersion == null,
            query: q.next(p.nextCursor),
            hasMore: p.hasMore && p.nextCursor != null,
            fromCache: p.fromCache,
            cachedAt: p.cachedAt,
            scannedCount: p.scannedCount,
            matchedCount: p.matchedCount ?? p.items.length,
            resultComplete: p.resultComplete && _pendingChanges.isEmpty,
            refreshPending: p.resultComplete && _pendingChanges.isNotEmpty,
            cacheScope: p.cacheScope,
            pendingOperationCount: operationCounts.pending,
            conflictOperationCount: operationCounts.conflict,
            conflictFileIds: operationCounts.conflictFileIds,
          ),
          p,
        ),
      );
      unawaited(_refreshBirdSummaries());
      if (hadCachedCounts && p.cachedCounts == null) unawaited(refreshSummary(force: true));
      if (automatic) return;
      await _cache?.write(albumViewCacheKey(deviceNamespace: device, projectId: batchId), {
        ...q.toJson(),
        'view_schema_version': q.multiBirdOnly ? 3 : 2,
        // 任务页复制入口会复用这份视图；带上时间，避免几天前的筛选被当成这次的范围。
        'view_saved_at': DateTime.now().toUtc().toIso8601String(),
      });
      if (_isCurrent(generation, device) && device != null && device.isNotEmpty) {
        try {
          // A new browse filter must not change the scope of an existing photo checkpoint.
          if (_checkpointStore?.read(deviceId: device, batchId: batchId)?.fileId == null) {
            await _checkpointStore?.updateQuery(
              deviceId: device,
              batchId: batchId,
              query: q,
            );
          }
        } catch (_) {
          // Query persistence is a resume aid and must not turn a successful
          // gallery request into a visible load failure.
        }
      }
    } on PhotoSnapshotChanged catch (error) {
      if (_isCurrent(generation, device)) _deferSnapshot(error);
    } on PhotoQueryCancelled {
      trace?.event('cancelled');
      if (!_isCurrent(generation, device)) return;
      _deferSnapshot(PhotoSnapshotChanged(_highestProjectVersion));
    } catch (e) {
      trace?.event('query_failed', {'error_type': e.runtimeType.toString()});
      if (!_isCurrent(generation, device)) return;
      _backgroundPaused = true;
      final authFailure = e is ApiException && (e.statusCode == 401 || e.statusCode == 403);
      emit(state.copyWith(loading: false, filtering: false, error: e, resultComplete: false, refreshPending: false, hasMore: false, items: q.multiBirdOnly && authFailure ? const [] : null, replaceMultiBird: q.multiBirdOnly));
    } finally {
      if (identical(_activeCancellation, cancellationToken)) {
        _activeCancellation = null;
        _scheduleBackgroundRefresh();
      }
    }
  }

  // Re-read the already visible window under ONE new cursor/version. Keep
  // surviving IDs in place and append arrivals. An explicit refresh or a
  // different filter returns to the requested sort order.
  Future<PhotoPage> _restoreWindow(PhotoPage first, PhotoQuery q, PhotoQueryCancellationToken token) async {
    _checkSnapshot(first);
    final old = state.items;
    final missing = old.map((photo) => photo.id).toSet();
    final fresh = <String, PhotoSummary>{};
    final seen = <String>{};
    var page = first;
    while (true) {
      if (!page.resultComplete || page.cacheScope == PhotoCacheScope.partial) return page;
      final previousCount = fresh.length;
      for (final photo in page.items) {
        missing.remove(photo.id);
        fresh[photo.id] = photo;
      }
      final cursor = page.nextCursor;
      if (!page.hasMore) break;
      if (cursor == null || cursor.isEmpty || !seen.add(cursor) || fresh.length == previousCount) throw StateError('照片分页未能继续');
      // Local scan cursors only slice the in-memory result. Server paging
      // stays bounded to the old depth plus one page of possible insertions.
      if (fresh.length >= old.length && (missing.isEmpty || !PhotoQueryPlan.isLocalCursor(cursor) && fresh.length >= old.length + q.pageSize)) break;
      final next = q.next(cursor);
      page = await (_repo is PhotoQueryExecutionRepository ? (_repo as PhotoQueryExecutionRepository).pageWithProgress(batchId, next, cancellationToken: token) : _repo.page(batchId, next));
      token.throwIfCancelled();
      _checkSnapshot(page);
      if (page.projectVersion != first.projectVersion) {
        throw PhotoSnapshotChanged([first.projectVersion, page.projectVersion].whereType<int>().fold<int?>(null, (a, b) => a == null || b > a ? b : a), receivedVersion: page.projectVersion);
      }
    }
    final items = <PhotoSummary>[
      for (final previous in old) ?fresh.remove(previous.id),
      ...fresh.values,
    ];
    return PhotoPage(
      items: items,
      hasMore: page.hasMore,
      nextCursor: page.nextCursor,
      fromCache: first.fromCache,
      cachedAt: first.cachedAt,
      cacheScope: first.cacheScope,
      scannedCount: first.scannedCount,
      matchedCount: first.matchedCount,
      cachedCounts: first.cachedCounts,
      projectVersion: first.projectVersion,
      multiBirdCount: first.multiBirdCount,
      unknownBirdCount: first.unknownBirdCount,
      multiBirdMessage: first.multiBirdMessage,
    );
  }

  void cancelFiltering() {
    if (_closing || isClosed || _bindCurrentDevice()) return;
    if (!state.filtering) return;
    _cancelActiveQuery(invalidateGeneration: true);
    _backgroundRefresh?.cancel();
    _backgroundRefresh = null;
    _reconnectQueued = false;
    final changes = _pendingChanges.toList();
    _pendingChanges.clear();
    if (changes.isNotEmpty) unawaited(_invalidate(changes));
    emit(state.copyWith(loading: false, filtering: false, hasMore: false));
  }

  /// Applies only confirmed batch-operation successes to the visible gallery.
  ///
  /// The following refresh remains authoritative, but retaining this local
  /// view prevents a refresh failure from reverting a successful decision on
  /// screen. Photos that no longer match an active keep-state filter are
  /// removed immediately.
  void applyKeepState(Iterable<String> succeededIds, KeepState keepState) {
    if (isClosed) return;
    final ids = succeededIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
    if (ids.isEmpty) return;

    final previousById = {
      for (final photo in state.items)
        if (ids.contains(photo.id)) photo.id: KeepStateWireValue.fromWire(photo.keepState),
    };
    applyReviewTransitions([
      for (final id in ids)
        if (previousById[id] case final before?)
          ReviewStateTransition(
            fileId: id,
            before: before,
            after: keepState,
          ),
    ]);
  }

  /// Applies one confirmed transition set to both photos and header counters.
  void applyReviewTransitions(
    Iterable<ReviewStateTransition> transitions, {
    bool updateCounters = true,
  }) {
    if (isClosed) return;
    final byId = <String, ReviewStateTransition>{};
    for (final transition in transitions) {
      final id = transition.fileId.trim();
      if (id.isEmpty) continue;
      byId[id] = ReviewStateTransition(
        fileId: id,
        before: transition.before,
        after: transition.after,
      );
    }
    if (byId.isEmpty) return;

    var changed = false;
    final patched = state.items
        .map((photo) {
          final transition = byId[photo.id];
          if (transition == null) return photo;
          final wireValue = transition.after.wireValue;
          if (photo.keepState == wireValue) return photo;
          changed = true;
          return photo.copyWith(keepState: wireValue);
        })
        .toList(growable: false);

    final activeKeepState = state.query.keepState;
    final visible = activeKeepState == null
        ? patched
        : patched
              .where(
                (photo) => KeepStateWireValue.fromWire(photo.keepState).wireValue == activeKeepState,
              )
              .toList(growable: false);
    final removedCount = patched.length - visible.length;
    final matchedCount = removedCount == 0 ? state.matchedCount : (state.matchedCount - removedCount).clamp(0, state.matchedCount).toInt();
    final currentCounts = state.reviewCounts;
    final updatedCounts = currentCounts == null
        ? null
        : updateCounters
        ? applyReviewStateTransitions(currentCounts, byId.values)
        : currentCounts;
    if (!changed && updatedCounts == currentCounts) return;
    emit(
      state.copyWith(
        items: visible,
        matchedCount: matchedCount,
        pendingCount: updatedCounts?.pending,
        keepCount: updatedCounts?.kept,
        discardCount: updatedCounts?.discarded,
      ),
    );
  }

  void _onQueryProgress(int generation, String? device, PhotoQueryProgress progress, GalleryTiming? trace) {
    if (!_isCurrent(generation, device) || progress.complete) return;
    if (_highestProjectVersion != null && (progress.projectVersion == null || progress.projectVersion! < _highestProjectVersion!)) return;
    final preview = progress.previewItems;
    if (preview != null) {
      _visibleTiming = trace;
      trace?.event('preview_ready', {'visible': preview.length, 'scanned': progress.scannedCount});
    }
    emit(
      state.copyWith(
        items: preview,
        hasMore: preview == null ? null : false,
        fromCache: preview == null ? null : progress.fromCache,
        scannedCount: progress.scannedCount,
        matchedCount: progress.matchedCount,
        projectVersion: state.query.multiBirdOnly ? progress.projectVersion : null,
      ),
    );
  }

  void _cancelActiveQuery({bool invalidateGeneration = false}) {
    _birdSummaryEpoch++;
    _loadMoreQueued = false;
    _activeCancellation?.cancel();
    _activeCancellation = null;
    _runningRefresh = null;
    _runningQueryKey = null;
    if (invalidateGeneration) _requestGeneration++;
  }

  bool _isCurrent(int generation, String? device) => !_closing && !isClosed && generation == _requestGeneration && device == _currentDevice;

  bool _bindCurrentDevice() {
    final device = _currentDevice;
    if (device == _boundDevice) return false;
    _boundDevice = device;
    _summaryVersion = null;
    _analyzedCount = null;
    _displayedProjectVersion = null;
    _highestProjectVersion = null;
    _versionReadAttempts = 0;
    _backgroundPaused = false;
    _summaryEpoch++;
    _summaryRefresh = null;
    _summaryRefreshQueued = false;
    _cancelActiveQuery(invalidateGeneration: true);
    _searchDebounce?.cancel();
    _searchDebounce = null;
    _backgroundRefresh?.cancel();
    _backgroundRefresh = null;
    _pendingChanges.clear();
    _reconnectQueued = false;
    _visibleTiming = null;
    emit(
      GalleryState(
        query: state.query.copyWith(clearCursor: true),
        hasMore: false,
        gridColumns: state.gridColumns,
        showRatingOverlay: state.showRatingOverlay,
      ),
    );
    return true;
  }

  void _handleDataChange(AppDataChange change) {
    if (_closing || isClosed) return;
    if (change is RecordsDeleted && change.deviceId == _currentDevice && change.ids.contains(batchId)) {
      _requestGeneration++;
      _summaryEpoch++;
      _pendingChanges.clear();
      _activeCancellation?.cancel();
      _searchDebounce?.cancel();
      _closing = true;
      emit(const GalleryState(hasMore: false));
      return;
    }
    if (change is ProjectFilesChanged) {
      _bindCurrentDevice();
      if (change.projectId != batchId || change.deviceId != _currentDevice || change.version <= (_highestProjectVersion ?? -1)) return;
      _observeVersion(change.version);
      _pendingChanges.removeWhere((pending) => pending is ProjectFilesChanged);
      _record('gallery_project_invalidated', version: change.version);
      unawaited(refreshSummary(force: true));
    }
    if (change is RecognitionFactsChanged && (change.projectId != batchId || change.deviceId != _currentDevice)) return;
    if (change is AnalysisCompleted && (change.projectId != batchId || change.deviceId != _currentDevice)) return;
    if (change is MultiBirdDecisionApplied && (change.projectId != batchId || change.deviceId != _currentDevice)) return;
    if (change is ReviewDecisionChanged && ((_currentDevice != null && change.deviceId != _currentDevice) || (change.projectId != null && change.projectId != batchId))) {
      return;
    }
    if (change.affects(AppDataResource.photoPreferences)) {
      _applyPhotoPreferences();
      return;
    }
    if (change is BatchReviewDecisionChanged && (change.projectId != batchId || _currentDevice != null && change.deviceId != _currentDevice)) return;
    _birdSummaryEpoch++;
    if (change is RecognitionFactsChanged || change is AnalysisCompleted || change is ProjectFilesChanged) {
      _queueBackgroundRefresh(change);
      return;
    }
    emit(state.copyWith(birdSummaries: const {}, birdSummaryStatus: GalleryBirdSummaryStatus.hidden, replaceMultiBird: true));
    if (change is! ReviewDecisionChanged && change is! BatchReviewDecisionChanged) {
      emit(state.copyWith(countsStatus: state.pendingCount == null ? GalleryCountsStatus.unread : GalleryCountsStatus.stale));
    }
    if (change is BatchReviewDecisionChanged) {
      if (change.projectId != batchId || _currentDevice != null && change.deviceId != _currentDevice) return;
      // The origin already applied its counter delta. Other retained galleries
      // patch visible rows but read totals from the box, without double deltas.
      applyReviewTransitions(change.transitions, updateCounters: false);
      if (!change.queued) {
        unawaited(refreshSummary(force: true));
      } else {
        emit(state.copyWith(countsStatus: GalleryCountsStatus.stale));
      }
      return;
    }
    if (change is ReviewDecisionChanged && change.projectId == batchId) {
      applyReviewTransitions([
        ReviewStateTransition(
          fileId: change.fileId,
          before: change.beforeKeepState,
          after: change.afterKeepState,
        ),
      ]);
      if (change.queued) return;
    }
    _queueBackgroundRefresh(change);
  }

  void _queueBackgroundRefresh([AppDataChange? change]) {
    if (_closing || isClosed) return;
    final switched = _bindCurrentDevice();
    _backgroundPaused = false;
    _versionReadAttempts = 0;
    if (change != null) {
      _pendingChanges.add(change);
    } else {
      if (switched) {
        unawaited(refresh());
        return;
      }
      _reconnectQueued = true;
    }
    _scheduleBackgroundRefresh();
  }

  void _scheduleBackgroundRefresh() {
    if (_closing || _backgroundPaused || _drainingChanges || _activeCancellation != null || _runningRefresh != null || _searchDebounce?.isActive == true) return;
    if (!_reconnectQueued && _pendingChanges.isEmpty) return;
    _backgroundRefresh ??= Timer(const Duration(milliseconds: 200), () {
      _backgroundRefresh = null;
      unawaited(_drainBackgroundRefresh());
    });
  }

  Future<bool> _invalidate(List<AppDataChange> changes) async {
    final repository = _repo;
    if (repository is! PhotoQueryExecutionRepository) return true;
    final device = _boundDevice;
    final generation = _requestGeneration;
    try {
      await (repository as PhotoQueryExecutionRepository).invalidateLocalQueries(batchId, changes: changes);
      return true;
    } catch (error) {
      if (_isCurrent(generation, device)) {
        emit(state.copyWith(error: error, resultComplete: false, refreshPending: false));
      }
      return false;
    }
  }

  Future<void> _drainBackgroundRefresh() async {
    if (_closing || _backgroundPaused || _activeCancellation != null || _runningRefresh != null || _searchDebounce?.isActive == true) return;
    if (!_reconnectQueued && _pendingChanges.isEmpty) return;
    final changes = _pendingChanges.toList();
    _pendingChanges.clear();
    _reconnectQueued = false;
    final device = _boundDevice;
    final generation = _requestGeneration;
    _drainingChanges = true;
    try {
      if (!_isCurrent(generation, device)) return;
      if (changes.isNotEmpty && !await _invalidate(changes)) {
        if (_isCurrent(generation, device)) {
          _pendingChanges.addAll(changes);
          _backgroundPaused = true;
        }
        return;
      }
      if (_isCurrent(generation, device)) await _refresh(preferFresh: true, automatic: true);
    } finally {
      _drainingChanges = false;
      if (_loadMoreQueued && _runningRefresh == null && state.error == null) {
        _loadMoreQueued = false;
        unawaited(loadMore());
      }
      _scheduleBackgroundRefresh();
    }
  }

  String _viewCacheKey() {
    return albumViewCacheKey(
      deviceNamespace: _activeDeviceId?.call(),
      projectId: batchId,
    );
  }

  Future<void> loadMore() async {
    if (_closing || isClosed) return;
    if (_bindCurrentDevice()) {
      await refresh();
      return;
    }
    if (state.loading || !state.hasMore) return;
    if (_runningRefresh != null || _drainingChanges) {
      _loadMoreQueued = true;
      return;
    }
    final generation = ++_requestGeneration;
    _birdSummaryEpoch++;
    final device = _boundDevice;
    final token = PhotoQueryCancellationToken(isCurrent: () => _isCurrent(generation, device));
    _activeCancellation = token;
    final requestedCursor = state.query.cursor;
    emit(state.copyWith(loading: true));
    try {
      final repository = _repo;
      final p = repository is PhotoQueryExecutionRepository ? await (repository as PhotoQueryExecutionRepository).pageWithProgress(batchId, state.query, cancellationToken: token) : await repository.page(batchId, state.query);
      if (!_isCurrent(generation, device)) return;
      _checkSnapshot(p, append: true);
      final ids = state.items.map((item) => item.id).toSet();
      final merged = [...state.items, ...p.items.where((item) => ids.add(item.id))];
      final cursorAdvanced = p.nextCursor != null && p.nextCursor != requestedCursor;
      final hasMore = p.hasMore && cursorAdvanced;
      final operationCounts = _operationCounts();
      emit(
        _withCachedCounts(
          state.copyWith(
            loading: false,
            query: state.query.next(p.nextCursor),
            items: merged,
            replaceMultiBird: true,
            multiBirdCount: p.multiBirdCount,
            unknownBirdCount: p.unknownBirdCount,
            multiBirdMessage: p.multiBirdMessage,
            hasMore: hasMore,
            fromCache: p.fromCache,
            cachedAt: p.cachedAt,
            scannedCount: p.scannedCount,
            matchedCount: p.matchedCount ?? merged.length,
            resultComplete: p.resultComplete && _pendingChanges.isEmpty,
            refreshPending: p.resultComplete && _pendingChanges.isNotEmpty,
            cacheScope: p.cacheScope,
            pendingOperationCount: operationCounts.pending,
            conflictOperationCount: operationCounts.conflict,
            conflictFileIds: operationCounts.conflictFileIds,
            clearError: true,
          ),
          p,
        ),
      );
      unawaited(_refreshBirdSummaries());
    } on PhotoSnapshotChanged catch (error) {
      if (_isCurrent(generation, device)) _deferSnapshot(error);
    } on PhotoQueryCancelled {
      if (_isCurrent(generation, device)) _deferSnapshot(PhotoSnapshotChanged(_highestProjectVersion));
    } catch (e) {
      if (!_isCurrent(generation, device)) return;
      emit(state.copyWith(loading: false, error: e));
    } finally {
      if (identical(_activeCancellation, token)) {
        _activeCancellation = null;
        _scheduleBackgroundRefresh();
      }
    }
  }

  Future<void> _refreshBirdSummaries() async {
    final source = _multiBirdSummaries;
    if (source == null || _closing || isClosed) return;
    final epoch = ++_birdSummaryEpoch;
    final device = _boundDevice;
    final projectVersion = state.projectVersion;
    bool current() => !_closing && !isClosed && epoch == _birdSummaryEpoch && device == _currentDevice && projectVersion == state.projectVersion;
    if (state.items.isEmpty) return;
    try {
      final supported = await source.summarySupport();
      if (!current()) return;
      if (supported != true) {
        emit(state.copyWith(birdSummaries: const {}, birdSummaryStatus: supported == false ? GalleryBirdSummaryStatus.hidden : GalleryBirdSummaryStatus.unavailable));
        return;
      }
    } catch (_) {
      if (current()) emit(state.copyWith(birdSummaries: const {}, birdSummaryStatus: GalleryBirdSummaryStatus.failed));
      return;
    }
    if (projectVersion == null) {
      emit(state.copyWith(birdSummaries: const {}, birdSummaryStatus: GalleryBirdSummaryStatus.needsVersion));
      return;
    }
    final photos = {
      for (final p in state.items)
        if (p.version != null) p.id: p.version!,
    };
    if (photos.isEmpty) {
      emit(state.copyWith(birdSummaries: const {}, birdSummaryStatus: GalleryBirdSummaryStatus.needsVersion));
      return;
    }
    final retained = Map<String, MultiBirdSummary>.from(state.birdSummaries)..removeWhere((id, s) => !photos.containsKey(id) || s.photoVersion != photos[id]);
    final missing = photos.entries.where((e) => !retained.containsKey(e.key)).toList();
    var fromCache = state.birdSummaryStatus == GalleryBirdSummaryStatus.cache;
    var unavailable = photos.length != state.items.length;
    emit(state.copyWith(birdSummaries: Map.unmodifiable(retained), birdSummaryStatus: GalleryBirdSummaryStatus.loading));
    try {
      for (var offset = 0; offset < missing.length; offset += 60) {
        final slice = missing.skip(offset).take(60);
        final result = await source.summaries(batchId, expectedProjectVersion: projectVersion, photoVersions: Map.fromEntries(slice));
        if (!current()) return;
        if (result.source == MultiBirdReadSource.unsupported) {
          emit(state.copyWith(birdSummaries: const {}, birdSummaryStatus: GalleryBirdSummaryStatus.hidden));
          return;
        }
        fromCache |= result.source == MultiBirdReadSource.cache;
        unavailable |= result.source == MultiBirdReadSource.offlineUnavailable || result.items.length < slice.length;
        // Re-check at the presentation boundary, including optional test and
        // alternate repositories, before assigning data to a visible card.
        for (final item in result.items.values) {
          if (!slice.any((e) => e.key == item.fileId) || item.photoVersion != null && item.photoVersion != photos[item.fileId]) throw const MultiBirdSummarySnapshotChanged(null);
          retained[item.fileId] = item;
        }
      }
      if (!current()) return;
      _birdVersionRetries = 0;
      emit(
        state.copyWith(
          birdSummaries: Map.unmodifiable(retained),
          birdSummaryStatus: fromCache
              ? GalleryBirdSummaryStatus.cache
              : unavailable
              ? GalleryBirdSummaryStatus.unavailable
              : GalleryBirdSummaryStatus.fresh,
        ),
      );
    } on MultiBirdSummarySnapshotChanged catch (error) {
      if (!current()) return;
      _birdVersionRetries++;
      _observeVersion(error.projectVersion);
      emit(state.copyWith(birdSummaries: const {}, birdSummaryStatus: GalleryBirdSummaryStatus.failed, hasMore: false, resultComplete: false));
      if (_birdVersionRetries < 3) {
        _reconnectQueued = true;
        _scheduleBackgroundRefresh();
      }
    } catch (_) {
      if (!current()) return;
      emit(state.copyWith(birdSummaries: const {}, birdSummaryStatus: GalleryBirdSummaryStatus.failed));
    }
  }

  void _applyPhotoPreferences() {
    final settings = _settingsStore?.read();
    if (settings == null) return;
    final sort = photoQuerySortFromPreference(settings.sortOrder);
    emit(
      state.copyWith(
        gridColumns: settings.gridColumns.clamp(2, 6),
        showRatingOverlay: settings.showRatingOverlay,
      ),
    );
    if (state.query.sort != sort) {
      unawaited(
        refresh(
          query: state.query.copyWith(sort: sort, clearCursor: true),
        ),
      );
    }
  }

  _OperationCounts _operationCounts() {
    final deviceId = _activeDeviceId?.call()?.trim();
    final pendingOperations = _pendingOperations;
    if (deviceId == null || deviceId.isEmpty || pendingOperations == null) return const _OperationCounts();
    final operations = pendingOperations
        .readAll()
        .where((operation) => operation.deviceId == deviceId)
        .where(
          (operation) => operation.projectId == batchId || operation.payload['project_id']?.toString() == batchId || operation.payload['batch_id']?.toString() == batchId,
        )
        .where(
          (operation) => operation.type == PendingOperationType.updateReview || operation.type == PendingOperationType.batchReview,
        )
        .where((operation) => operation.batchReceipt == null || operation.remainingFileIds.isNotEmpty)
        .toList(growable: false);
    final conflicts = operations.where((operation) => operation.status == PendingOperationStatus.conflict).toList(growable: false);
    return _OperationCounts(
      pending: operations.where((operation) => operation.status != PendingOperationStatus.conflict).length,
      conflict: conflicts.length,
      conflictFileIds: _conflictFileIds(conflicts),
    );
  }

  List<String> _conflictFileIds(List<PendingOperation> operations) {
    final ids = <String>{};
    for (final operation in operations) {
      final fileId = operation.fileId ?? operation.payload['file_id']?.toString();
      if (fileId != null && fileId.trim().isNotEmpty) ids.add(fileId.trim());
      final rawIds = operation.remainingFileIds;
      for (final value in rawIds) {
        final id = value.toString().trim();
        if (id.isNotEmpty) ids.add(id);
      }
    }
    return ids.toList(growable: false);
  }

  @override
  Future<void> close() async {
    _closing = true;
    _summaryEpoch++;
    _requestGeneration++;
    _cancelActiveQuery();
    _searchDebounce?.cancel();
    _backgroundRefresh?.cancel();
    await _refreshSubscription?.cancel();
    await _dataSubscription?.cancel();
    return super.close();
  }
}

int _settingsGridColumns(SettingsStore? store) => store?.read().gridColumns.clamp(2, 6) ?? 3;

bool _settingsShowRatingOverlay(SettingsStore? store) => store?.read().showRatingOverlay ?? true;

int _nonNegative(int value) => value < 0 ? 0 : value;

PhotoQuery _applyDefaultFilter(PhotoQuery query, String preference) => switch (preference) {
  'pendingReview' when query.recognitionState == null && query.keepState == null && query.analysisState == null => query.copyWith(recognitionState: 'needs_review'),
  'recommended' when !query.recommendedOnly => query.copyWith(recommendedOnly: true),
  'highScore' when query.minScore == null => query.copyWith(minScore: 4),
  _ => query,
};

PhotoQuery _applyPhotoDefaults(
  PhotoQuery query,
  BirdSettingsSnapshot settings,
) {
  final filtered = _applyDefaultFilter(
    query,
    settings.defaultPhotoFilter,
  );
  if (!settings.birdPhotosOnly || filtered.recognitionState != null || filtered.analysisState == 'skipped') {
    return filtered;
  }
  return filtered.copyWith(recognitionState: 'recognized');
}

class _OperationCounts {
  const _OperationCounts({
    this.pending = 0,
    this.conflict = 0,
    this.conflictFileIds = const [],
  });

  final int pending;
  final int conflict;
  final List<String> conflictFileIds;
}
