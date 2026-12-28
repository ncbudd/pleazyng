part of 'search_screen.dart';

typedef ProfileSearchOutcome = ({
  String query,
  SearchAggregationResult? result,
  List<MediaItem> seerr,
  List<MediaItem> catalogs,
  List<SourceEntry> files,
  Set<String> finishedFiles,
  Set<IptvVodItem> finishedVod,
  List<IptvVodItem> iptvVod,
  String? iptvVodProfileId,
  bool partial,
  bool fileSearchFailed,
});

/// The shared search session for one screen. The caller owns its lifetime and
/// cancels it on query, account, library or catalog changes.
class ProfileSearch {
  ProfileSearch(this.context);
  final BuildContext context;
  AbortController? _activeSearchAbort;
  ProfileSearchOutcome? _pendingSearchOutcome;
  ProfileSearchOutcome? get outcome => _pendingSearchOutcome;

  void cancel({bool resetSources = false}) {
    _activeSearchAbort?.abort();
    _activeSearchAbort = null;
    _pendingSearchOutcome = null;
    if (resetSources) {
      _catalogSearchCache.clear();
      _catalogSearchHealth.clear();
    }
  }

  final Map<String, _CatalogSearchCacheEntry> _catalogSearchCache = {};
  final Map<String, _CatalogSearchSourceHealth> _catalogSearchHealth = {};
  final IntegrationIdentityStore _identityStore = IntegrationIdentityStore();
  static const Duration _catalogSearchTimeout = Duration(seconds: 5);
  static const Duration _catalogSearchCacheTtl = Duration(seconds: 30);
  static const Duration _catalogSearchFailureCacheTtl = Duration(seconds: 5);
  static const int _catalogSearchLimit = 12;
  static const int _catalogSearchCacheLimit = 96;

