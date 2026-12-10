import '../../../media/library_genre.dart';
import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';
import '../../../media/ids.dart';
import '../../../providers/multi_server_provider.dart';
import '../library/ng_library_data.dart';
import '../titles/library_roles.dart';
import 'home_data_port.dart';

/// [HomeDataPort] over the app's servers. Copy libraries of one title set (Movies, Movies4k, Movies3D) count
/// once, by their primary, so the extra rows ask each server once per group.
class AppHomeDataPort implements HomeDataPort {
  AppHomeDataPort({
    required this.servers,
    required this.libraries,
    List<NgLibraryGroup> Function(List<MediaLibrary>)? groupsFor,
  }) : _data = AppLibraryData(servers),
       _groupsFor = groupsFor ?? buildLibraryGroups;

  final MultiServerProvider servers;

  /// The visible libraries in rail order.
  final List<MediaLibrary> Function() libraries;
  final List<NgLibraryGroup> Function(List<MediaLibrary>) _groupsFor;
  final AppLibraryData _data;

  List<MediaLibrary> _primaries(MediaKind kind) {
    final visible = libraries();
    final groups = _groupsFor(visible);
    final grouped = <String>{
      for (final group in groups)
        for (final member in group.members) member.globalKey,
    };
    return [
      for (final library in visible)
        if (library.kind == kind)
          if (!grouped.contains(library.globalKey) || groups.any((g) => g.primary.globalKey == library.globalKey))
            library,
    ];
  }

  @override
  List<MediaLibrary> get movieLibraries => _primaries(MediaKind.movie);

  @override
  List<MediaLibrary> get showLibraries => _primaries(MediaKind.show);

  @override
  Future<List<MediaItem>> items(MediaLibrary library, LibraryQuery query) async =>
      (await _data.page(library, query)).items;

  @override
  Future<List<MediaItem>> related(MediaItem seed, {int count = 24}) async {
    final id = serverIdOrNull(seed.serverId);
    final client = id == null ? null : servers.getClientForServer(id);
    if (client == null) return const [];
    final hubs = await client.fetchRelatedHubs(seed.id, count: count);
    return [for (final hub in hubs) ...hub.items];
  }

  @override
  Future<List<LibraryGenre>> genres(MediaLibrary library) => _data.genres(library);

  @override
  Future<List<MediaItem>> collections(MediaLibrary library, {int size = 40}) => _data.collections(library, size: size);

  @override
  Future<List<MediaItem>> collectionItems(MediaItem collection, {int size = 30}) async {
    final id = serverIdOrNull(collection.serverId);
    final client = id == null ? null : servers.getClientForServer(id);
    if (client == null) return const [];
    final page = await client.fetchCollectionPage(collection.id, start: 0, size: size, libraryId: collection.libraryId);
    return page.items;
  }
}
