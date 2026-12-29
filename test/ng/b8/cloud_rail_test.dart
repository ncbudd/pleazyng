import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/tv/home/ng_cloud_rail.dart';
import 'package:plezy/ng/tv/home/ng_home_actions.dart';
import 'package:plezy/sources/source_models.dart';

import '../../test_helpers/media_items.dart';

SourceEntry _file(String id, String title, {Map<String, String> identifiers = const {}}) =>
    SourceEntry(sourceId: 'drive', id: id, title: title, kind: SourceItemKind.video, identifiers: identifiers);

HomeRow _row(String id, HomeRowKind kind, List<MediaItem> items) =>
    HomeRow(id: id, kind: kind, title: id, shape: HomeCardShape.poster, items: items);

class _Inner implements NgHomeActions {
  final calls = <String>[];

  @override
  void open(BuildContext context, MediaItem item, {required bool keepWatching}) => calls.add('open:${item.id}');

  @override
  void play(BuildContext context, MediaItem item) => calls.add('play:${item.id}');

  @override
  void details(BuildContext context, MediaItem item) => calls.add('details:${item.id}');

  @override
  void showMenu(BuildContext focusContext) => calls.add('menu');

  @override
  Widget decorate(
    BuildContext context,
    MediaItem item, {
    required bool keepWatching,
    required VoidCallback onRemovedFromKeepWatching,
    required Widget child,
  }) => KeyedSubtree(key: const ValueKey('decorated'), child: child);

  @override
  Widget? artworkFor(MediaItem item) => const SizedBox(key: ValueKey('inner-art'));
}

void main() {
  test('cloud posters use explicit video completion and clear it for a newer rewatch', () {
    final files = [
      for (final id in ['a', 'b', 'c']) _file(id, id),
    ];
    PublicationProgress cursor(
      int i,
      int time, {
      bool finished = true,
      PublicationMode mode = PublicationMode.watching,
    }) => PublicationProgress(
      entryKey: files[i].key,
      edition: 'e',
      mode: mode,
      session: 's',
      positionMs: 100,
      updatedAt: time,
      finished: finished,
    );
    final feed = NgCloudFeed.withEntries(
      files,
      progress: [
        cursor(0, 1),
        cursor(1, 2, finished: false),
        cursor(1, 1),
        cursor(2, 1, mode: PublicationMode.reading),
      ],
    );
    addTearDown(feed.dispose);
    expect(feed.rowFor([])!.items.map((item) => item.isWatched), [true, false, false]);
  });

  final movie = testMediaItem(id: 'm1', kind: MediaKind.movie, title: 'Matrix', serverId: 'tower');

  test('the cloud row sits under Keep watching, titled Cloud files, one stand-in card per file', () {
    final feed = NgCloudFeed.withEntries([_file('a', 'Home movie 1'), _file('b', 'Home movie 2')]);
    final rows = [
      _row('keep-watching', HomeRowKind.keepWatching, [movie]),
      _row('hub:x:y', HomeRowKind.serverHub, [movie]),
    ];
    final out = feed.insertInto(rows);
    expect(out.map((r) => r.id), ['keep-watching', NgCloudFeed.rowId, 'hub:x:y']);
    final cloud = out[1];
    expect(cloud.title, t.streaming.cloudFiles);
    expect(cloud.items.map((i) => i.title), ['Home movie 1', 'Home movie 2']);
    expect(cloud.minItems, 1);
    // Without Keep watching it leads.
    expect(
      feed
          .insertInto([
            _row('hub:x:y', HomeRowKind.serverHub, [movie]),
          ])
          .first
          .id,
      NgCloudFeed.rowId,
    );
  });

  test('no files, no row; a file a Home row already shows (same IMDb or TMDB id) is left out', () {
    expect(
      NgCloudFeed.withEntries(const []).insertInto([
        _row('keep-watching', HomeRowKind.keepWatching, [movie]),
      ]).length,
      1,
    );

    final served = testMediaItem(
      id: 'm2',
      kind: MediaKind.movie,
      title: 'Alien',
      serverId: 'tower',
      raw: {
        'Guid': [
          {'id': 'tmdb://348'},
        ],
      },
    );
    final feed = NgCloudFeed.withEntries([
      _file('dup', 'Alien (cloud copy)', identifiers: {'plezyMediaType': 'movie', 'tmdb': '348'}),
      _file('new', 'Something else'),
    ]);
    final out = feed.insertInto([
      _row('keep-watching', HomeRowKind.keepWatching, [served]),
    ]);
    expect(out[1].items.map((i) => i.title), ['Something else']);
    // Only that file was a copy: the row is gone when nothing else is left.
    final only = NgCloudFeed.withEntries([
      _file('dup', 'Alien (cloud copy)', identifiers: {'plezyMediaType': 'movie', 'tmdb': '348'}),
    ]);
    expect(
      only.insertInto([
        _row('keep-watching', HomeRowKind.keepWatching, [served]),
      ]).length,
      1,
    );
  });

  testWidgets('cloud cards open the file and have no server menu; every other card goes to the inner actions', (
    tester,
  ) async {
    final opened = <String>[];
    final feed = NgCloudFeed.withEntries([_file('a', 'Home movie 1')], onOpen: (_, entry) => opened.add(entry.id));
    final inner = _Inner();
    final actions = NgCloudHomeActions(inner, feed);
    final cloudItem = NgCloudFeed.itemOf(feed.entries.first);
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );

    actions.open(context, cloudItem, keepWatching: false);
    actions.play(context, cloudItem);
    actions.details(context, cloudItem);
    expect(opened, ['a', 'a', 'a']);
    expect(inner.calls, isEmpty);

    actions.open(context, movie, keepWatching: true);
    actions.play(context, movie);
    expect(inner.calls, ['open:m1', 'play:m1']);

    const probe = SizedBox(key: ValueKey('probe'));
    expect(
      actions.decorate(context, cloudItem, keepWatching: false, onRemovedFromKeepWatching: () {}, child: probe),
      same(probe),
    );
    expect(
      actions.decorate(context, movie, keepWatching: false, onRemovedFromKeepWatching: () {}, child: probe),
      isA<KeyedSubtree>(),
    );
    expect(actions.artworkFor(movie)?.key, const ValueKey('inner-art'));
    expect(feed.entryFor(cloudItem)?.id, 'a');
    expect(feed.entryFor(movie), isNull);
  });
}