  Future<List<SearchHit>> run(String query, {required void Function(List<SearchHit>) publish}) async {
    cancel();
    final multiServer = context.read<MultiServerProvider>();
    final hidden = context.read<HiddenLibrariesProvider>();
    final sources = context.read<SourceController?>();
    final vodRepository = context.read<IptvSourceRepository?>();
    final abort = AbortController();
    _activeSearchAbort = abort;
    final hadServers = multiServer.hasConnectedServers;
    final profileId = context.read<ActiveProfileProvider?>()?.activeId;

    SearchAggregationResult? result;
    Set<String> finishedFiles = const {};
    final finishedVod = <IptvVodItem>{};
    ({List<SourceEntry> entries, bool available, bool failed}) files = (
      entries: const [],
      available: false,
      failed: false,
    );
    List<MediaItem>? seerr;
    ({List<CatalogItem> items, bool succeeded, bool failed}) catalogSearch = (
      items: const [],
      succeeded: false,
      failed: false,
    );
    ({List<IptvVodItem> items, String? profileId, bool available}) iptvVod = (
      items: const [],
      profileId: null,
      available: false,
    );
    List<IdentityCrosswalk> crosswalks = const [];
    bool current() =>
        context.mounted &&
        !abort.isAborted &&
        identical(_activeSearchAbort, abort) &&
        profileId == context.read<ActiveProfileProvider?>()?.activeId;

    List<SearchHit> compose({bool finished = false}) {
      final partial =
          finished &&
          ((hadServers &&
                  (result == null || result!.failedServerIds.isNotEmpty || result!.cancelledServerIds.isNotEmpty)) ||
              catalogSearch.failed);
      final catalogItems = _deduplicateConnectedCatalogItems([
        for (final item in catalogSearch.items)
          if (!_matchesLocalCatalogItem(item, [...?result?.candidates, ...?seerr]) &&
              !_matchesConfirmedCrosswalk(item, [...?result?.candidates, ...?seerr], crosswalks))
            item.toMediaItem(),
      ]);
      final serverVideoIdentities = <String>{
        for (final item in result?.candidates ?? const <MediaItem>[]) ...canonicalVideoIdentitiesForMediaItem(item),
      };
      final remoteCloudSourceIds = {
        for (final source in sources?.sources ?? const <FileSource>[])
          if (source.kind == FileSourceKind.remoteCloud) source.id,
      };
      final sourceEntries = [
        for (final entry in files.entries)
          if ((!remoteCloudSourceIds.contains(entry.sourceId) || !entry.unavailable) &&
              (entry.kind != SourceItemKind.video ||
                  !canonicalVideoIdentitiesForSourceEntry(entry).any(serverVideoIdentities.contains)))
            entry,
      ];
      _pendingSearchOutcome = (
        query: query,
        result: result,
        seerr: seerr ?? const [],
        catalogs: catalogItems,
        files: sourceEntries,
        finishedFiles: finishedFiles,
        finishedVod: Set<IptvVodItem>.unmodifiable(finishedVod),
        iptvVod: iptvVod.items,
        iptvVodProfileId: iptvVod.profileId,
        partial: partial,
        fileSearchFailed: files.failed,
      );
      return [
        ...rankSearchHits(
          [...?result?.hits, for (final entry in sourceEntries) SourceSearchHit(entry)],
          query,
          limit: defaultMediaSearchLimit,
        ),
        for (final item in seerr ?? const <MediaItem>[]) MediaSearchHit(item),
        for (final item in catalogItems) MediaSearchHit(item),
      ];
    }

    void progress() {
      if (!current()) {
        return;
      }
      final hits = compose();
      // Unavailable or empty optional sources must not erase the last complete
      // results while servers are pending (or all of them cancel).
      if (hits.isEmpty && iptvVod.items.isEmpty) return;
      publish(hits);
    }

    // Attach handlers as each leg starts. Local results and fast servers can
    // render while a slow catalog is still under its independent deadline.
    final futures = <Future<void>>[
      _searchIndex(sources, query).then((value) async {
        files = value;
        progress();
        if (!current() || sources == null || value.entries.isEmpty) return;
        final profile = sources.profileId;
        if (profile == null || sources.blocked) return;
        final generation = sources.generation;
        try {
          final cursors = await sources.repository.progressForEntries(profile, value.entries.map((e) => e.key));
          if (!current() || !sources.current(generation) || sources.profileId != profile) return;
          finishedFiles = finishedPublicationKeys(cursors);
          if (finishedFiles.isNotEmpty) progress();
        } on Object {
          // A missing progress cache must not hide a matching file.
        }
      }),
      _searchSeerr(query).then((value) {
        seerr = value;
        progress();
      }),
      _searchConnectedCatalogs(query).then((value) {
        catalogSearch = value;
        progress();
      }),
      _searchIptvVod(query).then((value) async {
        iptvVod = value;
        progress();
        if (!current() || value.items.isEmpty || profileId == null || profileId != value.profileId) return;
        final repository = vodRepository;
        if (repository == null) return;
        final groups = <(String, IptvVodKind), List<IptvVodItem>>{};
        for (final item in value.items) {
          (groups[(item.sourceId, item.kind)] ??= []).add(item);
        }
        for (final group in groups.entries) {
          if (!current()) return;
          try {
            final states = await repository.vodPosterProgress(profileId, group.key.$1, group.key.$2);
            if (!current()) return;
            finishedVod.addAll(group.value.where((item) => states[item.id]?.finished == true));
          } on Object {
            // Progress is optional and the next source can still succeed.
          }
        }
        if (finishedVod.isNotEmpty) progress();
      }),
      if (profileId != null)
        _loadIdentityCrosswalks(profileId).then((value) {
          crosswalks = value;
          progress();
        }),
      () async {
        if (!hadServers) {
          return;
        }
        try {
          await hidden.ensureInitialized();
          abort.throwIfAborted();
          result = await multiServer.aggregationService.searchAcrossServers(
            query,
            hiddenLibraryKeys: hidden.hiddenLibraryKeys,
            abort: abort,
            onProgress: (value) {
              result = value;
              progress();
            },
          );
        } catch (_) {
          abort.throwIfAborted();
          result = null;
        }
        progress();
      }(),
    ];
    try {
      await Future.wait(futures);
      abort.throwIfAborted();
      if (!current()) {
        return const [];
      }
      final serverSucceeded = result?.succeededServerIds.isNotEmpty ?? false;
      if (!serverSucceeded && !files.available && seerr == null && !catalogSearch.succeeded && !iptvVod.available) {
        if (result != null && result!.failedServerIds.isEmpty && result!.cancelledServerIds.isNotEmpty) {
          throw MediaServerHttpException(
            type: MediaServerHttpErrorType.cancelled,
            message: 'Search was cancelled before any source completed',
          );
        }
        throw const _SearchUnavailableException();
      }
      return compose(finished: true);
    } finally {
      if (identical(_activeSearchAbort, abort)) {
        _activeSearchAbort = null;
      }
    }
  }

