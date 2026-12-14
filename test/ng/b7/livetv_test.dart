import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/iptv/iptv_sports_guide.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_hub_result.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/ng/core/livetv/ng_livetv_model.dart';
import 'package:plezy/ng/tv/livetv/ng_livetv_screen.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

final DateTime _now = DateTime(2026, 12, 11, 21, 12);

int _e(int h, int m, {int day = 11}) => DateTime(2026, 12, day, h, m).millisecondsSinceEpoch ~/ 1000;

LiveTvChannel _ch(String key, String number, String name, {String? thumb}) =>
    LiveTvChannel(key: key, identifier: key, callSign: name, title: name, number: number, thumb: thumb, serverId: 's1');

LiveTvProgram _p(String ch, String title, int b, int e, {String? summary, bool premiere = false, String? thumb}) =>
    LiveTvProgram(
      key: '$ch-$title',
      title: title,
      beginsAt: b,
      endsAt: e,
      summary: summary,
      premiere: premiere,
      thumb: thumb,
      channelIdentifier: ch,
      serverId: 's1',
    );

class FakeLive extends NgLiveTvSource {
  FakeLive() {
    final c = {
      'a': _ch('a', '2', 'KTVU Fox 2'),
      'b': _ch('b', '4', 'KRON 4'),
      'c': _ch('c', '5', 'KPIX CBS', thumb: 'art:kit-gravity-2013-poster.jpg'),
      'd': _ch('d', '7', 'KGO ABC 7'),
      'e': _ch('e', '9', 'KQED PBS'),
      'f': _ch('f', '101', 'News Now'),
    };
    chans = c.values.toList();
    by = {
      'a': [
        _p(
          'a',
          'Evening News',
          _e(20, 0),
          _e(21, 30),
          summary: 'Tonight\'s headlines, weather and the late-breaking stories from around the bay.',
          thumb: 'art:kit-gravity-2013-poster.jpg',
        ),
        _p('a', 'The Simpsons', _e(21, 30), _e(23, 0)),
      ],
      'b': [
        _p('b', 'Wheel of Luck', _e(20, 30), _e(21, 30)),
        _p('b', 'Quiz Night', _e(21, 30), _e(22, 30)),
        _p('b', 'Late Film: Gravity', _e(22, 30), _e(24, 0)),
      ],
      'c': [
        _p(
          'c',
          'The Daily Show',
          _e(21, 0),
          _e(21, 30),
          summary: 'The host looks at the week\'s news with a guest from the worlds of politics and film.',
          premiere: true,
          thumb: 'art:kit-gravity-2013-poster.jpg',
        ),
        _p('c', 'Below Deck', _e(21, 30), _e(23, 30)),
        _p('c', 'News at 10:30', _e(23, 30), _e(24, 0)),
      ],
      'd': [_p('d', 'Sunday Night Football', _e(20, 0), _e(23, 30)), _p('d', 'Post-game', _e(23, 30), _e(24, 0))],
      'e': [_p('e', 'Nature: Coasts', _e(20, 0), _e(21, 30)), _p('e', 'Great Performances', _e(21, 30), _e(23, 0))],
      'f': [_p('f', 'World News Tonight', _e(20, 0), _e(24, 0))],
    };
  }

  late List<LiveTvChannel> chans;
  late Map<String, List<LiveTvProgram>> by;
  final calls = <String>[];
  bool favs = false;
  final Set<String> favKeys = {};
  DateTime _start = DateTime(2026, 12, 11, 20, 0);
  String? err;
  bool isLoading = false;

