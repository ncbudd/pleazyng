import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/library/ng_copy_watch_sync.dart';
import 'package:plezy/ng/core/titles/library_roles.dart';
import 'package:plezy/ng/core/titles/title_group.dart';
import 'package:plezy/utils/watch_state_notifier.dart';

import '../../../test_helpers/media_items.dart';

MediaItem _copy(String id, String library, {bool watched = false}) => testMediaItem(
  id: id,
  kind: MediaKind.movie,
  title: 'Avatar',
  serverId: 'tower',
  libraryId: library,
  viewCount: watched ? 1 : 0,
);

void main() {
  test('one copy watched marks the other copies once; their own events do not bounce back', () async {
    final hd = _copy('hd', '1');
    final uhd = _copy('uhd', '2');
    final stereo = _copy('3d', '3');
    final registry = NgCopyRegistry.instance..clear();
    addTearDown(registry.clear);
    registry.addAll([
      TitleGroup([
        TitleCopy(item: hd, role: NgLibraryRole.standard),
        TitleCopy(item: uhd, role: NgLibraryRole.uhd),
        TitleCopy(item: stereo, role: NgLibraryRole.stereo3d),
      ]),
    ]);
    final events = StreamController<WatchStateEvent>.broadcast(sync: true);
    addTearDown(events.close);
    final marked = <String>[];
    var enabled = true;
    final sync = NgCopyWatchSync(
      enabled: () => enabled,
      events: events.stream,
      mark: (item, watched) async {
        marked.add('${item.id}:$watched');
        // The real watch action reports the copy it marked.
        WatchStateNotifier().notifyWatched(item: item, isNowWatched: watched);
      },
    );
    addTearDown(sync.dispose);
    final notifier = WatchStateNotifier().stream.listen(events.add);
    addTearDown(notifier.cancel);

    WatchStateNotifier().notifyWatched(item: uhd, isNowWatched: true);
    await pumpEventQueue();
    expect(marked, unorderedEquals(['hd:true', '3d:true']));

    // Unwatching follows too.
    marked.clear();
    WatchStateNotifier().notifyWatched(item: hd, isNowWatched: false);
    await pumpEventQueue();
    expect(marked, unorderedEquals(['uhd:false', '3d:false']));

    // Off: nothing follows.
    marked.clear();
    enabled = false;
    WatchStateNotifier().notifyWatched(item: hd, isNowWatched: true);
    await pumpEventQueue();
    expect(marked, isEmpty);
  });

  test('after a profile switch the watched marks of the profile before do not count', () async {
    final hd = _copy('hd', '1');
    final uhd = _copy('uhd', '2');
    final registry = NgCopyRegistry.instance..clear();
    addTearDown(registry.clear);
    final titles = [
      TitleGroup([TitleCopy(item: hd, role: NgLibraryRole.standard), TitleCopy(item: uhd, role: NgLibraryRole.uhd)]),
    ];
    registry.addAll(titles);
    final events = StreamController<WatchStateEvent>.broadcast(sync: true);
    addTearDown(events.close);
    final marked = <String>[];
    final sync = NgCopyWatchSync(
      enabled: () => true,
      events: events.stream,
      mark: (item, watched) async => marked.add('${item.id}:$watched'),
    );
    addTearDown(sync.dispose);
    final notifier = WatchStateNotifier().stream.listen(events.add);
    addTearDown(notifier.cancel);

    WatchStateNotifier().notifyWatched(item: hd, isNowWatched: true);
    await pumpEventQueue();
    expect(marked, ['uhd:true']);

    // Another profile, for whom neither copy is watched, finishes the same film.
    marked.clear();
    sync.reset();
    expect(registry.siblingsOf(hd.globalKey), isEmpty);
    registry.addAll(titles);
    WatchStateNotifier().notifyWatched(item: hd, isNowWatched: true);
    await pumpEventQueue();
    expect(marked, ['uhd:true']);
  });
}
