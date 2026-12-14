import 'dart:async';

import '../../../exceptions/media_server_exceptions.dart';
import '../../../i18n/strings.g.dart';
import '../../../iptv/iptv_models.dart';
import '../../../iptv/iptv_source_repository.dart';
import '../../../media/ids.dart';
import '../../../media/live_tv_support.dart';
import '../../../media/media_server_client.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_dvr.dart';
import '../../../models/livetv_program.dart';
import '../../../models/media_grab_operation.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../screens/livetv/live_tv_server_iteration.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/apple_store_profile.dart';
import '../../../utils/error_message_utils.dart';
import '../../../utils/live_tv_grouping.dart';
import '../../../utils/live_tv_matching.dart';
import '../../../utils/serial_future_queue.dart';
import '../../core/livetv/ng_livetv_model.dart';

typedef _Scope = ({String source, String storeKey, FavoriteChannelPersistenceMode mode});
typedef _SavedGroup = ({String sourceId, String sourceName, IptvLineupGroup group});

/// [NgLiveTvSource] over Keith's Live TV data. The loading, favourites, recording-badge and window logic is a
/// port of `LiveTvScreen` and `GuideTab` (same servers, same IPTV repository, same favourites stores and the
/// same write rules), moved out of the widget so the NG page can draw it.
class AppNgLiveTvSource extends NgLiveTvSource {
  AppNgLiveTvSource({
    required this.multiServer,
    required this.profiles,
    required this.iptv,
    bool favoritesOnlyDefault = false,
  }) : _favoritesOnly = favoritesOnlyDefault {
    _windowStart = ngLtvDefaultWindowStart(DateTime.now());
  }

  final MultiServerProvider multiServer;
  final ActiveProfileProvider profiles;
  final IptvSourceRepository iptv;

  bool _disposed = false;
  bool _loading = true;
  String? _error;
  List<LiveTvChannel> _channels = [];
  bool _hasIptv = false;
  bool _hasVod = false;
  bool _showsWhatsOn = false;
  bool _showsRecordings = false;
  bool _canProcessRules = false;
  List<_SavedGroup> _savedGroups = [];
  String? _activeGroupId;
  bool _favoritesOnly;
  Set<String> _favoriteKeys = {};
  List<FavoriteChannel> _favoriteChannels = [];
  final Map<String, _Scope> _scopeByLiveServer = {};
  final Map<String, String> _liveServerKeyByChannel = {};
  final Map<String, String> _storeBySource = {};
  Future<void>? _channelsFuture;
  int _favoritesGeneration = 0;
  Future<void>? _favoritesFuture;
  final SerialFutureQueue _mutations = SerialFutureQueue();
  bool _favoritesLoaded = false;
  bool _favoritesWritable = false;

  late DateTime _windowStart;
  bool _programsLoading = false;
  int _programGeneration = 0;
  Map<String, List<LiveTvProgram>> _programsByScope = const {};
  Set<String> _scheduledKeys = const {};
  Map<String, bool> _recordingOverrides = const {};
  List<NgLtvRow>? _rowsCache;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _changed() {
    _rowsCache = null;
    if (!_disposed) notifyListeners();
  }

  // ---- Plain reads ----

  @override
  bool get loading => _loading;
  @override
  String? get error => _error;
  @override
  int get totalChannelCount => _channels.length;
  @override
  List<LiveTvChannel> get allChannels => List.unmodifiable(_channels);
  @override
  bool get hasIptvSources => _hasIptv;
  @override
  bool get hasIptvVod => _hasVod;
  @override
  bool get showsWhatsOn => _showsWhatsOn;
  @override
  bool get showsRecordings => _showsRecordings;
  @override
  bool get canProcessRules => _canProcessRules;
  @override
  bool get favoritesOnly => _favoritesOnly;
  @override
  String? get activeGroupId => _activeGroup == null ? null : _activeGroupId;
  @override
  List<NgLtvGroup> get groups => [
    for (final g in _savedGroups) NgLtvGroup(id: g.group.id, label: '${g.group.name} · ${g.sourceName}'),
  ];
  @override
  List<FavoriteChannel> get favoriteChannels => List.unmodifiable(_favoriteChannels);
  @override
  bool get canReorderFavorites => _favoritesOnly && _favoriteChannels.length > 1;
  @override
  DateTime get windowStart => _windowStart;
  @override
  DateTime get windowEnd => _windowStart.add(ngLtvWindowLength);
  @override
  bool get programsLoading => _programsLoading;

