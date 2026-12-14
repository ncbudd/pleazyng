import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';
import '../../../media/media_playlist.dart';
import '../../../providers/hidden_libraries_provider.dart';
import '../../../providers/libraries_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../screens/playlist/playlist_detail_screen.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/media_server_http_client.dart' show AbortController;
import '../../../utils/music_navigation.dart';
import '../../core/music/ng_music_library.dart';
import '../../core/music/ng_music_model.dart';

/// The app's music library paging: Keith's `fetchLibraryPagedContent` (albums, artists, songs) and
/// `fetchPlaylistsPage` (audio playlists), 60 at a time, for the first music library on an online server.
class AppNgMusicLibrarySource extends ChangeNotifier implements NgMusicLibrarySource {
  // ignore: prefer_initializing_formals
  AppNgMusicLibrarySource(this._context, {NgLibraryView view = NgLibraryView.albums}) : _view = view;

  static const int _page = 60;

  final BuildContext _context;
  NgLibraryView _view;
  String? _letter;
  int _libraryIndex = 0;
  bool _loading = true;
  bool _failed = false;
  bool _disposed = false;
  int _total = 0;
  int _revision = 0;
  List<MediaLibrary> _libraries = const [];
  final Map<int, NgLibraryEntry> _entries = {};
  final Set<int> _pending = {};
  AbortController? _abort;

  @override
  NgLibraryView get view => _view;
  @override
  bool get hasLibrary => _libraries.isNotEmpty;
  @override
  bool get loading => _loading;
  @override
  bool get failed => _failed;
  @override
  int get count => _total;
  @override
  String? get letter => _letter;
  @override
  List<String> get libraryNames => [for (final l in _libraries) l.title];
  @override
  int get libraryIndex => _libraryIndex;

  MediaLibrary? get _library => _libraries.isEmpty ? null : _libraries[_libraryIndex.clamp(0, _libraries.length - 1)];

  void _tick() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _findLibraries() async {
    final libraries = _context.read<LibrariesProvider?>();
    final hidden = _context.read<HiddenLibrariesProvider?>();
    if (libraries == null) {
      _libraries = const [];
      return;
    }
    await hidden?.ensureInitialized();
    _libraries = [
      for (final l in libraries.libraries)
        if (l.kind == MediaKind.artist &&
            l.serverId != null &&
            !(hidden?.hiddenLibraryKeys.contains(l.globalKey) ?? false))
          l,
    ];
  }

  @override
  Future<void> reload() async {
    final revision = ++_revision;
    _abort?.abort();
    _abort = AbortController();
    _entries.clear();
    _pending.clear();
    _loading = true;
    _failed = false;
    _total = 0;
    _tick();
    try {
      if (_libraries.isEmpty) await _findLibraries();
      if (_libraries.isNotEmpty) await _fetch(0, revision);
    } catch (error, stack) {
      appLogger.w('Music library failed to load', error: error, stackTrace: stack);
      if (_disposed || revision != _revision) return;
      _failed = true;
    }
    if (_disposed || revision != _revision) return;
    _loading = false;
    _tick();
  }

  Future<void> _fetch(int start, int revision) async {
    final library = _library;
    if (library == null) return;
    final client = _context.read<MultiServerProvider?>()?.getClientForServer(ServerId(library.serverId!));
    if (client == null) throw StateError('No server for this library');
    final abort = _abort;
    if (_view == NgLibraryView.playlists) {
      final page = await client.fetchPlaylistsPage(playlistType: 'audio', start: start, size: _page, abort: abort);
      if (_disposed || revision != _revision) return;
      _total = page.totalCount;
      for (final (i, p) in page.items.indexed) {
        _entries[start + i] = _playlistEntry(p);
      }
      return;
    }
    final kind = switch (_view) {
      NgLibraryView.albums => MediaKind.album,
      NgLibraryView.artists => MediaKind.artist,
      _ => MediaKind.track,
    };
    final page = await client.fetchLibraryPagedContent(
      library.id,
      query: LibraryQuery(kind: kind, offset: start, limit: _page, nameStartsWith: _letter),
      libraryKind: library.kind,
      abort: abort,
    );
    if (_disposed || revision != _revision) return;
    _total = page.totalCount;
    for (final (i, item) in page.items.indexed) {
      _entries[start + i] = _entry(item, start + i);
    }
  }

