import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';
import '../../../media/media_server_client.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/hidden_libraries_provider.dart';
import '../../../providers/libraries_provider.dart';
import '../../../screens/libraries/filters_bottom_sheet.dart';
import '../../../services/music/music_account_scope.dart';
import '../../../services/music/music_experience.dart';
import '../../../services/music/music_library_store.dart';
import '../../../services/music/music_offline_bundle.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../services/music/music_station.dart';
import '../../../services/sync_rule_executor.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/content_utils.dart';
import '../../../utils/media_server_http_client.dart' show AbortController;
import '../../../utils/provider_extensions.dart';
import '../../core/music/ng_station_model.dart';

/// The station builder's data over Keith's logic (his `MusicStationScreen`, move for move): the recipe, the guarded
/// preview, save with the home pin and the download rule, playing the preview, downloading it and deleting.
class AppNgStationSource extends ChangeNotifier implements NgStationSource {
  AppNgStationSource(this._context, {this.station})
    : _experience = _context.read<MusicExperience>(),
      _profile = _context.read<ActiveProfileProvider>(),
      _id = station?.id ?? const Uuid().v4() {
    _profileGeneration = _profile.identityMutationGeneration;
    final rule = station;
    _title = rule?.title ?? '';
    _limit = rule?.trackLimit ?? 100;
    _minutes = rule?.durationMinutes ?? 0;
    _storage = rule?.storageLimitMiB ?? 0;
    _libraryKey = rule == null ? null : '${rule.serverId}:${rule.libraryId}';
    _refreshHours = rule?.refreshHours ?? 0;
    _wifiOnly = rule?.wifiOnly ?? true;
    _filters = rule?.filters ?? [];
    _sort = rule?.sort ?? 'random';
    _descending = rule?.descending ?? true;
    _continuous = rule?.continuous ?? false;
    _albums = rule?.albums ?? false;
    if (rule != null) {
      unawaited(
        _experience.store.document('carStationPin', rule.id).then((pin) {
          if (_current && pin != null) {
            _pinned = true;
            _tick();
          }
        }),
      );
    }
    _context.read<LibrariesProvider>().addListener(_tick);
    _context.read<HiddenLibrariesProvider>().addListener(_tick);
  }

  final BuildContext _context;
  final MusicStation? station;
  final MusicExperience _experience;
  final ActiveProfileProvider _profile;
  final String _id;
  late final int _profileGeneration;

  String _title = '';
  int _limit = 100, _minutes = 0, _storage = 0, _refreshHours = 0;
  String? _libraryKey;
  List<LibraryFilter> _filters = [];
  String _sort = 'random';
  bool _albums = false, _busy = false, _wifiOnly = true, _descending = true, _continuous = false, _pinned = false;
  bool _saved = false, _disposed = false;
  String? _error;
  List<MediaItem> _preview = [];
  MusicStationBatch? _previewBatch;
  MediaServerClient? _previewClient;
  Object? _previewAuthentication;
  String? _previewAccountScope;
  bool _previewOffline = false;
  AbortController? _abort;
  int _revision = 0;
  String? _presetTitle;

  void _tick() {
    if (!_disposed) notifyListeners();
  }

  bool get _current =>
      !_disposed &&
      _context.mounted &&
      _experience.store.active &&
      identical(_context.read<MusicExperience>(), _experience) &&
      identical(_context.read<ActiveProfileProvider>(), _profile) &&
      _profile.activeId == _experience.store.profileId &&
      _profile.identityMutationGeneration == _profileGeneration &&
      !_profile.isBinding &&
      _profile.lastBindingSucceeded;

  List<MediaLibrary> get _libraries {
    final hidden = _context.read<HiddenLibrariesProvider>();
    return _context
        .read<LibrariesProvider>()
        .libraries
        .where(
          (l) =>
              l.kind == MediaKind.artist &&
              l.serverId != null &&
              !l.hidden &&
              !hidden.hiddenLibraryKeys.contains(l.globalKey),
        )
        .toList();
  }

  MediaLibrary? get _library => _libraries.where((l) => l.globalKey == _libraryKey).firstOrNull;

  String _presetLabel(MusicStationPreset preset) => switch (preset) {
    MusicStationPreset.shuffledTracks => '${t.common.shuffle} · ${t.libraries.groupings.tracks}',
    MusicStationPreset.shuffledAlbums => t.musicExperience.shuffleAlbums,
    MusicStationPreset.leastPlayed => '${t.libraries.sortLabels.playCount} ↑',
    MusicStationPreset.oldestReleases => '${t.libraries.sortLabels.releaseDate} ↑',
  };

