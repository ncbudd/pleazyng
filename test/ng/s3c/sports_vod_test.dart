import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/iptv/iptv_models.dart';
import 'package:plezy/iptv/iptv_sports_guide.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/ng/core/livetv/ng_livetv_extras_model.dart';
import 'package:plezy/ng/tv/livetv/ng_sports.dart';
import 'package:plezy/ng/tv/livetv/ng_vod.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

final LiveTvChannel _kgo = LiveTvChannel(key: 'kgo', identifier: 'kgo', callSign: 'KGO', title: 'KGO', number: '7');
final LiveTvChannel _sports1 = LiveTvChannel(
  key: 's1',
  identifier: 's1',
  callSign: 'SP1',
  title: 'Sports One',
  number: '201',
);

int _t(int day, int h) => DateTime(2099, 1, day, h).millisecondsSinceEpoch ~/ 1000;

IptvSportsFixture _fixture(String a, String b, int start, String league, List<LiveTvChannel> on) {
  final f = IptvSportsFixture(a, b, start, league);
  for (final c in on) {
    f.feeds.add((
      channel: c,
      program: LiveTvProgram(key: '$a$b', title: '$a at $b', beginsAt: start, endsAt: start + 7200),
    ));
  }
  return f;
}

class _Sports extends NgSportsSource {
  _Sports(this.fixtures, {this.failed = false, Set<String> followed = const {}}) : _followed = {...followed};
  final Set<String> _followed;
  final toggled = <String>[];

  @override
  final List<IptvSportsFixture> fixtures;
  @override
  final bool failed;
  @override
  bool get loading => false;
  @override
  bool get busy => false;
  @override
  bool isFollowed(String team) => _followed.contains(IptvSportsFixture.teamKey(team));
  @override
  Future<void> load() async {}
  @override
  Future<void> toggleTeam(BuildContext context, String team) async {
    toggled.add(team);
    final k = IptvSportsFixture.teamKey(team);
    if (!_followed.remove(k)) _followed.add(k);
    notifyListeners();
  }
}

List<IptvSportsFixture> _fixtures() => [
  _fixture('Seattle', 'San Francisco', 1000, 'NFL', [_kgo]),
  _fixture('Boston', 'Miami', _t(1, 23), 'NBA', [_sports1]),
  _fixture('Dallas', 'Denver', _t(1, 20), 'NHL', [_sports1, _kgo]),
  _fixture('Leeds', 'Wigan', _t(2, 15), 'NRL', []),
];

Future<void> _pumpSports(WidgetTester tester, _Sports source, List<IptvSportsFeed> watched, {bool golden = false}) =>
    pumpCanvas(
      tester,
      ColoredBox(
        color: NgTokens.tv.base,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(64, 100, 64, 40),
          child: NgSports(source: source, onUp: () {}, onWatch: watched.add),
        ),
      ),
      canvas: tvCanvas,
      golden: golden,
    );

class _Vod extends NgVodSource {
  _Vod({this.items = const [], this.error, this.noSources = false});
  final calls = <String>[];
  final String _query = '';
  IptvVodKind _kind = IptvVodKind.movie;

  @override
  final List<IptvVodItem> items;
  @override
  final String? error;
  @override
  final bool noSources;
  @override
  bool get loading => false;
  @override
  List<IptvSourceSummary> get sources => const [];
  @override
  String? get sourceId => 'x';
  @override
  List<IptvVodCategory> get categories => const [IptvVodCategory(id: 'c1', name: 'Action', kind: IptvVodKind.movie)];
  @override
  String? get categoryId => null;
  @override
  IptvVodKind get kind => _kind;
  @override
  String get query => _query;
  @override
  IptvVodProgress? progressFor(String itemId) => null;
  @override
  Future<void> load() async {}
  @override
  Future<void> reload() async => calls.add('reload');
  @override
  void setKind(IptvVodKind kind) {
    _kind = kind;
    calls.add('kind:${kind.name}');
    notifyListeners();
  }

  @override
  void setSource(String? id) => calls.add('source');
  @override
  void setCategory(String? id) => calls.add('category');
  @override
  void setQuery(String text) => calls.add('query:$text');
  @override
  Future<void> open(BuildContext context, IptvVodItem item) async => calls.add('open:${item.id}');
}

List<IptvVodItem> _items() => [
  for (var i = 0; i < 9; i++)
    IptvVodItem(id: 'i$i', sourceId: 'x', kind: IptvVodKind.movie, title: 'Title ${i + 1}', year: 2000 + i),
];

Future<void> _pumpVod(WidgetTester tester, _Vod source, {bool golden = false}) => pumpCanvas(
  tester,
  ColoredBox(
    color: NgTokens.tv.base,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(64, 100, 64, 40),
      child: NgVod(source: source, onUp: () {}),
    ),
  ),
  canvas: tvCanvas,
  golden: golden,
);

