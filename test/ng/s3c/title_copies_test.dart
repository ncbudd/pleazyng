import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/ng/core/detail/ng_detail_controller.dart';
import 'package:plezy/ng/core/detail/ng_episode_controller.dart';

import '../../test_helpers/media_items.dart';
import 'fake_detail_source.dart';

MediaItem movie(String server, int height) => testMediaItem(
  id: '101',
  serverId: server,
  title: 'Sample',
  mediaVersions: [MediaVersion(id: server, height: height, width: height * 16 ~/ 9)],
);

MediaItem episode(String server, int number, {int season = 1}) => testMediaItem(
  id: '101',
  serverId: server,
  title: 'Episode',
  kind: MediaKind.episode,
  parentIndex: season,
  index: number,
  viewOffsetMs: number * 12000,
);

class _MissingCopies extends FakeDetailSource {
  @override
  Future<MediaItem?> full(MediaItem item) async => switch (item.serverId) {
    'gone' => null,
    'slow' => throw Exception('Timeout'),
    'wrong' => item.copyWith(
      raw: const {
        'ProviderIds': {'Tmdb': '2'},
      },
    ),
    _ => item,
  };
}

class _Shows extends FakeDetailSource {
  @override
  Future<MediaItem?> onDeck(MediaItem show) async => episode(show.serverId!, show.serverId == 'a' ? 1 : 4);
}

void main() {
  test('a stale or contradictory catalog result never becomes a play option', () async {
    final first = movie('one', 1080).copyWith(
      raw: const {
        'ProviderIds': {'Tmdb': '1'},
      },
    );
    final controller = NgDetailController(item: first, source: FakeDetailSource());
    addTearDown(controller.dispose);
    controller.addMatchedCopies([
      first,
      movie('two', 2160).copyWith(
        raw: const {
          'ProviderIds': {'Tmdb': '2'},
        },
      ),
    ]);
    expect(controller.options.single.copy.globalKey, first.globalKey);
  });

  test('late server matches are ranked, scoped to server ID and removed on disconnect', () async {
    final hd = movie('one', 1080);
    final other = movie('two', 2160);
    final controller = NgDetailController(item: hd, source: FakeDetailSource());
    addTearDown(controller.dispose);
    await controller.load(discoverCopies: false);
    controller.syncMatchedCopies([hd, other, other, episode('wrong', 1)]);
    expect(controller.options.map((option) => option.copy.serverId), ['two', 'one']);
    controller.syncMatchedCopies([hd]);
    await Future<void>.delayed(Duration.zero);
    expect(controller.options.single.copy.globalKey, hd.globalKey);
  });

  test('full metadata drops deleted or conflicting copies, keeping temporary failures', () async {
    final first = movie('primary', 1080).copyWith(
      raw: const {
        'ProviderIds': {'Tmdb': '1'},
      },
    );
    final controller = NgDetailController(item: first, source: _MissingCopies());
    addTearDown(controller.dispose);
    final matches = [
      first,
      for (final id in ['gone', 'slow', 'wrong']) movie(id, 2160),
    ];
    controller.syncMatchedCopies(matches);
    await Future<void>.delayed(Duration.zero);
    controller.syncMatchedCopies(matches);
    expect(controller.options.map((o) => o.copy.serverId), ['slow', 'primary']);
  });

  test('each show copy uses its own episode and playback offset', () async {
    MediaItem show(String server) => testMediaItem(id: '1', serverId: server, kind: MediaKind.show);
    final a = show('a');
    final b = show('b');
    final controller = NgDetailController(item: a, source: _Shows());
    addTearDown(controller.dispose);
    controller.addMatchedCopies([a, b]);
    await controller.load(discoverCopies: false);
    expect(controller.episodeForCopy(a)?.index, 1);
    expect(controller.episodeForCopy(b)?.index, 4);
    expect(controller.episodeForCopy(b)?.serverId, 'b');
    expect(controller.episodeForCopy(b)?.viewOffsetMs, 48000);
    controller.syncMatchedCopies([a]);
    expect(controller.episodeForCopy(b), isNull);
  });

  test('episode matches require the same season and episode and preserve primary watched state', () async {
    final a = episode('a', 1);
    final b = episode('b', 1).withWatchedFlag(true);
    final controller = NgEpisodeController(
      item: a,
      source: FakeDetailSource(copyList: [a, b, b, episode('c', 2), episode('d', 1, season: 2), movie('e', 2160)]),
    );
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.options.map((o) => o.copy.serverId), unorderedEquals(['a', 'b']));
    expect(controller.watched, isFalse);
    controller.applyWatched(true);
    expect(controller.watched, isTrue);
    expect(controller.options, hasLength(2));
  });
}
