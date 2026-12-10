import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../media/media_item.dart';
import '../../../providers/hidden_libraries_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../core/search/global_search.dart';

/// [NgSearchSource] over the app: every connected server of the profile, minus hidden libraries.
class NgAppSearchSource implements NgSearchSource {
  const NgAppSearchSource({required this.multiServer, required this.hidden});

  /// Reads the providers from [context] (the shell builds one per build; the screen hands the newest to its model).
  factory NgAppSearchSource.of(BuildContext context) => NgAppSearchSource(
    multiServer: context.read<MultiServerProvider>(),
    hidden: context.read<HiddenLibrariesProvider>(),
  );

  final MultiServerProvider multiServer;
  final HiddenLibrariesProvider hidden;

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
    return result.candidates;
  }
}