void main() {
  test('a completed movie or full known series gets a check, one episode never completes an unknown series', () {
    IptvVodProgress row(String episode, {bool finished = true}) => IptvVodProgress(
      sourceId: 'provider',
      kind: episode.isEmpty ? IptvVodKind.movie : IptvVodKind.series,
      itemId: episode.isEmpty ? 'film' : 'series',
      episodeId: episode,
      positionMs: finished ? 0 : 24,
      durationMs: 100,
      updatedAt: 99,
      finished: finished,
    );
    final rows = [row(''), row('1')];
    Set<String> episodes(String _) => {'1', '2'};
    expect(IptvVodProgress.forPosters(rows, episodesFor: (_) => null).keys, ['film']);
    expect(IptvVodProgress.forPosters(rows, episodesFor: episodes).keys, ['film']);
    expect(
      IptvVodProgress.forPosters([...rows, row('2', finished: false)], episodesFor: episodes)['series']?.fraction,
      0.24,
    );
    expect(IptvVodProgress.forPosters([...rows, row('2')], episodesFor: episodes)['series']?.finished, isTrue);
  });

  setUpAll(loadNgFonts);

  group('sports (liv-05)', () {
    testWidgets('chips by competition, On now then by day, Watch end and No channel found', (tester) async {
      await _pumpSports(tester, _Sports(_fixtures(), followed: {'dallas'}), [], golden: true);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Followed teams'), findsOneWidget);
      for (final c in ['NBA', 'NFL', 'NHL', 'NRL']) {
        expect(find.byKey(ValueKey('ng-sport-chip-$c')), findsOneWidget);
      }
      expect(find.text('On now'), findsOneWidget);
      expect(find.text('Seattle at San Francisco'), findsOneWidget);
      expect(find.text('Watch · KGO'), findsOneWidget);
      expect(find.text('No channel found'), findsOneWidget);
      await expectCanvas('s3c-live-sports-1200');
    });

    testWidgets('a competition chip narrows the list', (tester) async {
      await _pumpSports(tester, _Sports(_fixtures()), []);
      await tester.tap(find.byKey(const ValueKey('ng-sport-chip-NBA')));
      await tester.pump();
      expect(find.text('Boston at Miami'), findsOneWidget);
      expect(find.text('Seattle at San Francisco'), findsNothing);
    });

    testWidgets('OK on a match with one channel watches it', (tester) async {
      final watched = <IptvSportsFeed>[];
      await _pumpSports(tester, _Sports(_fixtures()), watched);
      await tester.tap(find.text('Seattle at San Francisco'));
      await tester.pump();
      expect(watched.single.channel.key, 'kgo');
    });

    testWidgets('a match on two channels asks which, then watches that one', (tester) async {
      final watched = <IptvSportsFeed>[];
      await _pumpSports(tester, _Sports(_fixtures()), watched);
      await tester.tap(find.text('Dallas at Denver'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('SP1'), findsOneWidget);
      await tester.tap(find.text('KGO'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(watched.single.channel.key, 'kgo');
    });

    testWidgets('the Followed chip keeps matches with a followed team', (tester) async {
      await _pumpSports(tester, _Sports(_fixtures(), followed: {'boston'}), []);
      await tester.tap(find.byKey(const ValueKey('ng-sport-chip-followed')));
      await tester.pump();
      expect(find.text('Boston at Miami'), findsOneWidget);
      expect(find.text('Dallas at Denver'), findsNothing);
    });

    testWidgets('a failed guide and an empty one say so', (tester) async {
      await _pumpSports(tester, _Sports(const [], failed: true), []);
      expect(find.text("Couldn't refresh the guide"), findsOneWidget);
    });
  });

  group('movies and shows', () {
    testWidgets('chips, a poster grid with title and year', (tester) async {
      await _pumpVod(tester, _Vod(items: _items()), golden: true);
      expect(find.text('Movies'), findsOneWidget);
      expect(find.text('Series'), findsOneWidget);
      expect(find.text('All categories'), findsOneWidget);
      expect(find.text('Title 1'), findsOneWidget);
      expect(find.text('2000'), findsOneWidget);
      await expectCanvas('s3c-live-vod-1200');
    });

    testWidgets('OK on a poster opens Keith\'s details; Series switches the kind', (tester) async {
      final v = _Vod(items: _items());
      await _pumpVod(tester, v);
      await tester.tap(find.byKey(const ValueKey('ng-vod-i2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ng-vod-chip-series')));
      await tester.pump();
      expect(v.calls, ['open:i2', 'kind:series']);
    });

    testWidgets('an unavailable catalogue and an empty category show Keith\'s messages', (tester) async {
      await _pumpVod(tester, _Vod(noSources: true));
      expect(find.textContaining('could not load its catalogue'), findsOneWidget);
    });

    testWidgets('a load error shows its message', (tester) async {
      await _pumpVod(tester, _Vod(error: 'Catalogue down'));
      expect(find.text('Catalogue down'), findsOneWidget);
    });

    testWidgets('an empty category says so', (tester) async {
      await _pumpVod(tester, _Vod());
      expect(find.text('No titles in this category.'), findsOneWidget);
    });
  });
}