  _SavedGroup? get _activeGroup => _savedGroups.where((e) => e.group.id == _activeGroupId).firstOrNull;

  @override
  List<LiveTvChannel> get channels {
    final selected = _activeGroup;
    return filterLiveTvChannelsForFavorites(
      channels: selected == null
          ? _channels
          : _channels
                .where((c) => c.iptvSourceId == selected.sourceId && selected.group.members.contains(c.iptvChannelId))
                .toList(),
      favoritesOnly: _favoritesOnly,
      favoritesLoaded: _favoritesLoaded,
      favorites: _favoriteChannels,
      sourceForChannel: _sourceForChannel,
    );
  }

  String _liveServerScopeKey(LiveTvServerInfo info) => '${info.serverId}\u0000${info.dvrKey}';

  _Scope? _scopeForChannel(LiveTvChannel channel) {
    final key = _liveServerKeyByChannel[liveTvChannelScopeKey(channel)];
    return key == null ? null : _scopeByLiveServer[key];
  }

  String _sourceForChannel(LiveTvChannel channel) => channel.favoriteSource ?? _scopeForChannel(channel)?.source ?? '';

  String _favoriteKeyFor(LiveTvChannel channel) => favoriteChannelKey(_sourceForChannel(channel), channel.key);

  @override
  bool isFavorite(LiveTvChannel channel) => _favoriteKeys.contains(_favoriteKeyFor(channel));

  @override
  Map<String, LiveTvChannel> get favoriteChannelMap => {for (final c in _channels) _favoriteKeyFor(c): c};

  void _refreshFavoriteKeys() => _favoriteKeys = _favoriteChannels.map((f) => f.stableKey).toSet();

  @override
  List<LiveTvProgram> programsFor(LiveTvChannel channel) =>
      _programsByScope[liveTvChannelScopeKey(channel)] ?? const [];

  @override
  bool isRecordingScheduled(LiveTvProgram program) {
    final keys = _recordingKeysForProgram(program);
    for (final key in keys) {
      final override = _recordingOverrides[key];
      if (override != null) return override;
    }
    if (program.recordingRuleKey != null) return true;
    return keys.any(_scheduledKeys.contains);
  }

  @override
  List<NgLtvRow> get rows => _rowsCache ??= _buildRows();

  List<NgLtvRow> _buildRows() {
    final list = channels;
    final groupsBySource = groupLiveTvChannelsBySource(list);
    bool hasCategories(Iterable<LiveTvChannel> cs) =>
        cs.any((c) => c.iptvSourceId != null && (c.iptvGroupTitle?.trim().isNotEmpty ?? false));
    if (groupsBySource.length <= 1 && !hasCategories(list)) {
      return [for (var i = 0; i < list.length; i++) NgLtvRow.channel(list[i], i)];
    }
    final index = <LiveTvChannel, int>{for (var i = 0; i < list.length; i++) list[i]: i};
    final out = <NgLtvRow>[];
    final showSource = groupsBySource.length > 1;
    for (final group in groupsBySource) {
      final isIptv = group.channels.any((c) => c.iptvSourceId != null);
      if (!isIptv || !hasCategories(group.channels) || group.channels.any((c) => c.iptvLineupOrder != null)) {
        if (showSource) out.add(NgLtvRow.header(group.label));
        for (final c in group.channels) {
          out.add(NgLtvRow.channel(c, index[c] ?? 0));
        }
        continue;
      }
      final order = <String>[];
      final byCategory = <String, List<LiveTvChannel>>{};
      for (final c in group.channels) {
        final cat = c.iptvGroupTitle?.trim() ?? '';
        if (!byCategory.containsKey(cat)) {
          order.add(cat);
          byCategory[cat] = [];
        }
        byCategory[cat]!.add(c);
      }
      for (final cat in order) {
        final title = cat.isEmpty ? t.iptv.uncategorizedChannels : cat;
        out.add(NgLtvRow.header(showSource ? '${group.label} · $title' : title));
        for (final c in byCategory[cat]!) {
          out.add(NgLtvRow.channel(c, index[c] ?? 0));
        }
      }
    }
    return out;
  }

