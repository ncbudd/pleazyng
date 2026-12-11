import 'package:flutter/widgets.dart';

import '../../../iptv/iptv_models.dart';
import '../../../iptv/iptv_sports_guide.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_program.dart';

/// What the show schedule page (`liv-04`, "air times") reads and asks for. The app version wraps Keith's
/// `LiveTvShowScheduleScreen` logic (the EPG query, DVR client, the programme sheet and tuning); tests use a fake.
abstract class NgShowScheduleSource extends ChangeNotifier {
  /// The show's title.
  String get title;
  bool get loading;

  /// Every showing in the window, earliest first.
  List<LiveTvProgram> get programs;

  /// The show can be recorded (a DVR client and a showing with a guide id): Keith's "Record show" button.
  bool get canRecordShow;

  /// This showing can be recorded or cancelled on its own.
  bool canRecord(LiveTvProgram program);

  /// A rule is already recording this showing.
  bool isScheduled(LiveTvProgram program);
  LiveTvChannel? channelFor(LiveTvProgram program);
  Future<void> load();

  /// Records this showing through Keith's options sheet, or (already scheduled) manages it: his delete-rule confirm.
  Future<void> toggle(BuildContext context, LiveTvProgram program);

  /// A series rule already records this show (any showing carries one): the board's switch is on.
  bool get seriesRecording;

  /// The series switch: off records the show (Keith's Record show), on opens the programme sheet of a showing
  /// that has the rule, where his cancel and confirm are.
  Future<void> toggleSeries(BuildContext context);

  /// Keith's Record show: the options sheet seeded with the first showing that has a guide id.
  Future<void> recordShow(BuildContext context);

  /// Keith's tap: watch it when it is on, else the programme sheet.
  void open(BuildContext context, LiveTvProgram program);

  /// The programme sheet.
  void sheet(BuildContext context, LiveTvProgram program);
}

/// What the Sports tab (`liv-05`) reads: matches found in the IPTV guide, and the teams followed. Keith's
/// `IptvSportsScreen` loads and saves the same way.
abstract class NgSportsSource extends ChangeNotifier {
  bool get loading;
  bool get failed;
  List<IptvSportsFixture> get fixtures;
  bool isFollowed(String team);
  bool get busy;
  Future<void> load();
  Future<void> toggleTeam(BuildContext context, String team);
}

/// What the Movies and shows tab reads: Keith's IPTV VOD catalogue (Xtream and Dispatcharr).
abstract class NgVodSource extends ChangeNotifier {
  bool get loading;

  /// A plain message when the catalogue could not load, else null.
  String? get error;

  /// No IPTV source offers VOD.
  bool get noSources;
  List<IptvSourceSummary> get sources;
  String? get sourceId;
  List<IptvVodCategory> get categories;
  String? get categoryId;
  IptvVodKind get kind;
  String get query;

  /// The catalogue after the search text.
  List<IptvVodItem> get items;
  IptvVodProgress? progressFor(String itemId);
  Future<void> load();
  Future<void> reload();
  void setKind(IptvVodKind kind);
  void setSource(String? id);
  void setCategory(String? id);
  void setQuery(String text);

  /// Keith's details screen for [item]; reloads the progress when it closes.
  Future<void> open(BuildContext context, IptvVodItem item);
}

/// One result of the guide search: a programme on a channel.
typedef NgGuideHit = ({LiveTvProgram program, LiveTvChannel channel});