  Future<({List<IptvVodItem> items, String? profileId, bool available})> _searchIptvVod(String query) async {
    final profileId = context.read<ActiveProfileProvider?>()?.activeId;
    if (profileId == null) {
      return (items: const <IptvVodItem>[], profileId: null, available: false);
    }
    try {
      final repository = context.read<IptvSourceRepository>();
      final sources = await repository.vodSources(profileId);
      final items = await repository.searchVod(profileId, query);
      return (items: items, profileId: profileId, available: sources.isNotEmpty);
    } on Object {
      return (items: const <IptvVodItem>[], profileId: profileId, available: false);
    }
  }

  Future<({List<CatalogItem> items, bool succeeded, bool failed})> _searchConnectedCatalogs(String query) async {
    final sources = [
      for (final source in context.read<CatalogSourcesProvider?>()?.connectedSources ?? const <CatalogSource>[])
        if (source.id != CatalogSourceId.seerr) source,
    ];
    if (sources.isEmpty) {
      return (items: const <CatalogItem>[], succeeded: false, failed: false);
    }
    if (query.trim().runes.length < 2) {
      return (items: const <CatalogItem>[], succeeded: true, failed: false);
    }

    final outcomes = await Future.wait([for (final source in sources) _searchCatalogSource(source, query)]);
    return (
      items: [for (final outcome in outcomes) ...?outcome.items?.take(_catalogSearchLimit)],
      succeeded: outcomes.any((outcome) => !outcome.failed),
      failed: outcomes.any((outcome) => outcome.failed),
    );
  }

  Future<List<IdentityCrosswalk>> _loadIdentityCrosswalks(String profileId) async {
    try {
      return await _identityStore.load(profileId);
    } on Object {
      // A preference-store failure must not take local or provider search down.
      return const [];
    }
  }

  Future<({List<CatalogItem>? items, bool failed})> _searchCatalogSource(CatalogSource source, String query) async {
    final key = '${identityHashCode(source)}:${source.id.name}:${query.trim().toLowerCase()}';
    final sourceKey = '${identityHashCode(source)}:${source.id.name}';
    final now = DateTime.now();
    final cached = _catalogSearchCache[key];
    if (cached != null && now.isBefore(cached.expiresAt)) {
      if (cached.inFlight case final pending?) {
        final result = await pending;
        return (items: result, failed: result == null);
      }
      return (items: cached.items, failed: cached.failed);
    }
    final health = _catalogSearchHealth[sourceKey];
    if (health != null && now.isBefore(health.retryAt)) {
      return (items: null, failed: true);
    }

    _pruneCatalogSearchCache(now);
    final entry = _CatalogSearchCacheEntry();
    final request = () async {
      try {
        return await source.search(query, limit: _catalogSearchLimit).timeout(_catalogSearchTimeout);
      } catch (error) {
        appLogger.w('Search: ${source.id.name} catalog lookup failed (${error.runtimeType})');
        return null;
      }
    }();
    entry
      ..inFlight = request
      ..expiresAt = now.add(_catalogSearchTimeout + const Duration(seconds: 1));
    _catalogSearchCache[key] = entry;
    final result = await request;
    if (identical(_catalogSearchCache[key], entry)) {
      entry
        ..inFlight = null
        ..items = result
        ..failed = result == null
        ..expiresAt = DateTime.now().add(result == null ? _catalogSearchFailureCacheTtl : _catalogSearchCacheTtl);
    }
    if (result == null) {
      (_catalogSearchHealth[sourceKey] ??= _CatalogSearchSourceHealth()).recordFailure(DateTime.now());
    } else {
      _catalogSearchHealth.remove(sourceKey);
    }
    return (items: result, failed: result == null);
  }