  // ---- Tabs ----

  ({bool whatsOn, bool recordings, bool rules}) _tabState() {
    var hasPlex = false;
    var hasDvr = false;
    var rules = false;
    for (final s in multiServer.liveTvServers) {
      final id = ServerId(s.serverId);
      hasPlex = hasPlex || multiServer.getPlexClientForServer(id) != null;
      final dvr = multiServer.getClientForServer(id)?.liveTvDvr;
      if (dvr == null) continue;
      hasDvr = true;
      rules = rules || dvr.supportsRuleProcessing;
    }
    return (whatsOn: hasPlex, recordings: hasDvr || (!appleStoreRestricted && _hasIptv), rules: rules);
  }

  void _refreshTabs() {
    final s = _tabState();
    _showsWhatsOn = s.whatsOn;
    _showsRecordings = s.recordings;
    _canProcessRules = s.rules;
  }

  // ---- Channels ----

  Set<String>? _enabledKeys(List<LiveTvDvr> dvrs) {
    final keys = <String>{};
    var any = false;
    for (final dvr in dvrs) {
      if (dvr.channelMappings.isEmpty) continue;
      any = true;
      for (final m in dvr.channelMappings) {
        if (m.enabled == true && m.channelKey != null) keys.add(m.channelKey!);
      }
    }
    return any ? keys : null;
  }

  String? _sourceTitle(LiveTvServerInfo info) {
    for (final dvr in info.dvrs) {
      if (dvr.key == info.dvrKey) {
        return liveTvNonEmpty(dvr.lineupTitle) ?? liveTvNonEmpty(dvr.lineupURL) ?? liveTvNonEmpty(dvr.lineup);
      }
    }
    return liveTvNonEmpty(info.lineup);
  }

  @override
  Future<void> loadChannels() {
    final inFlight = _channelsFuture;
    if (inFlight != null) return inFlight;
    late final Future<void> load;
    load = _loadChannelsOnce().whenComplete(() {
      if (identical(_channelsFuture, load)) _channelsFuture = null;
    });
    return _channelsFuture = load;
  }

