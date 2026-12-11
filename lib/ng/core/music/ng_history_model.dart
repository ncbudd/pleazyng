import 'package:flutter/widgets.dart';

import '../../../media/media_item.dart';

enum NgHistoryTab { thisTv, everywhere, mostPlayed }

@immutable
class NgHistoryEntry {
  const NgHistoryEntry({required this.key, required this.item, this.when, this.plays});

  /// Unique in its list.
  final String key;
  final MediaItem item;
  final DateTime? when;

  /// How many times the loaded history holds this track (null when the list cannot say).
  final int? plays;
}

/// One list of the page (this TV, the server, most played).
@immutable
class NgHistoryList {
  const NgHistoryList({this.entries = const [], this.loading = false, this.failed = false, this.hasMore = false});

  final List<NgHistoryEntry> entries;
  final bool loading;
  final bool failed;
  final bool hasMore;
}

@immutable
class NgHistorySnapshot {
  const NgHistorySnapshot({
    this.thisTv = const NgHistoryList(loading: true),
    this.everywhere = const NgHistoryList(),
    this.mostPlayed = const [],
    this.serverNames = const [],
    this.serverIndex = 0,
    this.syncDevice,
    this.syncing = false,
  });

  final NgHistoryList thisTv;

  /// The chosen server's history (a Plex music library): empty with [serverNames] empty when the account has none.
  final NgHistoryList everywhere;
  final List<NgHistoryEntry> mostPlayed;

  /// "Library · Server" for each server history on offer; the Everywhere tab shows when there is one.
  final List<String> serverNames;
  final int serverIndex;

  /// The paired device whose history can be synced, or null when sync is not offered.
  final String? syncDevice;
  final bool syncing;
}

/// The history data over Keith's store, server history and device sync. Tests pass a fake.
abstract interface class NgHistorySource implements Listenable {
  NgHistorySnapshot get snapshot;

  Future<void> reload();
  Future<void> more(NgHistoryTab tab);
  Future<void> selectServer(int index);
  Future<void> sync(BuildContext context);
  Future<void> clear();
}
