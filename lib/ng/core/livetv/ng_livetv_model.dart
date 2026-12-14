import 'package:flutter/foundation.dart';

import '../../../models/livetv_channel.dart';
import '../../../models/livetv_hub_result.dart';
import '../../../models/livetv_program.dart';

/// One saved IPTV channel group the guide can be narrowed to.
class NgLtvGroup {
  const NgLtvGroup({required this.id, required this.label});

  final String id;
  final String label;
}

/// A line of the guide's channel column: either a source/category label or a channel.
class NgLtvRow {
  const NgLtvRow.header(this.label) : channel = null, channelIndex = -1;
  const NgLtvRow.channel(LiveTvChannel this.channel, this.channelIndex) : label = null;

  final String? label;
  final LiveTvChannel? channel;

  /// Index of [channel] in [NgLiveTvSource.channels].
  final int channelIndex;

  bool get isHeader => channel == null;
}

/// What the NG Live TV page reads and asks for. The app version wraps Keith's servers, IPTV repository and
/// favourites store; tests use a fake. Everything is plain data over Keith's own models, so the guide logic,
/// favourites rules and server calls stay Keith's.
abstract class NgLiveTvSource extends ChangeNotifier {
  /// True until the channel list has loaded the first time.
  bool get loading;

  /// A plain message when nothing could be loaded, else null.
  String? get error;

  /// Every channel after the favourites / group filter (what the guide shows), in channel-number order.
  List<LiveTvChannel> get channels;

  /// Channels before any filter.
  int get totalChannelCount;
  List<LiveTvChannel> get allChannels;

  bool get hasIptvSources;
  bool get hasIptvVod;

  /// What's On lists Plex Live TV hubs; shown only when a Plex server is connected.
  bool get showsWhatsOn;

  /// Recordings: a DVR-capable server, or IPTV sources.
  bool get showsRecordings;
  bool get canProcessRules;

  bool get favoritesOnly;
  List<NgLtvGroup> get groups;
  String? get activeGroupId;

  bool isFavorite(LiveTvChannel channel);
  bool get canReorderFavorites;

  /// The saved favourites, in their order, and the channels they point at (for the reorder sheet).
  List<FavoriteChannel> get favoriteChannels;
  Map<String, LiveTvChannel> get favoriteChannelMap;

  DateTime get windowStart;
  DateTime get windowEnd;
  bool get programsLoading;

  /// The programmes of [channel] inside the window, earliest first.
  List<LiveTvProgram> programsFor(LiveTvChannel channel);
  bool isRecordingScheduled(LiveTvProgram program);

  /// The rows of the channel column, with source/category labels where Keith's guide had them.
  List<NgLtvRow> get rows;

  /// Where messages (snackbars) go; the page sets it.
  void Function(String text, {bool error})? notify;

  Future<void> loadChannels();

  /// Reload guide: asks the servers' DVRs to reload, refreshes IPTV, then reloads channels and programmes.
  Future<void> reloadGuide();
  Future<void> processRecordingRules();

  /// Moves the six-hour window to start at [start] (rounded to the half hour) and reloads the programmes.
  Future<void> setWindow(DateTime start);

  /// Re-anchors the window on now.
  Future<void> jumpToNow();
  void setFavoritesOnly(bool value);
  void setGroup(String? id);
  void toggleFavorite(LiveTvChannel channel);
  void applyFavoriteOrder(List<FavoriteChannel> reordered);
  void removeFavorite(FavoriteChannel favorite);
  void recordingStateChanged(LiveTvProgram program, bool scheduled);
}

/// The clock the page reads; tests set it so goldens do not move with the day.
DateTime Function() ngLtvClock = DateTime.now;

/// The window a guide opens on: an hour before the current half hour, six hours long (Keith's choice).
DateTime ngLtvDefaultWindowStart(DateTime now) {
  var start = DateTime(now.year, now.month, now.day, now.hour);
  if (now.minute >= 30) start = start.add(const Duration(minutes: 30));
  return start.subtract(const Duration(hours: 1));
}

const Duration ngLtvWindowLength = Duration(hours: 6);

/// One row of the On now page: a hub from the server's Live TV discover (Shows on now, Films on now, ...).
class NgOnNowHub {
  const NgOnNowHub({required this.key, required this.title, required this.entries});

  final String key;
  final String title;
  final List<LiveTvHubEntry> entries;
}

/// What the On now tab reads (Plex's Live TV hubs). The app version wraps the Plex clients; tests use a fake.
abstract class NgOnNowSource extends ChangeNotifier {
  bool get loading;
  List<NgOnNowHub> get hubs;
  Future<void> load();
}