  Future<void> _loadChannelsOnce() async {
    if (_disposed) return;
    _loading = _channels.isEmpty;
    _error = null;
    _changed();
    try {
      final profileId = profiles.activeId;
      final servers = multiServer.liveTvServers;
      var iptvChannels = <LiveTvChannel>[];
      var iptvSources = <IptvSourceSummary>[];
      var vodSources = <IptvSourceSummary>[];
      final groups = <_SavedGroup>[];
      if (profileId != null) {
        try {
          iptvSources = await iptv.sources(profileId);
          try {
            vodSources = await iptv.vodSources(profileId);
          } on Object catch (e, s) {
            appLogger.w('Could not inspect IPTV VOD sources', error: e, stackTrace: s);
          }
          await Future.wait([
            for (final source in iptvSources)
              if (source.channelCount == 0 && source.lastSuccessAt != null)
                iptv.refresh(profileId, source.id).catchError((Object e) {
                  appLogger.w('Could not rebuild IPTV catalog ${source.id}', error: e);
                  return 0;
                }),
          ]);
          iptvChannels = await iptv.channels(profileId);
          for (final source in iptvSources) {
            for (final g in await iptv.lineupGroups(profileId, source.id)) {
              groups.add((sourceId: source.id, sourceName: source.displayName, group: g));
            }
          }
        } on Object catch (e, s) {
          appLogger.e('Failed to load IPTV channels', error: e, stackTrace: s);
        }
      }
      if (_disposed || profiles.activeId != profileId) return;
      _savedGroups = groups;
      if (_activeGroup == null) _activeGroupId = null;
      _hasIptv = iptvSources.isNotEmpty;
      _hasVod = vodSources.isNotEmpty;
      _refreshTabs();

      if (servers.isEmpty && iptvChannels.isEmpty && iptvSources.isEmpty) {
        _loading = false;
        _error = t.liveTv.noDvr;
        _changed();
        return;
      }

      final all = <LiveTvChannel>[...iptvChannels];
      final seen = <String>{for (final c in iptvChannels) liveTvChannelScopeKey(c)};
      final scopes = <String, _Scope>{};
      final byChannel = <String, String>{};
      final stores = <String, String>{};
      final enabledByServer = <String, Set<String>>{};
      for (final info in servers) {
        final matching = info.dvrs.where((d) => d.key == info.dvrKey).toList();
        final keys = _enabledKeys(matching.isNotEmpty ? matching : info.dvrs);
        if (keys != null) enabledByServer[_liveServerScopeKey(info)] = keys;
      }

      var tried = 0;
      var failed = 0;
      Object? firstFailure;
      await forEachLiveTvServer(
        multiServer,
        resolveClient: multiServer.getClientForServer,
        dedupeByServerId: false,
        body: (client, info) async {
          tried++;
          final liveTv = client.liveTv;
          final source = await liveTv.buildFavoriteChannelSource(lineup: info.lineup);
          final title = _sourceTitle(info);
          final storeKey = liveTv.favoriteStoreKey;
          final serverKey = _liveServerScopeKey(info);
          scopes[serverKey] = (source: source, storeKey: storeKey, mode: liveTv.favoritePersistenceMode);
          stores[source] = storeKey;
          final fetched = await liveTv.fetchChannels(lineup: info.lineup);
          final enabled = enabledByServer[serverKey];
          for (final channel in fetched) {
            if (enabled != null && !enabled.contains(channel.key)) continue;
            final scoped = channel.copyWith(
              liveDvrKey: info.dvrKey,
              liveTvSourceTitle: title,
              favoriteSource: source,
              favoriteStoreKey: storeKey,
            );
            final dedupe = liveTvChannelScopeKey(scoped);
            if (seen.add(dedupe)) {
              byChannel[dedupe] = serverKey;
              all.add(scoped);
            }
          }
        },
        onError: (client, info, e, s) {
          failed++;
          firstFailure ??= e;
          appLogger.e('Failed to load channels from server ${info.serverId}', error: e);
        },
      );

      final failure = firstFailure;
      if (failure != null && failed == tried && iptvChannels.isEmpty) {
        if (_disposed) return;
        final message = localizedLoadErrorText(failure, context: t.liveTv.title);
        final keep = _channels.isNotEmpty;
        _loading = false;
        if (!keep) _error = message;
        _changed();
        if (keep) notify?.call(message, error: true);
        return;
      }
      if (failure != null && tried > 0 && failed == tried && iptvChannels.isNotEmpty && !_disposed) {
        notify?.call(localizedLoadErrorText(failure, context: t.liveTv.title), error: true);
      }

      all.sort((a, b) {
        final an = double.tryParse(a.number ?? '') ?? 999999;
        final bn = double.tryParse(b.number ?? '') ?? 999999;
        return an.compareTo(bn);
      });
      final ordered = {
        for (final c in iptvChannels)
          if (c.iptvLineupOrder != null) ?c.iptvSourceId,
      };
      final queues = <String, Iterator<LiveTvChannel>>{
        for (final source in ordered) source: iptvChannels.where((c) => c.iptvSourceId == source).iterator,
      };
      for (var i = 0; i < all.length; i++) {
        final q = queues[all[i].iptvSourceId];
        if (q != null && q.moveNext()) all[i] = q.current;
      }
      if (_disposed || profiles.activeId != profileId) return;

      _channels = all;
      _scopeByLiveServer
        ..clear()
        ..addAll(scopes);
      _liveServerKeyByChannel
        ..clear()
        ..addAll(byChannel);
      _storeBySource
        ..clear()
        ..addAll(stores);
      _loading = false;
      _refreshTabs();
      _changed();

      final load = _loadFavorites();
      _favoritesFuture = load;
      unawaited(
        load.whenComplete(() {
          if (identical(_favoritesFuture, load)) _favoritesFuture = null;
        }),
      );
      await _loadPrograms();
    } catch (e, s) {
      final message = localizedLoadErrorMessage(e, s, context: t.liveTv.title);
      _loading = false;
      _error = message;
      _changed();
    }
  }