  @override
  NgStationSnapshot get snapshot {
    final library = _library;
    final canPin =
        library?.serverId != null && _context.tryGetMediaClientForServer(ServerId(library!.serverId!)) != null;
    return NgStationSnapshot(
      isEdit: station != null,
      title: _title,
      libraries: [for (final l in _libraries) (key: l.globalKey, label: '${l.title} · ${l.serverName ?? l.serverId}')],
      libraryKey: library?.globalKey,
      presets: [
        for (final p in MusicStationPreset.values)
          NgStationPreset(
            id: p.name,
            label: _presetLabel(p),
            chosen: p.sort == _sort && p.albums == _albums && p.descending == _descending,
          ),
      ],
      sort: _sort,
      descending: _descending,
      albums: _albums,
      limit: _limit,
      minutes: _minutes,
      storage: _storage,
      refreshHours: _refreshHours,
      wifiOnly: _wifiOnly,
      continuous: _continuous,
      pinned: _pinned,
      canPin: canPin,
      filterCount: _filters.length,
      busy: _busy,
      error: _error,
      saved: _saved,
      previewOffline: _previewOffline,
      preview: [
        for (final track in _preview)
          NgStationTrack(
            key: track.globalKey,
            title: track.displayTitle,
            artist: track.trackArtistTitle,
            artPath: track.thumbPath ?? track.parentThumbPath,
            serverId: track.serverId,
          ),
      ],
    );
  }

  void _dirty() {
    _preview = [];
    _saved = false;
    _tick();
  }

  @override
  void setTitle(String value) {
    _title = value;
    _dirty();
  }

  @override
  void applyPreset(String id) {
    if (_busy) return;
    final preset = MusicStationPreset.values.where((p) => p.name == id).firstOrNull;
    if (preset == null) return;
    final label = _presetLabel(preset);
    if (_title.trim().isEmpty || _title == _presetTitle) _title = label;
    _presetTitle = label;
    if (_albums != preset.albums) _filters = [];
    _albums = preset.albums;
    _sort = preset.sort;
    _descending = preset.descending;
    _dirty();
  }

  @override
  void setLibrary(String key) {
    if (_busy) return;
    _libraryKey = key;
    _filters = [];
    _dirty();
  }

  @override
  void setSort(String value) {
    if (_busy) return;
    _sort = value;
    _dirty();
  }

  @override
  void setDescending(bool value) {
    if (_busy) return;
    _descending = value;
    _dirty();
  }

  @override
  void setAlbums(bool value) {
    if (_busy) return;
    _albums = value;
    _filters = [];
    _dirty();
  }

  @override
  void setLimit(int value) {
    _limit = value;
    _dirty();
  }

  @override
  void setMinutes(int value) {
    _minutes = value;
    _dirty();
  }

  @override
  void setStorage(int value) {
    _storage = value;
    _dirty();
  }

  @override
  void setRefreshHours(int value) {
    _refreshHours = value;
    _dirty();
  }

  @override
  void setWifiOnly(bool value) {
    _wifiOnly = value;
    _dirty();
  }

  @override
  void setContinuous(bool value) {
    _continuous = value;
    _dirty();
  }

  @override
  void setPinned(bool value) {
    if (_busy) return;
    _pinned = value;
    _saved = false;
    _tick();
  }

  MusicStation _station() {
    final library = _library;
    if (library == null) throw StateError('Select a library');
    return MusicStation(
      id: _id,
      title: _title.trim(),
      continuous: _continuous,
      serverId: library.serverId!,
      libraryId: library.id,
      filters: _filters,
      sort: _sort,
      descending: _descending,
      albums: _albums,
      refreshHours: _refreshHours,
      wifiOnly: _wifiOnly,
      trackLimit: _limit,
      durationMinutes: _minutes,
      storageLimitMiB: _storage,
    );
  }

  Future<void> _run(Future<void> Function(int revision) action) async {
    final revision = ++_revision;
    _busy = true;
    _error = null;
    _tick();
    try {
      if (!_current) throw StateError('Station editor profile changed');
      await action(revision);
    } catch (error) {
      appLogger.w('Station builder failed', error: error);
      if (!_disposed && revision == _revision) _error = t.musicExperience.error;
    } finally {
      if (!_disposed && revision == _revision) {
        _busy = false;
        _tick();
      }
    }
  }