  @override
  bool get loading => isLoading;
  @override
  String? get error => err;
  @override
  List<LiveTvChannel> get channels => favs ? chans.where((c) => favKeys.contains(c.key)).toList() : chans;
  @override
  List<LiveTvChannel> get allChannels => chans;
  @override
  int get totalChannelCount => 86;
  @override
  bool get hasIptvSources => true;
  @override
  bool get hasIptvVod => true;
  @override
  bool get showsWhatsOn => true;
  @override
  bool get showsRecordings => true;
  @override
  bool get canProcessRules => true;
  @override
  bool get favoritesOnly => favs;
  @override
  List<NgLtvGroup> get groups => const [NgLtvGroup(id: 'g', label: 'Kids · Source')];
  @override
  String? get activeGroupId => null;
  @override
  bool isFavorite(LiveTvChannel channel) => favKeys.contains(channel.key);
  @override
  bool get canReorderFavorites => favs && favKeys.length > 1;
  @override
  List<FavoriteChannel> get favoriteChannels => const [];
  @override
  Map<String, LiveTvChannel> get favoriteChannelMap => const {};
  @override
  DateTime get windowStart => _start;
  @override
  DateTime get windowEnd => _start.add(ngLtvWindowLength);
  @override
  bool get programsLoading => false;
  @override
  List<LiveTvProgram> programsFor(LiveTvChannel channel) => by[channel.key] ?? const [];
  @override
  bool isRecordingScheduled(LiveTvProgram program) => program.title == 'Quiz Night';
  @override
  List<NgLtvRow> get rows => [for (var i = 0; i < channels.length; i++) NgLtvRow.channel(channels[i], i)];
  @override
  Future<void> loadChannels() async => calls.add('load');
  @override
  Future<void> reloadGuide() async => calls.add('reload');
  @override
  Future<void> processRecordingRules() async => calls.add('rules');
  @override
  Future<void> setWindow(DateTime start) async {
    calls.add('window:${start.hour}');
    _start = start;
    notifyListeners();
  }

  @override
  Future<void> jumpToNow() async {
    calls.add('now');
    _start = DateTime(2026, 12, 11, 20, 0);
    notifyListeners();
  }

  @override
  void setFavoritesOnly(bool value) {
    calls.add('favs:$value');
    favs = value;
    notifyListeners();
  }

  @override
  void setGroup(String? id) => calls.add('group:$id');
  @override
  void toggleFavorite(LiveTvChannel channel) {
    calls.add('fav:${channel.key}');
    favKeys.contains(channel.key) ? favKeys.remove(channel.key) : favKeys.add(channel.key);
    notifyListeners();
  }

  @override
  void applyFavoriteOrder(List<FavoriteChannel> reordered) {}
  @override
  void removeFavorite(FavoriteChannel favorite) {}
  @override
  void recordingStateChanged(LiveTvProgram program, bool scheduled) => calls.add('rec:${program.title}:$scheduled');
}

class FakeOnNow extends NgOnNowSource {
  FakeOnNow() {
    // The same fixed clock the screen reads (ngLtvClock), so minutes left never drift with the test's speed.
    final now = _now.millisecondsSinceEpoch ~/ 1000;
    LiveTvHubEntry e(String ch, String title, String art, int begin, int end) => LiveTvHubEntry(
      metadata: testMediaItem(id: title, kind: MediaKind.movie, title: title, thumbPath: 'art:$art', serverId: 's1'),
      program: _p(ch, title, begin, end, thumb: 'art:$art'),
    );
    hubs = [
      NgOnNowHub(
        key: 'shows',
        title: 'Shows on now',
        entries: [
          e('c', 'The Daily Show', 'kit-gravity-2013-poster.jpg', now - 600, now + 22 * 60 + 30),
          e(
            'b',
            'Below Deck',
            'kit-coraline-2009-poster.jpg',
            DateTime(2099, 1, 1, 21, 30).millisecondsSinceEpoch ~/ 1000,
            DateTime(2099, 1, 1, 22, 30).millisecondsSinceEpoch ~/ 1000,
          ),
        ],
      ),
      NgOnNowHub(
        key: 'films',
        title: 'Films on now',
        entries: [e('d', 'Avatar', 'kit-avatar-2009-backdrop.jpg', now - 600, now + 89 * 60 + 30)],
      ),
    ];
  }

  @override
  bool get loading => false;
  @override
  List<NgOnNowHub> hubs = const [];
  @override
  Future<void> load() async {}
}

class FakeActions extends NgLiveTvActions {
  final calls = <String>[];