  // ---- Favourites ----

  Future<void> _loadFavorites() async {
    final generation = ++_favoritesGeneration;
    final profileId = profiles.activeId;
    _favoritesWritable = false;
    final previousStores = Map<String, String>.of(_storeBySource);
    final scopes = Map<String, _Scope>.of(_scopeByLiveServer);
    final stores = Map<String, String>.of(_storeBySource);
    final merged = <FavoriteChannel>[];
    final ok = <String>{};
    final bad = <String>{};
    final seen = <String>{};
    var iptvFailed = false;

    await forEachLiveTvServer(
      multiServer,
      resolveClient: multiServer.getClientForServer,
      dedupeByServerId: false,
      body: (client, info) async {
        final liveTv = client.liveTv;
        final storeKey = liveTv.favoriteStoreKey;
        final serverKey = _liveServerScopeKey(info);
        final source = await liveTv.buildFavoriteChannelSource(lineup: info.lineup);
        scopes[serverKey] = (source: source, storeKey: storeKey, mode: liveTv.favoritePersistenceMode);
        stores[source] = storeKey;
        if (ok.contains(storeKey)) return;
        final fetched = await liveTv.fetchFavoriteChannels();
        ok.add(storeKey);
        bad.remove(storeKey);
        for (final f in fetched) {
          stores[f.source] = storeKey;
          if (seen.add(f.stableKey)) merged.add(f);
        }
      },
      onError: (client, info, e, s) {
        final storeKey = client.liveTv.favoriteStoreKey;
        if (!ok.contains(storeKey)) bad.add(storeKey);
        appLogger.e('Failed to load favorite channels for $storeKey', error: e, stackTrace: s);
      },
    );
    if (_disposed || generation != _favoritesGeneration || profiles.activeId != profileId) return;
    if (profileId != null) {
      try {
        for (final f in await iptv.favorites(profileId)) {
          stores.putIfAbsent(f.source, () => 'iptv:$profileId');
          if (seen.add(f.stableKey)) merged.add(f);
        }
      } on Object catch (e, s) {
        iptvFailed = true;
        appLogger.e('Failed to load IPTV favorites', error: e, stackTrace: s);
      }
    }
    for (final f in _favoriteChannels) {
      final storeKey = previousStores[f.source];
      if (storeKey != null && bad.contains(storeKey) && seen.add(f.stableKey)) merged.add(f);
    }
    if (_disposed || generation != _favoritesGeneration || profiles.activeId != profileId) return;
    _scopeByLiveServer
      ..clear()
      ..addAll(scopes);
    _storeBySource
      ..clear()
      ..addAll(stores);
    _favoriteChannels = merged;
    _refreshFavoriteKeys();
    _favoritesLoaded = (bad.isEmpty && !iptvFailed) || ok.isNotEmpty || merged.isNotEmpty;
    _favoritesWritable = bad.isEmpty && !iptvFailed;
    _changed();
  }

  void _enqueue(void Function() mutation) {
    final pending = _favoritesFuture;
    unawaited(
      _mutations
          .run(() async {
            if (pending != null) await pending;
            if (_disposed) return;
            if (!_favoritesWritable) {
              notify?.call(t.liveTv.favoritesLoadFailed, error: true);
              return;
            }
            mutation();
            _changed();
            await _persistFavorites();
          })
          .catchError((Object e, StackTrace s) {
            appLogger.e('Failed to mutate favorite channels', error: e, stackTrace: s);
            notify?.call(t.liveTv.favoritesUpdateFailed, error: true);
          }),
    );
  }

