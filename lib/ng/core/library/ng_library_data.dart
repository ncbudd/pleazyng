import '../../../media/ids.dart';
import '../../../media/library_filter_result.dart';
import '../../../media/library_genre.dart';
import '../../../media/library_query.dart';
import '../../../media/media_filter.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_library.dart';
import '../../../media/media_playlist.dart';
import '../../../media/media_server_client.dart';
import '../../../media/media_sort.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../screens/libraries/alpha_jump_helper.dart';
import '../../../screens/libraries/library_alpha_bar_strategy.dart';
import '../../../services/library_query_translator.dart';

/// What the NG library screen reads from a media server. The app implements it over Keith's clients
/// ([AppLibraryData]); tests use a fake.
abstract interface class NgLibraryData {
  Future<LibraryPage<MediaItem>> page(MediaLibrary library, LibraryQuery query);

  /// The library's own rows (Plex library hubs / Jellyfin latest and resume), for the Recommended tab.
  Future<List<MediaHub>> hubs(MediaLibrary library);

  /// The library's collections (Jellyfin and Emby: the server-wide box sets).
  Future<List<MediaItem>> collections(MediaLibrary library, {int size = 200});

  /// The server's video playlists.
  Future<List<MediaPlaylist>> playlists(MediaLibrary library, {int size = 200});

  /// The library's genres, or empty when the server cannot list them.
  Future<List<LibraryGenre>> genres(MediaLibrary library);

  /// Per-letter counts for the A-Z strip (Plex), or null when the server filters by letter instead
  /// (Jellyfin, Emby: `NameStartsWith`).
  Future<AlphaJumpHelper?> letters(
    MediaLibrary library, {
    required List<LibraryFilter> filters,
    required bool descending,
  });

  Future<List<MediaSort>> sortOptions(MediaLibrary library);

  Future<LibraryFilterResult> filters(MediaLibrary library);
  Future<List<MediaFilterValue>> filterValues(MediaLibrary library, MediaFilter filter);
}

/// The folders of a library as the server lays them out (his Group by > Folders). Implemented next to
/// [NgLibraryData]; the library page offers Folders only when its data implements this.
abstract interface class NgFolderData {
  Future<List<MediaItem>> folderRoots(MediaLibrary library);
  Future<List<MediaItem>> folderChildren(MediaLibrary library, MediaItem folder);
}

/// [NgLibraryData] over the signed-in servers.
class AppLibraryData implements NgLibraryData, NgFolderData {
  AppLibraryData(this.servers);

  final MultiServerProvider servers;

  MediaServerClient _client(MediaLibrary library) {
    final id = serverIdOrNull(library.serverId);
    final client = id == null ? null : servers.getClientForServer(id);
    if (client == null) throw StateError('No client for library ${library.globalKey}');
    return client;
  }

  @override
  Future<LibraryPage<MediaItem>> page(MediaLibrary library, LibraryQuery query) =>
      _client(library).fetchLibraryPagedContent(library.id, query: query, libraryKind: library.kind);

  @override
  Future<List<MediaHub>> hubs(MediaLibrary library) =>
      _client(library).fetchLibraryHubs(library.id, libraryName: library.title, libraryKind: library.kind);

  @override
  Future<List<MediaItem>> collections(MediaLibrary library, {int size = 200}) async =>
      (await _client(library).fetchCollectionsPage(library.id, start: 0, size: size)).items;

  @override
  Future<List<MediaPlaylist>> playlists(MediaLibrary library, {int size = 200}) async =>
      (await _client(library).fetchPlaylistsPage(playlistType: 'video', start: 0, size: size)).items;

  @override
  Future<List<LibraryGenre>> genres(MediaLibrary library) async {
    final client = _client(library);
    if (client is! LibraryGenreProvider) return const [];
    return (client as LibraryGenreProvider).fetchLibraryGenres(library.id, libraryKind: library.kind);
  }

  @override
  Future<AlphaJumpHelper?> letters(
    MediaLibrary library, {
    required List<LibraryFilter> filters,
    required bool descending,
  }) async {
    if (library.backend.usesMediaBrowserApi) return null;
    final id = serverIdOrNull(library.serverId);
    final strategy = LibraryAlphaBarStrategy.forBackend(
      library.backend,
      plexClientProvider: () => servers.serverManager.getPlexClient(id!)!,
      libraryKey: library.id,
      isShared: library.isShared,
    );
    final result = await strategy.loadCharacters(
      filters: plexFilterQueryParameters(filters),
      typeId: null,
      descending: descending,
    );
    return result.helper;
  }

  @override
  Future<List<MediaItem>> folderRoots(MediaLibrary library) => _client(library).fetchLibraryFolders(library.id);

  @override
  Future<List<MediaItem>> folderChildren(MediaLibrary library, MediaItem folder) =>
      _client(library).fetchFolderChildren(folder);

  @override
  Future<List<MediaSort>> sortOptions(MediaLibrary library) => _client(library).fetchSortOptions(library.id);

  @override
  Future<List<MediaFilterValue>> filterValues(MediaLibrary library, MediaFilter filter) async {
    // MediaBrowser supplies values with the definitions and has no separate lookup.
    if (library.backend.usesMediaBrowserApi || filter.key.isEmpty) return const [];
    final id = serverIdOrNull(library.serverId);
    final client = id == null ? null : servers.serverManager.getPlexClient(id);
    if (client == null) throw StateError('No Plex client for library ${library.globalKey}');
    return client.getFilterValues(filter.key);
  }

  @override
  Future<LibraryFilterResult> filters(MediaLibrary library) =>
      _client(library).fetchLibraryFiltersWithValues(library.id, libraryKind: library.kind);
}
