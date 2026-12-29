import 'package:flutter/widgets.dart';

import '../../../media/media_item.dart';
import '../../../screens/search_screen.dart';
import '../../../utils/search_relevance.dart';
import '../../core/search/global_search.dart';

/// The TV keyboard and the classic search field use the same profile-scoped
/// engine. Keep the engine alive across rebuilds, never across account changes.
class NgAppSearchSource implements NgProfileSearchSource {
  NgAppSearchSource.of(BuildContext context) : _engine = ProfileSearch(context);
  final ProfileSearch _engine;

  @override
  void cancel({bool resetSources = false}) => _engine.cancel(resetSources: resetSources);

  @override
  Future<void> run(String query, ValueChanged<NgSearchBatch> publish) async {
    void emit() {
      final outcome = _engine.outcome;
      if (outcome == null || outcome.query != query) return;
      publish(
        NgSearchBatch(
          items: outcome.result?.candidates ?? const [],
          people: rankPeopleSearchResults(outcome.result?.people ?? const [], query, limit: defaultMediaSearchLimit),
          requestable: outcome.seerr,
          catalogs: outcome.catalogs,
          files: outcome.files,
          finishedFiles: outcome.finishedFiles,
          finishedVod: outcome.finishedVod,
          vod: outcome.iptvVod,
          vodProfile: outcome.iptvVodProfileId,
          partial: outcome.partial || outcome.fileSearchFailed,
        ),
      );
    }

    await _engine.run(query, publish: (_) => emit());
    emit();
  }

  @override
  Future<List<MediaItem>> search(String query) async {
    List<MediaItem> result = const [];
    await run(query, (batch) => result = batch.items);
    return result;
  }
}