  @override
  void toggleFavorite(LiveTvChannel channel) => _enqueue(() {
    final source = _sourceForChannel(channel);
    final key = favoriteChannelKey(source, channel.key);
    final storeKey = channel.favoriteStoreKey ?? _scopeForChannel(channel)?.storeKey;
    if (storeKey != null) _storeBySource[source] = storeKey;
    if (_favoriteKeys.contains(key)) {
      _favoriteChannels = _favoriteChannels.where((f) => f.id != channel.key || f.source != source).toList();
    } else {
      _favoriteChannels = [..._favoriteChannels, FavoriteChannel.fromLiveTvChannel(channel, source)];
    }
    _refreshFavoriteKeys();
  });

  @override
  void applyFavoriteOrder(List<FavoriteChannel> reordered) => _enqueue(() {
    _favoriteChannels = reordered;
    _refreshFavoriteKeys();
  });

  @override
  void removeFavorite(FavoriteChannel favorite) => _enqueue(() {
    _favoriteChannels = _favoriteChannels.where((f) => f.stableKey != favorite.stableKey).toList();
    _refreshFavoriteKeys();
  });

  Future<void> _persistFavorites() async {
    final byStore = <String, List<FavoriteChannel>>{};
    for (final f in _favoriteChannels) {
      final storeKey = _storeBySource[f.source];
      if (storeKey == null) continue;
      byStore.putIfAbsent(storeKey, () => []).add(f);
    }
    final written = <String>{};
    final writes = <Future<void>>[];
    for (final info in multiServer.liveTvServers) {
      final client = multiServer.getClientForServer(ServerId(info.serverId));
      if (client == null) continue;
      final scope = _scopeByLiveServer[_liveServerScopeKey(info)];
      if (scope == null || !written.add(scope.storeKey)) continue;
      final storeChannels = byStore[scope.storeKey] ?? const <FavoriteChannel>[];
      final list = switch (scope.mode) {
        FavoriteChannelPersistenceMode.sharedFullList => storeChannels,
        FavoriteChannelPersistenceMode.serverSlice => storeChannels.where((f) => f.source == scope.source).toList(),
      };
      writes.add(client.liveTv.setFavoriteChannels(list));
    }
    final profileId = profiles.activeId;
    if (profileId != null) {
      for (final sourceId in _channels.map((c) => c.iptvSourceId).whereType<String>().toSet()) {
        final source = iptvFavoriteSource(sourceId);
        final ordered = <String>[];
        for (final f in _favoriteChannels.where((f) => f.source == source)) {
          for (final c in _channels) {
            if (c.iptvSourceId != sourceId || c.key != f.id) continue;
            final id = c.iptvChannelId;
            if (id != null) ordered.add(id);
            break;
          }
        }
        writes.add(iptv.saveFavoriteOrder(profileId, sourceId, ordered));
      }
    }
    await Future.wait(writes);
  }

  @override
  void setFavoritesOnly(bool value) {
    if (_favoritesOnly == value) return;
    _favoritesOnly = value;
    _changed();
  }

  @override
  void setGroup(String? id) {
    _activeGroupId = (id == null || id.isEmpty) ? null : id;
    _changed();
  }

  // ---- Reload / rules ----

  /// Runs [action] on every DVR-capable server and tells the page how it went (Keith's `_broadcastToDvrs`).
  Future<bool> _broadcast({
    required String label,
    required String success,
    required String failure,
    required Future<void> Function(LiveTvDvrSupport dvr, LiveTvServerInfo info) action,
  }) async {
    var failed = 0;
    var admin = 0;
    final futures = <Future<void>>[];
    for (final info in multiServer.liveTvServers) {
      final dvr = multiServer.getClientForServer(ServerId(info.serverId))?.liveTvDvr;
      if (dvr == null) continue;
      futures.add(() async {
        try {
          await action(dvr, info);
        } catch (e, s) {
          failed++;
          if (e is MediaServerHttpException && e.statusCode == 403) admin++;
          appLogger.w('$label failed for DVR ${info.dvrKey}', error: e, stackTrace: s);
        }
      }());
    }
    if (futures.isEmpty) return false;
    await Future.wait(futures);
    if (_disposed) return false;
    if (failed == 0) {
      notify?.call(success, error: false);
    } else {
      notify?.call(admin == failed ? t.liveTv.dvrAdminRequired : failure, error: true);
    }
    return true;
  }

