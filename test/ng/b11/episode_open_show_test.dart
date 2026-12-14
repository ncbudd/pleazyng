import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/library/ng_library_actions.dart';
import 'package:plezy/services/settings_service.dart';

import '../../test_helpers/media_items.dart';

/// OK on a Recommended poster that is an episode (Recently added) opens its show, not the player.
void main() {
  final episode = testMediaItem(
    id: 'e7',
    backend: MediaBackend.plex,
    kind: MediaKind.episode,
    title: 'Rain',
  ).copyWith(grandparentId: 'show1', grandparentTitle: 'Sample Show', grandparentThumbPath: '/show1/thumb');

  test('an episode in a Recommended row opens the show; Continue Watching and the details setting keep theirs', () {
    expect(ngOpensShowForEpisode(episode, continueRow: false, episodeAction: EpisodeAction.play), isTrue);
    expect(ngOpensShowForEpisode(episode, continueRow: true, episodeAction: EpisodeAction.play), isFalse);
    expect(ngOpensShowForEpisode(episode, continueRow: false, episodeAction: EpisodeAction.details), isFalse);
    final movie = testMediaItem(id: 'm1', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Film');
    expect(ngOpensShowForEpisode(movie, continueRow: false, episodeAction: EpisodeAction.play), isFalse);
  });

  test('the show carries the id, title and poster of the episode row', () {
    final show = ngShowOfEpisode(episode);
    expect(show.kind, MediaKind.show);
    expect(show.id, 'show1');
    expect(show.title, 'Sample Show');
    expect(show.thumbPath, '/show1/thumb');
  });
}