  NgLibraryEntry _entry(MediaItem item, int index) {
    switch (_view) {
      case NgLibraryView.artists:
        return NgLibraryEntry(
          menuItem: item,
          card: NgMusicCard(
            key: item.globalKey,
            title: item.displayTitle,
            kind: NgMusicCardKind.artist,
            item: item,
            artPath: item.thumbPath,
            serverId: item.serverId,
            onOpen: (context) => navigateToArtist(context, item),
          ),
        );
      case NgLibraryView.songs:
        return NgLibraryEntry(
          track: item,
          menuItem: item,
          card: NgMusicCard(
            key: item.globalKey,
            title: item.displayTitle,
            subtitle: item.trackArtistTitle ?? item.grandparentTitle,
            kind: NgMusicCardKind.track,
            item: item,
            artPath: item.thumbPath ?? item.parentThumbPath,
            serverId: item.serverId,
            onOpen: (context) => _playFrom(context, item, index),
          ),
        );
      default:
        return NgLibraryEntry(
          menuItem: item,
          card: NgMusicCard(
            key: item.globalKey,
            title: item.displayTitle,
            subtitle: item.albumArtistTitle ?? item.parentTitle,
            kind: NgMusicCardKind.album,
            item: item,
            artPath: item.thumbPath,
            serverId: item.serverId,
            onOpen: (context) => navigateToAlbum(context, item),
          ),
        );
    }
  }

  NgLibraryEntry _playlistEntry(MediaPlaylist p) => NgLibraryEntry(
    menuItem: p,
    card: NgMusicCard(
      key: p.globalKey,
      title: p.displayTitle,
      subtitle: p.leafCount == null ? null : t.music.trackCount(n: p.leafCount!),
      kind: NgMusicCardKind.playlist,
      artPath: p.displayImagePath,
      serverId: p.serverId,
      onOpen: (context) async {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => PlaylistDetailScreen(playlist: p, onChanged: () => unawaited(reload())),
          ),
        );
      },
    ),
  );

  /// Plays the loaded songs from [index] on (the loaded part of the list is the queue).
  Future<void> _playFrom(BuildContext context, MediaItem track, int index) async {
    final loaded = <MediaItem>[];
    for (var i = 0; _entries.containsKey(i); i++) {
      final t = _entries[i]!.track;
      if (t != null) loaded.add(t);
    }
    await playTracks(
      context,
      tracks: loaded.isEmpty ? [track] : loaded,
      startTrack: track,
      playContext: MusicPlayContext(title: _library?.title ?? track.displayTitle, kind: MusicPlayContextKind.tracks),
    );
  }

  @override
  NgLibraryEntry? entryAt(int index) {
    final hit = _entries[index];
    if (hit != null) return hit;
    final start = index ~/ _page * _page;
    if (!_loading && index < _total && _pending.add(start)) {
      final revision = _revision;
      unawaited(
        _fetch(start, revision)
            .catchError((Object e, StackTrace s) => appLogger.w('Music library page failed', error: e, stackTrace: s))
            .whenComplete(() {
              _pending.remove(start);
              _tick();
            }),
      );
    }
    return null;
  }

  @override
  Future<void> setView(NgLibraryView view) async {
    if (view == _view) return;
    _view = view;
    _letter = null;
    await reload();
  }

  @override
  Future<void> setLetter(String? letter) async {
    _letter = letter;
    await reload();
  }

  @override
  Future<void> selectLibrary(int index) async {
    _libraryIndex = index;
    _letter = null;
    await reload();
  }

  @override
  void dispose() {
    _disposed = true;
    _abort?.abort();
    super.dispose();
  }
}