  @override
  Future<void> reloadGuide() async {
    await _broadcast(
      label: 'Reload guide',
      success: t.liveTv.guideReloadRequested,
      failure: t.liveTv.guideReloadFailed,
      action: (dvr, info) => dvr.reloadGuide(info.dvrKey),
    );
    final profileId = profiles.activeId;
    if (profileId != null) {
      final sources = await iptv.sources(profileId);
      if (sources.isNotEmpty) {
        var failed = 0;
        await Future.wait(
          sources.map((source) async {
            try {
              await iptv.refresh(profileId, source.id);
            } on Object catch (e, s) {
              failed++;
              appLogger.e('IPTV source refresh failed for ${source.id}', error: e, stackTrace: s);
            }
          }),
        );
        notify?.call(failed == 0 ? t.iptv.refreshComplete : t.iptv.refreshFailed(count: failed), error: failed != 0);
      }
    }
    await loadChannels();
  }

  @override
  Future<void> processRecordingRules() async {
    await _broadcast(
      label: 'processRecordingRules',
      success: t.liveTv.rulesProcessRequested,
      failure: t.liveTv.rulesProcessFailed,
      action: (dvr, _) => dvr.processRecordingRules(),
    );
  }

  // ---- Programmes ----

  @override
  Future<void> setWindow(DateTime start) {
    _windowStart = DateTime(start.year, start.month, start.day, start.hour, start.minute >= 30 ? 30 : 0);
    _programsLoading = true;
    _changed();
    return _loadPrograms();
  }

  @override
  Future<void> jumpToNow() {
    _windowStart = ngLtvDefaultWindowStart(DateTime.now());
    _programsLoading = true;
    _changed();
    return _loadPrograms();
  }

  bool _current(int generation) => !_disposed && generation == _programGeneration;

  Future<void> _loadPrograms() async {
    if (_disposed) return;
    final generation = ++_programGeneration;
    final startEpoch = _windowStart.millisecondsSinceEpoch ~/ 1000;
    final endEpoch = windowEnd.millisecondsSinceEpoch ~/ 1000;
    final from = DateTime.fromMillisecondsSinceEpoch(startEpoch * 1000, isUtc: true);
    final to = DateTime.fromMillisecondsSinceEpoch(endEpoch * 1000, isUtc: true);
    _programsLoading = true;
    _changed();
    try {
      final all = <LiveTvProgram>[];
      final scheduled = <String>{};
      await forEachLiveTvServer(
        multiServer,
        resolveClient: multiServer.getClientForServer,
        isCurrent: () => _current(generation),
        body: (client, info) async {
          final programs = await client.liveTv.fetchSchedule(from: from, to: to);
          if (!_current(generation)) return;
          all.addAll(programs);
          await _addScheduledKeys(
            client: client,
            serverId: ServerId(info.serverId),
            keys: scheduled,
            generation: generation,
          );
        },
        onError: (client, info, e, s) {
          if (_current(generation)) appLogger.e('Failed to load programs from server ${info.serverId}', error: e);
        },
      );
      if (!_current(generation)) return;
      if (_channels.any((c) => c.iptvSourceId != null)) {
        final profileId = profiles.activeId;
        if (profileId != null) {
          try {
            all.addAll(await iptv.schedule(profileId, from, to));
          } on Object catch (e, s) {
            if (_current(generation)) appLogger.e('Failed to load IPTV guide window', error: e, stackTrace: s);
          }
        }
      }
      if (!_current(generation)) return;
      _programsByScope = _indexPrograms(all, _channels);
      _scheduledKeys = scheduled;
      _recordingOverrides = const {};
      _programsLoading = false;
      _changed();
    } catch (e) {
      if (!_current(generation)) return;
      appLogger.e('Failed to load guide programs', error: e);
      _programsLoading = false;
      _changed();
    }
  }