  @override
  Future<void> tune(BuildContext context, LiveTvChannel channel, List<LiveTvChannel> channels) async =>
      calls.add('tune:${channel.key}');
  @override
  void showProgram(
    BuildContext context,
    LiveTvChannel channel,
    LiveTvProgram program,
    ValueChanged<bool> onRecording,
  ) => calls.add('program:${channel.key}:${program.title}');
  @override
  void search(
    BuildContext context,
    List<LiveTvChannel> channels,
    void Function(LiveTvChannel) onChannel,
    void Function(LiveTvChannel, LiveTvProgram) onProgram,
  ) => calls.add('search');
  @override
  void reorderFavorites(BuildContext context, NgLiveTvSource source) => calls.add('reorder');
  @override
  void openClassic(BuildContext context) => calls.add('classic');
  @override
  void openIptvSources(BuildContext context) => calls.add('iptv');
  @override
  void openVod(BuildContext context) => calls.add('vod');
  @override
  Future<IptvSportsFeed?> openSports(BuildContext context) async {
    calls.add('sports');
    return null;
  }

  @override
  void openOnNow(BuildContext context, LiveTvHubEntry entry, List<LiveTvChannel> channels) =>
      calls.add('onnow:${entry.metadata.displayTitle}');
  @override
  void sheetOnNow(BuildContext context, LiveTvHubEntry entry, List<LiveTvChannel> channels) =>
      calls.add('onnow-sheet:${entry.metadata.displayTitle}');
  @override
  Widget? recordings(BuildContext context, VoidCallback focusTabs, FocusNode hostNode) => null;
  @override
  Future<void> reloadRecordings() async => calls.add('reloadRec');
}

