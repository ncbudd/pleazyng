import '../../../media/library_genre.dart';
import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../../../media/media_library.dart';

/// Data access boundary used by `HomeExtras` to load server-backed Home v2 rows.
abstract interface class HomeDataPort {
  /// Movie libraries in rail order (one per merged group, using its primary).
  List<MediaLibrary> get movieLibraries;

  /// Show libraries in rail order (one per merged group, using its primary).
  List<MediaLibrary> get showLibraries;

  Future<List<MediaItem>> items(MediaLibrary library, LibraryQuery query);
  Future<List<MediaItem>> related(MediaItem seed, {int count = 24});
  Future<List<LibraryGenre>> genres(MediaLibrary library);
  Future<List<MediaItem>> collections(MediaLibrary library, {int size = 40});
  Future<List<MediaItem>> collectionItems(MediaItem collection, {int size = 30});
}