  void _pruneCatalogSearchCache(DateTime now) {
    _catalogSearchCache.removeWhere((_, entry) => entry.inFlight == null && !now.isBefore(entry.expiresAt));
    while (_catalogSearchCache.length >= _catalogSearchCacheLimit) {
      _catalogSearchCache.remove(_catalogSearchCache.keys.first);
    }
  }

  static bool _matchesLocalCatalogItem(CatalogItem catalogItem, List<MediaItem> candidates) {
    if (catalogItem.season != null) {
      return false;
    }
    final ids = catalogItem.ids.toExternalIds();
    if (!ids.hasCatalogIds) {
      return false;
    }
    for (final candidate in candidates) {
      if (candidate.kind != catalogItem.kind) {
        continue;
      }
      final candidateIds = candidate.catalogItem?.ids.toExternalIds() ?? _externalIdsFor(candidate);
      if (ids.intersects(candidateIds)) {
        return true;
      }
    }
    return false;
  }

  static bool _matchesConfirmedCrosswalk(
    CatalogItem catalogItem,
    List<MediaItem> candidates,
    List<IdentityCrosswalk> crosswalks,
  ) {
    final catalogRef = _catalogEntityRef(catalogItem);
    if (catalogRef == null) {
      return false;
    }
    for (final candidate in candidates) {
      if (candidate.kind != catalogItem.kind) {
        continue;
      }
      final serverRef = _serverEntityRef(candidate);
      if (serverRef == null) {
        continue;
      }
      if (crosswalks.any((crosswalk) {
        if (crosswalk.method != IdentifierMatchMethod.userConfirmed ||
            crosswalk.relation != EntityRelationKind.sameWork) {
          return false;
        }
        return (_sameEntity(crosswalk.from, catalogRef) && _sameEntity(crosswalk.to, serverRef)) ||
            (_sameEntity(crosswalk.from, serverRef) && _sameEntity(crosswalk.to, catalogRef));
      })) {
        return true;
      }
    }
    return false;
  }

  static IntegrationEntityRef? _catalogEntityRef(CatalogItem item) {
    final kind = _integrationKindForMediaKind(item.kind);
    final entryKey = item.ids.entryKey;
    if (kind == null || entryKey == null || entryKey.trim().isEmpty) {
      return null;
    }
    final nativeId = '${item.kind.id}/$entryKey';
    final reference = IntegrationEntityRef(providerId: item.source.name, nativeId: nativeId, kind: kind);
    return reference.isValid ? reference : null;
  }

  static IntegrationEntityRef? _serverEntityRef(MediaItem item) {
    final kind = _integrationKindForMediaKind(item.kind);
    final serverId = item.serverId;
    if (kind == null || serverId == null || serverId.trim().isEmpty || item.id.trim().isEmpty) {
      return null;
    }
    final reference = IntegrationEntityRef(
      providerId: 'server.${item.backend.id}',
      nativeId: sourceDigest('$serverId\u0000${item.id}'),
      kind: kind,
    );
    return reference.isValid ? reference : null;
  }

  static IntegrationEntityKind? _integrationKindForMediaKind(MediaKind kind) => switch (kind) {
    MediaKind.movie => IntegrationEntityKind.movie,
    MediaKind.show => IntegrationEntityKind.series,
    MediaKind.season => IntegrationEntityKind.season,
    MediaKind.episode => IntegrationEntityKind.episode,
    MediaKind.artist ||
    MediaKind.album ||
    MediaKind.track ||
    MediaKind.collection ||
    MediaKind.playlist ||
    MediaKind.clip ||
    MediaKind.photoAlbum ||
    MediaKind.photo ||
    MediaKind.folder ||
    MediaKind.unknown => null,
  };

  static bool _sameEntity(IntegrationEntityRef left, IntegrationEntityRef right) =>
      left.providerId == right.providerId &&
      left.nativeId == right.nativeId &&
      left.kind == right.kind &&
      left.editionId == right.editionId;

