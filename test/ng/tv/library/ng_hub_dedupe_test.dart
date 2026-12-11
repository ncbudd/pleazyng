import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/ng/tv/library/ng_library_screen.dart';

import '../../../test_helpers/media_items.dart';

MediaItem _m(String id) => testMediaItem(id: id, title: id, serverId: 'tower');

MediaHub _hub(String id, List<String> ids) =>
    MediaHub(id: id, title: id, type: 'movie', items: [for (final i in ids) _m(i)]);

void main() {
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