  Map<String, List<LiveTvProgram>> _indexPrograms(List<LiveTvProgram> programs, List<LiveTvChannel> channels) {
    final byIdentifier = <String, List<LiveTvProgram>>{};
    for (final p in programs) {
      final id = p.channelIdentifier?.trim();
      if (id == null || id.isEmpty) continue;
      (byIdentifier[id] ??= []).add(p);
    }
    final indexed = <String, List<LiveTvProgram>>{};
    for (final channel in channels) {
      final candidates = <LiveTvProgram>{...(byIdentifier[channel.key] ?? const [])};
      final identifier = channel.identifier;
      if (identifier != null && identifier != channel.key) candidates.addAll(byIdentifier[identifier] ?? const []);
      indexed[liveTvChannelScopeKey(channel)] =
          candidates.where((p) => liveTvProgramMatchesChannel(p, channel)).toList()
            ..sort((a, b) => (a.beginsAt ?? 0).compareTo(b.beginsAt ?? 0));
    }
    return indexed;
  }

  Future<void> _addScheduledKeys({
    required MediaServerClient client,
    required ServerId serverId,
    required Set<String> keys,
    int? generation,
  }) async {
    final dvr = client.liveTvDvr;
    if (dvr == null) return;
    bool stale() => generation != null && !_current(generation);
    try {
      final grabs = await dvr.fetchScheduledRecordings();
      if (stale()) return;
      for (final g in grabs) {
        _addGrabKeys(g, serverId, keys);
      }
    } catch (e) {
      if (stale()) return;
      appLogger.d('Failed to load scheduled recordings for $serverId', error: e);
    }
    try {
      final rules = await dvr.fetchRecordingRules(includeGrabs: true, includeStorage: false);
      if (stale()) return;
      for (final rule in rules) {
        for (final g in rule.grabOperations) {
          _addGrabKeys(g, serverId, keys);
        }
      }
    } catch (e) {
      if (stale()) return;
      appLogger.d('Failed to load active recording grabs for $serverId', error: e);
    }
  }

  void _addGrabKeys(MediaGrabOperation grab, ServerId serverId, Set<String> keys) {
    final status = grab.status?.trim().toLowerCase();
    final active =
        status == null || status.isEmpty || status == 'scheduled' || status == 'grabbing' || status == 'recording';
    final program = grab.program;
    if (!active || program == null) return;
    keys.addAll(_recordingKeysForProgram(program, fallbackServerId: serverId.value));
  }

  Set<String> _recordingKeysForProgram(LiveTvProgram program, {String? fallbackServerId}) {
    final serverId = liveTvNonEmpty(program.serverId) ?? liveTvNonEmpty(fallbackServerId);
    if (serverId == null) return const <String>{};
    final keys = <String>{};
    String keyOf(String type, String value) => '$serverId\u0000$type\u0000$value';
    for (final v in [program.ratingKey, program.guid, program.key]) {
      final n = liveTvNonEmpty(v);
      if (n != null) keys.add(keyOf('media', n));
    }
    final channelId = liveTvNonEmpty(program.channelIdentifier);
    final begins = program.beginsAt;
    if (channelId != null && begins != null) keys.add(keyOf('slot', '$channelId|$begins|${program.endsAt ?? ''}'));
    return keys;
  }

  @override
  void recordingStateChanged(LiveTvProgram program, bool scheduled) {
    final keys = _recordingKeysForProgram(program);
    if (keys.isNotEmpty) {
      _recordingOverrides = {..._recordingOverrides, for (final k in keys) k: scheduled};
      _changed();
    }
    unawaited(_refreshScheduledKeys());
  }

  Future<void> _refreshScheduledKeys() async {
    final keys = <String>{};
    await forEachLiveTvServer(
      multiServer,
      resolveClient: multiServer.getClientForServer,
      body: (client, info) => _addScheduledKeys(client: client, serverId: ServerId(info.serverId), keys: keys),
    );
    if (_disposed) return;
    _scheduledKeys = keys;
    _changed();
  }
}