  /// A title returned by two connected catalogs is still one exact work for
  /// global Search. Keep the first provider's row, but retain seasons and
  /// entries without globally comparable identifiers rather than guessing.
  static List<MediaItem> _deduplicateConnectedCatalogItems(List<MediaItem> items) {
    final seenByKind = <MediaKind, List<ExternalIds>>{};
    final result = <MediaItem>[];
    for (final media in items) {
      final catalog = media.catalogItem;
      final ids = catalog?.ids.toExternalIds() ?? const ExternalIds();
      if (catalog?.season == null && ids.hasCatalogIds) {
        final seen = seenByKind.putIfAbsent(media.kind, () => []);
        if (seen.any(ids.intersects)) {
          continue;
        }
        seen.add(ids);
      }
      result.add(media);
    }
    return result;
  }

  static ExternalIds _externalIdsFor(MediaItem item) {
    final raw = item.raw;
    if (item is PlexMediaItem) {
      final guids = raw?['Guid'];
      return ExternalIds.fromGuids(
        guids is List ? guids : const [],
      ).fillFrom(ExternalIds.fromLegacyPlexGuid(item.guid));
    }
    final providerIds = raw?['ProviderIds'];
    if (providerIds is! Map) {
      return const ExternalIds();
    }
    return ExternalIds.fromJellyfinProviderIds({
      for (final entry in providerIds.entries)
        if (entry.key is String) entry.key as String: entry.value,
    });
  }

  Future<({List<SourceEntry> entries, bool available, bool failed})> _searchIndex(
    SourceController? sources,
    String query,
  ) async {
    if (sources == null) {
      return (entries: const <SourceEntry>[], available: false, failed: false);
    }
    try {
      final entries = await sources.searchIndex(query);
      return (entries: entries, available: sources.sources.isNotEmpty, failed: false);
    } on SourceException catch (error) {
      return (entries: const <SourceEntry>[], available: false, failed: error.reason != SourceFailure.cancelled);
    } catch (_) {
      // best-effort: Mark the index unavailable so callers can distinguish failure from an empty search.
      return (entries: const <SourceEntry>[], available: false, failed: true);
    }
  }

  /// Upper bound on how long a slow Seerr instance can hold back the
  /// library results it is shown alongside.
  static const Duration _seerrSearchTimeout = Duration(seconds: 5);

  /// The connected Seerr source's titles for [query] that its media server
  /// does not report as available — available ones are already among the
  /// library hits. Null when Seerr is not connected, the lookup failed, or it
  /// outlived [_seerrSearchTimeout].
  Future<List<MediaItem>?> _searchSeerr(String query) async {
    final seerr = context.read<CatalogSourcesProvider?>()?.seerrSource;
    if (seerr == null) {
      return null;
    }
    try {
      final items = await seerr.search(query).timeout(_seerrSearchTimeout);
      return [
        for (final item in items)
          if (_isMissingFromLibrary(item)) item.toMediaItem(),
      ];
    } catch (error) {
      appLogger.w('Search: Seerr lookup failed', error: error);
      return null;
    }
  }

  static bool _isMissingFromLibrary(CatalogItem item) {
    final state = item.serverState;
    return state?.availability != CatalogAvailability.available &&
        state?.availability4k != CatalogAvailability.available;
  }
}

final class _SearchUnavailableException implements Exception {
  const _SearchUnavailableException();
}

final class _CatalogSearchCacheEntry {
  DateTime expiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  List<CatalogItem>? items;
  bool failed = false;
  Future<List<CatalogItem>?>? inFlight;
}

final class _CatalogSearchSourceHealth {
  int failures = 0;
  DateTime retryAt = DateTime.fromMillisecondsSinceEpoch(0);

  void recordFailure(DateTime now) {
    failures++;
    final seconds = switch (failures) {
      1 => 1,
      2 => 2,
      3 => 4,
      4 => 8,
      5 => 16,
      _ => 32,
    };
    retryAt = now.add(Duration(seconds: seconds));
  }
}

/// One chip of the search results filter strip.
