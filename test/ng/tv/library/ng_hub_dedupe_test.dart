import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/library/ng_library_screen.dart';

import '../../../test_helpers/media_items.dart';

MediaItem _m(String id) => testMediaItem(id: id, title: id, serverId: 'tower');

MediaHub _hub(String id, List<String> ids) =>
    MediaHub(id: id, title: id, type: 'movie', items: [for (final i in ids) _m(i)]);

void main() {
  hubPrepareTests();
  hubTitleTests();
  hubOrderTests();
  test('a hub row drops the posters the row above already shows, while it keeps 4', () {
    final out = ngDedupeConsecutiveHubs([
      _hub('trending', ['a', 'b', 'c', 'd', 'e']),
      _hub('recent', ['a', 'b', 'f', 'g', 'h', 'i']),
      _hub('short', ['f', 'g', 'h', 'x']),
      _hub('empty', []),
    ]);
    expect(out.map((h) => h.id), ['trending', 'recent', 'short']);
    expect(out[1].items.map((i) => i.id), ['f', 'g', 'h', 'i']);
    // Taking f, g, h out would leave 1: the row stays whole.
    expect(out[2].items.map((i) => i.id), ['f', 'g', 'h', 'x']);
  });
}

void hubTitleTests() {
  test('hub titles lose the redundant kind and use sentence case', () {
    expect(ngHubTitle('Trending Movies This Week'), 'Trending this week');
    expect(ngHubTitle('Recently Added Movies'), 'Recently added');
    expect(ngHubTitle('Top Rated in Movies'), 'Top rated');
    expect(ngHubTitle('More from Alien'), 'More from Alien');
    expect(ngHubTitle('Continue Watching'), 'Continue watching');
    expect(ngHubTitle('Top by richard linklater'), 'Top by Richard Linklater');
  });
}

void hubOrderTests() {
  test('Recommended order: continue, recently added, the rest, trending, collections', () {
    MediaHub h(String id, String title) => MediaHub(id: id, identifier: id, title: title, type: 'movie', items: []);
    final out = ngOrderHubs([
      h('a', 'Trending Movies This Week'),
      h('b', 'Action for you'),
      h('c', 'Collections'),
      h('d', 'Recently Added Movies'),
      h('e', 'Continue Watching'),
      h('f', 'Drama for you'),
    ]);
    expect(out.map((x) => x.id), ['e', 'd', 'b', 'f', 'a', 'c']);
  });
}

void hubPrepareTests() {
  MediaHub h(String id, String title, List<String> ids) =>
      MediaHub(id: id, identifier: id, title: title, type: 'movie', items: [for (final i in ids) _m(i)]);
  final nine = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k'];

  test('Recommended hides short rows, tops up Continue watching and puts Recently released after Recently added', () {
    final out = ngPrepareHubs([
      h('trend', 'Trending', ['t1', 't2', 't3', 't4', 't5', 't6', 't7']),
      h('short', 'Top in indie', ['x', 'y', 'z']),
      h('rel', 'Recently released', ['r1', 'r2', 'r3', 'r4', 'r5', 'r6']),
      h('cont', 'Continue Watching', ['c1', 'c2']),
      h('add', 'Recently Added', nine),
    ]);
    expect(out.map((x) => x.id), ['cont', 'add', 'rel', 'trend']);
    expect(out.first.items.map((i) => i.id), ['c1', 'c2', 'a', 'b', 'c', 'd']);
    expect(out[1].items.map((i) => i.id), ['e', 'f', 'g', 'h', 'i', 'j', 'k']);
    // The borrowed cards are marked, so they open normally and offer no "Remove from Continue Watching".
    expect(ngContinueFill(out.first), {for (final i in out.first.items.skip(2)) i.globalKey});
    expect(ngContinueFill(out[1]), isEmpty);
  });

  test('an episode hub shows one poster per show', () {
    final ep = [
      for (final n in ['1', '2', '3'])
        testMediaItem(
          id: 'e$n',
          title: 'e$n',
          serverId: 'tower',
        ).copyWith(kind: MediaKind.episode, grandparentId: 'show'),
      testMediaItem(id: 'e4', title: 'e4', serverId: 'tower').copyWith(kind: MediaKind.episode, grandparentId: 'other'),
    ];
    final out = ngGroupHubByShow(MediaHub(id: 'x', title: 'x', type: 'episode', items: ep));
    expect(out.items.map((i) => i.id), ['e1', 'e4']);
  });
}
