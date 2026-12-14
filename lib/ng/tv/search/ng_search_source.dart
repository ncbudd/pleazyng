import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../media/media_item.dart';
import '../../../media/media_person.dart';
import '../../../models/catalog/catalog_item.dart';
import '../../../models/catalog/catalog_metadata.dart';
import '../../../providers/catalog_sources_provider.dart';
import '../../../providers/hidden_libraries_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/search_relevance.dart';
import '../../core/search/global_search.dart';

/// [NgSearchSource] over the app: every connected server of the profile, minus hidden libraries. It also gives
/// the people of those servers (the same answer as the titles, ranked, so nothing is asked twice) and, when a
/// Seerr is connected, the titles Seerr knows that no server holds (Keith's search screen, same rules).
class NgAppSearchSource implements NgSearchSource, NgSearchExtras {
  NgAppSearchSource({required this.multiServer, required this.hidden, this.catalogs});

  /// Reads the providers from [context] (the shell builds one per build; the screen hands the newest to its model).
  factory NgAppSearchSource.of(BuildContext context) => NgAppSearchSource(
    multiServer: context.read<MultiServerProvider>(),
    hidden: context.read<HiddenLibrariesProvider>(),
    catalogs: context.read<CatalogSourcesProvider?>(),
  );

  final MultiServerProvider multiServer;
  final HiddenLibrariesProvider hidden;
  final CatalogSourcesProvider? catalogs;

  /// Upper bound on how long a slow Seerr holds back the rest (as on Keith's search screen).
  static const Duration seerrTimeout = Duration(seconds: 5);

  String? _lastQuery;
  List<MediaPerson> _lastPeople = const [];

  @override
  Future<List<MediaItem>> search(String query) async {
    await hidden.ensureInitialized();
    final result = await multiServer.aggregationService.searchAcrossServers(
      query,
      hiddenLibraryKeys: hidden.hiddenLibraryKeys,
    );
    // No server answered and at least one failed: that is a failure, not "no results".
    if (result.succeededServerIds.isEmpty && result.failedServerIds.isNotEmpty) {
      throw StateError('Search failed on every server (${result.failedServerIds.length})');
    }
    _lastQuery = query;
    _lastPeople = result.people;
    return result.candidates;
  }

  @override
  Future<List<MediaPerson>> people(String query) async {
    if (_lastQuery != query) return const [];
    return rankPeopleSearchResults(_lastPeople, query, limit: defaultMediaSearchLimit);
  }

  @override
  Future<List<MediaItem>?> requestable(String query) async {
    final seerr = catalogs?.seerrSource;
    if (seerr == null) return null;
    try {
      final items = await seerr.search(query).timeout(seerrTimeout);
      return [
        for (final item in items)
          if (isMissingFromLibrary(item)) item.toMediaItem(),
      ];
    } catch (error) {
      appLogger.w('NG search: Seerr lookup failed', error: error);
      return null;
    }
  }

  /// Seerr titles the media server already reports as available are among the library results.
  static bool isMissingFromLibrary(CatalogItem item) {
    final state = item.serverState;
    return state?.availability != CatalogAvailability.available &&
        state?.availability4k != CatalogAvailability.available;
  }
}