Widget _host(Widget page) {
  final tokens = NgTokens.tv;
  return ColoredBox(
    color: tokens.base,
    child: Padding(
      padding: EdgeInsets.only(left: tokens.railRestWidth),
      child: page,
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  FakeLive source,
  FakeActions actions, {
  bool golden = false,
  NgLtvTab tab = NgLtvTab.guide,
}) async {
  ngLtvClock = () => _now;
  addTearDown(() => ngLtvClock = DateTime.now);
  await BoardArt.prepare(tester, [
    'art:kit-gravity-2013-poster.jpg',
    'art:kit-coraline-2009-poster.jpg',
    'art:kit-avatar-2009-backdrop.jpg',
  ]);
  await pumpCanvas(
    tester,
    _host(
      NgLiveTvScreen(source: source, onNowSource: FakeOnNow(), actions: actions, showClock: false, initialTab: tab),
    ),
    canvas: tvCanvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _focusGuide(WidgetTester tester) async {
  tester.state<NgLiveTvScreenState>(find.byType(NgLiveTvScreen)).focusActiveTabIfReady();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(loadNgFonts);

  testWidgets('guide shows the header, tabs, the focused programme strip, the ruler and the rows', (tester) async {
    final source = FakeLive();
    await _pump(tester, source, FakeActions(), golden: true);
    await _focusGuide(tester);
    expect(find.text('Live TV'), findsOneWidget);
    expect(find.text('86 channels'), findsOneWidget);
    for (final tab in ['Guide', 'On now', 'Recordings', 'Movies and shows', 'Sports']) {
      expect(find.text(tab), findsOneWidget, reason: tab);
    }
    expect(find.text('Search Live TV'), findsOneWidget);
    // The header block carries Watch / Record / More beside the page's own More.
    for (final b in ['Watch', 'Record']) {
      expect(find.text(b), findsOneWidget, reason: b);
    }
    expect(find.text('More'), findsNWidgets(2));
    expect(find.text('TONIGHT'), findsOneWidget);
    expect(find.text('KTVU Fox 2'), findsOneWidget);
    expect(find.text('Evening News'), findsWidgets);
    expect(find.textContaining('9:00'), findsWidgets);
    await expectCanvas('liv-01-guide-1200');
  });

  testWidgets(
    'down and right move the cursor and the strip follows; OK tunes an airing programme, Hold OK and Menu open the sheet',
    (tester) async {
      final source = FakeLive();
      final actions = FakeActions();
      await _pump(tester, source, actions);
      await _focusGuide(tester);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(find.text('The Daily Show'), findsWidgets);
      expect(find.textContaining('The host looks at the week'), findsOneWidget);
      // On an airing programme OK tunes straight in; Hold OK (or Menu) opens the info sheet.
      await _key(tester, LogicalKeyboardKey.select);
      expect(actions.calls, ['tune:c']);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 300));
      expect(actions.calls.last, 'program:c:The Daily Show');
      // Menu opens it too.
      await _key(tester, LogicalKeyboardKey.contextMenu);
      expect(actions.calls.last, 'program:c:The Daily Show');
      // A programme that has not started opens the sheet on OK.
      await _key(tester, LogicalKeyboardKey.arrowRight);
      final before = actions.calls.length;
      await _key(tester, LogicalKeyboardKey.select);
      expect(actions.calls.length, before + 1);
      expect(actions.calls.last, startsWith('program:c:'));
    },
  );

  testWidgets('channel cell: OK tunes, Hold OK toggles the favorite, Left leaves to the rail', (tester) async {
    final source = FakeLive();
    final actions = FakeActions();
    await _pump(tester, source, actions);
    await _focusGuide(tester);
    await _key(tester, LogicalKeyboardKey.arrowLeft); // programme -> channel cell
    await _key(tester, LogicalKeyboardKey.select);
    expect(actions.calls, ['tune:a']);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 300));
    expect(source.calls, contains('fav:a'));
    expect(find.text('OK'), findsNothing);
  });

  testWidgets('Up from the first row reaches Watch / Record / More, then the tabs; Play/Pause jumps to now', (
    tester,
  ) async {
    final source = FakeLive();
    await _pump(tester, source, FakeActions());
    await _focusGuide(tester);
    await _key(tester, LogicalKeyboardKey.mediaPlayPause);
    expect(source.calls, contains('now'));
    await _key(tester, LogicalKeyboardKey.arrowUp); // header buttons
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ltv-guide-node');
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.debugLabel, contains('ltv-tab'));
  });

  testWidgets('header buttons: Watch tunes, Record and More open the programme sheet, Down returns to the grid', (
    tester,
  ) async {
    final source = FakeLive();
    final actions = FakeActions();
    await _pump(tester, source, actions);
    await _focusGuide(tester);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.select);
    expect(actions.calls, ['tune:a']);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await _key(tester, LogicalKeyboardKey.select);
    expect(actions.calls.last, startsWith('program:a:'));
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await _key(tester, LogicalKeyboardKey.select);
    expect(actions.calls.length, 3);
    expect(actions.calls.last, startsWith('program:a:'));
    await _key(tester, LogicalKeyboardKey.arrowRight); // stops at More
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.select); // back in the grid: OK tunes the airing programme
    expect(actions.calls.last, 'tune:a');
  });

  testWidgets('More lists Keith\'s Live TV actions and Classic Live TV opens his screen', (tester) async {
    final source = FakeLive();
    final actions = FakeActions();
    await _pump(tester, source, actions);
    await tester.tap(find.text('More').first);
    await tester.pump(const Duration(milliseconds: 400));
    for (final label in [
      'Reload Guide',
      'Go to day and time',
      'Favorite channels only',
      'Channel group',
      'IPTV sources and channels',
      'Classic Live TV',
    ]) {
      expect(find.textContaining(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('Classic Live TV'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls, ['classic']);
  });

  testWidgets('Search Live TV and the Movies and shows tab reach Keith\'s screens', (tester) async {
    final source = FakeLive();
    final actions = FakeActions();
    await _pump(tester, source, actions);
    await tester.tap(find.text('Search Live TV'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls, ['search']);
    await tester.tap(find.text('Movies and shows'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Open Movies and shows'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls.last, 'vod');
  });

  testWidgets('On now shows the hub rows with minutes left and OK opens the entry, Hold OK the sheet', (tester) async {
    final source = FakeLive();
    final actions = FakeActions();
    await _pump(tester, source, actions, golden: true, tab: NgLtvTab.onNow);
    expect(find.text('Shows on now'), findsOneWidget);
    expect(find.text('Films on now'), findsOneWidget);
    expect(find.textContaining('min left'), findsWidgets);
    expect(find.textContaining('starts'), findsOneWidget);
    await expectCanvas('liv-02-on-now-1200');
    await tester.tap(find.text('The Daily Show'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls, ['onnow:The Daily Show']);
  });
}