  @override
  Future<void> editFilters(BuildContext context) => _run((revision) async {
    final library = _library;
    if (library == null) return;
    final client = _context.tryGetMediaClientForServer(ServerId(library.serverId!));
    if (client == null || client.isOfflineMode) return;
    final plex = _context.tryGetPlexClientForServer(ServerId(library.serverId!));
    final authentication = client.authenticationSessionId;
    final scope = musicAccountScope(client);
    final kind = _albums ? MediaKind.album : MediaKind.track;
    bool current() =>
        _current &&
        revision == _revision &&
        _library?.globalKey == library.globalKey &&
        !client.isOfflineMode &&
        identical(_context.tryGetMediaClientForServer(ServerId(library.serverId!)), client) &&
        identical(client.authenticationSessionId, authentication) &&
        scope == musicAccountScope(client);
    final listing = await client.fetchLibraryFiltersWithValues(library.id, libraryKind: kind);
    if (!context.mounted || !current()) return;
    List<LibraryFilter>? selected;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: Text(t.musicTools.rules)),
          body: FiltersBottomSheet(
            filters: listing.filters,
            selectedFilters: _filters,
            onFiltersChanged: (value) => selected = value,
            serverId: library.serverId!,
            libraryKey: library.id,
            cachedValues: listing.cachedValues,
            loadFilterValues: (filter) async {
              if (!current() || plex == null) return [];
              final values = await plex.getFilterValues(filter.key);
              return current() ? values : [];
            },
          ),
        ),
      ),
    );
    if (!current() || selected == null) return;
    _filters = selected!;
    _preview = [];
  });

  @override
  Future<void> preview() => _run((revision) async {
    _preview = [];
    _previewBatch = null;
    _previewClient = null;
    _previewAuthentication = null;
    _previewAccountScope = null;
    _previewOffline = false;
    _tick();
    final station = _station();
    final client = _context.tryGetMediaClientForServer(ServerId(station.serverId));
    if (client == null || client.isOfflineMode) {
      final downloads = _context.read<DownloadProvider>().downloadedTracks;
      final snapshot = await _experience.store.document('stationSnapshot', station.id);
      if (!_disposed && revision == _revision && _current) {
        _previewOffline = true;
        _preview = musicSnapshotTracks(
          snapshot,
          downloads,
          accountScope: client == null ? null : musicAccountScope(client),
        ).where((track) => track.serverId == station.serverId && track.libraryId == station.libraryId).toList();
      }
      return;
    }
    final authentication = client.authenticationSessionId;
    final accountScope = musicAccountScope(client);
    _abort?.abort();
    final abort = _abort = AbortController();
    final batch = await station.preview(
      client,
      abort: abort,
      current: () =>
          _current &&
          _library?.serverId == station.serverId &&
          _library?.id == station.libraryId &&
          identical(
            client,
            _experience.clientFor(
              MediaItem(
                id: station.id,
                backend: client.backend,
                kind: MediaKind.track,
                serverId: station.serverId,
                libraryId: station.libraryId,
              ),
            ),
          ),
    );
    final items = batch.tracks;
    if (_disposed ||
        !_context.mounted ||
        revision != _revision ||
        !_current ||
        !identical(client, _context.tryGetMediaClientForServer(ServerId(station.serverId))) ||
        !identical(authentication, client.authenticationSessionId) ||
        accountScope != musicAccountScope(client)) {
      return;
    }
    _preview = items;
    _previewBatch = batch;
    _previewClient = client;
    _previewAuthentication = authentication;
    _previewAccountScope = accountScope;
  });

  @override
  Future<void> save() => _run((_) async {
    final station = _station(), downloads = _context.read<DownloadProvider>();
    final client = _context.tryGetMediaClientForServer(ServerId(station.serverId));
    await _experience.store.database.transaction(() async {
      await _experience.store.saveDocument('station', station.id, station.toJson());
      if (!_pinned) {
        await _experience.store.deleteDocument('carStationPin', station.id);
      } else if (client != null) {
        await _experience.store.saveDocument('carStationPin', station.id, {
          'id': station.id,
          'account': musicAccountScope(client),
        });
      }
    });
    if (_current) _experience.pins.refresh();
    if (!_current) return;
    // Reuse Downloads' network scheduling, profile ownership and cleanup links.
    // A station refresh tops up downloads; it never silently deletes copies.
    final oldRules = downloads.syncRules.values
        .where(
          (rule) =>
              rule.targetType == ContentTypes.musicStation &&
              rule.ratingKey == station.id &&
              (rule.serverId != station.serverId || station.refreshHours == 0),
        )
        .toList();
    for (final rule in oldRules) {
      if (!_current) return;
      await downloads.deleteSyncRule(rule.globalKey);
    }
    if (!_current) return;
    if (station.refreshHours > 0) {
      await downloads.createSyncRule(
        serverId: ServerId(station.serverId),
        ratingKey: station.id,
        targetType: ContentTypes.musicStation,
        episodeCount: station.trackLimit,
        downloadFilter: SyncRuleFilter.all,
        downloadLinksInitialized: true,
      );
    }
    _saved = true;
  });

  bool get _previewSourceCurrent {
    final client = _previewClient;
    return _current &&
        _library != null &&
        !_previewOffline &&
        _preview.isNotEmpty &&
        _previewBatch?.isCurrent() == true &&
        client != null &&
        !client.isOfflineMode &&
        identical(client, _experience.clientFor(_preview.first)) &&
        identical(_previewAuthentication, client.authenticationSessionId) &&
        _previewAccountScope == musicAccountScope(client);
  }

  @override
  Future<void> play({String? startKey}) => _run((_) async {
    if (!_current || _library == null) throw StateError('Station preview source changed');
    final startTrack = startKey == null ? null : _preview.where((t) => t.globalKey == startKey).firstOrNull;
    final candidates = _previewOffline
        ? musicSnapshotTracks({
            'version': 1,
            'tracks': _preview.map((track) => musicIdentity(track).toJson()).toList(),
          }, _context.read<DownloadProvider>().downloadedTracks)
        : _previewSourceCurrent
        ? List<MediaItem>.of(_preview)
        : <MediaItem>[];
    final library = _library!;
    final tracks = candidates
        .where((track) => track.serverId == library.serverId && track.libraryId == library.id)
        .toList();
    if (tracks.isEmpty || startTrack != null && !tracks.any((track) => track.globalKey == startTrack.globalKey)) {
      throw StateError('Station preview is no longer playable');
    }
    if (!_previewOffline && _continuous) {
      final batch = _previewBatch;
      final music = _experience.music;
      if (batch == null || !batch.matches(_station()) || music is! MusicStationRadioControls) {
        throw StateError('Station radio preview changed');
      }
      final outcome = await (music as MusicStationRadioControls).playStationRadio(batch, startTrack: startTrack);
      if (outcome == InstantMixOutcome.empty) throw StateError('Station radio is empty');
      return;
    }
    await _experience.music.playFromList(
      tracks: tracks,
      startTrack: startTrack,
      offline: _previewOffline,
      playContext: MusicPlayContext(title: _title, kind: MusicPlayContextKind.mix),
    );
  });

  @override
  Future<void> download() => _run((_) async {
    if (_preview.isEmpty) return;
    final tracks = List<MediaItem>.of(_preview);
    final client = _previewClient;
    bool sourceCurrent() => _previewSourceCurrent;
    if (!sourceCurrent()) throw StateError('Station preview source changed');
    await _context.read<DownloadProvider>().queueListDownload(tracks, client!, sourceCurrent: sourceCurrent);
    if (!sourceCurrent()) return;
    await _experience.store.completeStationSnapshot(_id, {
      'version': 1,
      'id': _id,
      'title': _title,
      'accountScope': _previewAccountScope,
      'tracks': tracks.map((t) => musicIdentity(t).toJson()).toList(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    _saved = true;
  });

  @override
  Future<bool> delete() async {
    var gone = false;
    await _run((_) async {
      final downloads = _context.read<DownloadProvider>();
      for (final rule
          in downloads.syncRules.values
              .where((rule) => rule.targetType == ContentTypes.musicStation && rule.ratingKey == _id)
              .toList()) {
        if (!_current) return;
        await downloads.deleteSyncRule(rule.globalKey);
      }
      await _experience.store.deleteDocument('station', _id);
      await _experience.store.deleteDocument('stationSnapshot', _id);
      await _experience.store.deleteDocument('stationPending', _id);
      gone = true;
    });
    return gone;
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    _abort?.abort();
    if (_context.mounted) {
      _context.read<LibrariesProvider>().removeListener(_tick);
      _context.read<HiddenLibrariesProvider>().removeListener(_tick);
    }
    super.dispose();
  }
}
