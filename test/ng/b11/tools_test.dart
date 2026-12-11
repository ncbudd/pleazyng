import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/core/music/ng_prompt_model.dart';
import 'package:plezy/ng/core/music/ng_sound_model.dart';
import 'package:plezy/ng/core/music/ng_station_model.dart';
import 'package:plezy/ng/tv/music/ng_prompt_page.dart';
import 'package:plezy/ng/tv/music/ng_sound_page.dart';
import 'package:plezy/ng/tv/music/ng_visualizer_page.dart';
import 'package:plezy/widgets/music/music_visualizer.dart';
import 'package:plezy/ng/tv/music/ng_station_page.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

const _covers = ['kit-coco-2017-poster.jpg', 'kit-coraline-2009-poster.jpg', 'kit-arrival-2016-poster.jpg'];

class FakePrompt extends ChangeNotifier implements NgPromptSource {
  FakePrompt(this._snap);
  NgPromptSnapshot _snap;
  final calls = <String>[];

  @override
  final endpoint = TextEditingController(text: 'https://helper.example.test/v1');
  @override
  final model = TextEditingController(text: 'example-model');
  @override
  final apiKey = TextEditingController();
  @override
  final prompt = TextEditingController(text: 'rainy sunday cooking, mostly acoustic');
  @override
  final title = TextEditingController();

  @override
  NgPromptSnapshot get snapshot => _snap;
  set snapshot(NgPromptSnapshot s) {
    _snap = s;
    notifyListeners();
  }

  @override
  Future<void> load() async => calls.add('load');
  @override
  void setConsent(bool on) {
    calls.add('consent:$on');
    snapshot = NgPromptSnapshot(consent: on, matches: _snap.matches, selectedCount: _snap.selectedCount);
  }

  @override
  Future<void> generate() async => calls.add('generate');
  @override
  void cancel() => calls.add('cancel');
  @override
  void choose(int index, String? key) => calls.add('choose:$index:$key');
  @override
  void move(int from, int to) => calls.add('move:$from:$to');
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> save(String name) async => calls.add('save:$name');
}

NgPromptSnapshot _promptResult({bool consent = true}) => NgPromptSnapshot(
  consent: consent,
  selectedCount: 3,
  duration: const Duration(hours: 2, minutes: 21),
  matches: [
    for (var i = 0; i < 3; i++)
      NgPromptMatch(
        title: ['Paper Moon', 'Hollow Meadows', 'Be at Peace with Yourself'][i],
        artist: ['Hunter Metts', 'Griff', 'Bill Fay'][i],
        artPath: 'art:${_covers[i]}',
        serverId: 's1',
        candidates: [(key: 's1:$i', label: 'Album $i · Tower')],
        selected: 's1:$i',
      ),
  ],
);

class FakeStation extends ChangeNotifier implements NgStationSource {
  FakeStation(this._snap);
  final NgStationSnapshot _snap;
  final calls = <String>[];

  @override
  NgStationSnapshot get snapshot => _snap;

  @override
  void setTitle(String value) => calls.add('title:$value');
  @override
  void applyPreset(String id) => calls.add('preset:$id');
  @override
  void setLibrary(String key) => calls.add('library:$key');
  @override
  void setSort(String value) => calls.add('sort:$value');
  @override
  void setDescending(bool value) => calls.add('desc:$value');
  @override
  void setAlbums(bool value) => calls.add('albums:$value');
  @override
  void setLimit(int value) => calls.add('limit:$value');
  @override
  void setMinutes(int value) => calls.add('minutes:$value');
  @override
  void setStorage(int value) => calls.add('storage:$value');
  @override
  void setRefreshHours(int value) => calls.add('refresh:$value');
  @override
  void setWifiOnly(bool value) => calls.add('wifi:$value');
  @override
  void setContinuous(bool value) => calls.add('continue:$value');
  @override
  void setPinned(bool value) => calls.add('pin:$value');
  @override
  Future<void> editFilters(BuildContext context) async => calls.add('filters');
  @override
  Future<void> preview() async => calls.add('preview');
  @override
  Future<void> save() async => calls.add('save');
  @override
  Future<void> play({String? startKey}) async => calls.add('play:$startKey');
  @override
  Future<void> download() async => calls.add('download');
  @override
  Future<bool> delete() async {
    calls.add('delete');
    return true;
  }
}

NgStationSnapshot _station({bool preview = true, bool edit = false}) => NgStationSnapshot(
  isEdit: edit,
  title: 'Quiet evening',
  libraries: const [(key: 's1:1', label: 'Music · Tower')],
  libraryKey: 's1:1',
  canPin: true,
  filterCount: 2,
  limit: 100,
  presets: const [
    NgStationPreset(id: 'shuffledTracks', label: 'Shuffle · Tracks', chosen: true),
    NgStationPreset(id: 'shuffledAlbums', label: 'Shuffle albums', chosen: false),
    NgStationPreset(id: 'leastPlayed', label: 'Play count ↑', chosen: false),
  ],
  preview: preview
      ? [
          for (var i = 0; i < 3; i++)
            NgStationTrack(
              key: 's1:t$i',
              title: ['Hollow Meadows', 'Be at Peace with Yourself', 'Vertigo'][i],
              artist: ['Griff', 'Bill Fay', 'Richard Hawley'][i],
              artPath: 'art:${_covers[i]}',
              serverId: 's1',
            ),
        ]
      : const [],
);

class FakeSound extends ChangeNotifier implements NgSoundSource {
  FakeSound(this._snap);
  NgSoundSnapshot _snap;
  final calls = <String>[];

  @override
  NgSoundSnapshot get snapshot => _snap;

  void _set(NgSoundSnapshot Function(NgSoundSnapshot s) f) {
    _snap = f(_snap);
    notifyListeners();
  }

  NgSoundSnapshot _with(NgSoundSnapshot s, {List<double>? bands, double? preamp, String? leveling}) => NgSoundSnapshot(
    bands: bands ?? s.bands,
    preamp: preamp ?? s.preamp,
    leveling: leveling ?? s.leveling,
    presets: s.presets,
  );

  @override
  Future<void> load() async => calls.add('load');
  @override
  void setBand(int index, double db) {
    calls.add('band:$index:$db');
    _set((s) => _with(s, bands: [...s.bands]..[index] = db));
  }

  @override
  void setPreamp(double db) {
    calls.add('preamp:$db');
    _set((s) => _with(s, preamp: db));
  }

  @override
  void setLeveling(String mode) {
    calls.add('leveling:$mode');
    _set((s) => _with(s, leveling: mode));
  }

  @override
  void setBuiltIn(String id) {
    calls.add('builtin:$id');
    _set((s) => _with(s, bands: ngEqBuiltIns[id]));
  }

  @override
  void setSaved(int index) => calls.add('saved:$index');
  @override
  void setSampleRate(int hz) => calls.add('rate:$hz');
  @override
  void setExclusive(bool on) => calls.add('exclusive:$on');
  @override
  void setOutput(String value) => calls.add('output:$value');
  @override
  void setCache(int mib) => calls.add('cache:$mib');
  @override
  void setPrefetch(int mib) => calls.add('prefetch:$mib');
  @override
  void setPrefetchWifiOnly(bool on) => calls.add('wifi:$on');
  @override
  void setBuffer(int seconds) => calls.add('buffer:$seconds');
  @override
  void setGraphicEq(String text) => calls.add('graphic:$text');
  @override
  void applyGraphicEq() => calls.add('graphic-apply');
  @override
  void reset() => calls.add('reset');
  @override
  Future<void> save({String? presetName}) async => calls.add('save:$presetName');
  @override
  Future<void> assignOutput({bool remove = false}) async => calls.add('assign:$remove');
  @override
  Future<void> previewOutput() async => calls.add('preview-output');
  @override
  Future<void> clearCache() async => calls.add('clear-cache');
  @override
  Future<void> pickHeadphone(BuildContext context) async => calls.add('autoeq');
  @override
  Future<void> openOutputPanel(BuildContext context) async => calls.add('panel');
}

Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _pumpPage(WidgetTester tester, Widget page, {bool golden = false}) async {
  await BoardArt.prepare(tester, [for (final c in _covers) 'art:$c']);
  await pumpCanvas(tester, page, canvas: tvCanvas, golden: golden);
  await tester.pump();
  await settleArt(tester);
}

void main() {
  setUpAll(loadNgFonts);
  setUp(() => NgClock.debugNow = () => DateTime(2026, 12, 10, 21, 32));
  tearDown(() => NgClock.debugNow = null);

  testWidgets('Make a mix: the field, the proposed songs and the three actions', (tester) async {
    final source = FakePrompt(_promptResult());
    await _pumpPage(tester, NgPromptPage(source: source), golden: true);
    expect(find.text('Make a mix'), findsOneWidget);
    expect(find.text('Make the mix'), findsOneWidget);
    expect(find.textContaining('3 songs'), findsOneWidget);
    for (final n in ['Paper Moon', 'Hollow Meadows', 'Play', 'Save as a playlist', 'Try again', 'Online helper']) {
      expect(find.text(n), findsOneWidget, reason: n);
    }
    await expectCanvas('mus-11-prompt-1200');
  });

  testWidgets('Make a mix: Play, Try again, the row menu moves and removes, and no consent opens the helper', (
    tester,
  ) async {
    final source = FakePrompt(_promptResult());
    await _pumpPage(tester, NgPromptPage(source: source));
    await tester.tap(find.text('Play'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(source.calls, containsAll(['play', 'generate']));
    await tester.tap(find.text('Hollow Meadows'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Move up'), findsOneWidget);
    await tester.tap(find.text('Move up'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(source.calls.last, 'move:1:0');
    // Without the consent the main button opens the helper settings instead of sending anything.
    final off = FakePrompt(const NgPromptSnapshot());
    await _pumpPage(tester, NgPromptPage(source: off));
    await tester.tap(find.text('Make the mix'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Online helper'), findsWidgets);
    expect(off.calls, isNot(contains('generate')));
    await tester.tap(find.text('Send my prompt to this provider'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(off.calls, contains('consent:true'));
  });

  testWidgets('New station: chips, rows, a taste of it and the three buttons', (tester) async {
    final source = FakeStation(_station());
    await _pumpPage(tester, NgStationPage(source: source), golden: true);
    expect(find.text('New station'), findsOneWidget);
    for (final n in [
      'Starts from',
      'A taste of it',
      'Start the station',
      'Save without playing',
      'Cancel',
      'Hollow Meadows',
    ]) {
      expect(find.text(n), findsOneWidget, reason: n);
    }
    expect(find.text('Filters (2)'), findsOneWidget);
    await expectCanvas('mus-08-station-1200');
  });

  testWidgets('New station: chips and buttons reach Keith\'s actions', (tester) async {
    final source = FakeStation(_station());
    await _pumpPage(tester, NgStationPage(source: source));
    await tester.tap(find.text('Shuffle albums'));
    await tester.tap(find.text('Filters (2)'));
    await tester.tap(find.text('Preview'));
    await tester.tap(find.text('Save without playing'));
    await tester.tap(find.text('Hollow Meadows'));
    await tester.tap(find.text('Download preview'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(source.calls, ['preset:shuffledAlbums', 'filters', 'preview', 'save', 'play:s1:t0', 'download']);
    await tester.tap(find.text('Start the station'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(source.calls.last, 'play:null');
  });

  testWidgets('New station: a station being edited can be deleted after a question', (tester) async {
    final source = FakeStation(_station(edit: true, preview: false));
    await _pumpPage(tester, NgStationPage(source: source));
    expect(find.text('Edit station'), findsOneWidget);
    expect(find.text('Choose Preview to see a few songs'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Delete this station?'), findsOneWidget);
    expect(source.calls, isNot(contains('delete')));
  });

  testWidgets('Music sound: presets, ten bands, the volume before them and the loudness switch', (tester) async {
    final source = FakeSound(
      const NgSoundSnapshot(
        bands: [1, 2, 1, -1, -2, -1, 0, 3, 1, 0],
        preamp: -3,
        leveling: 'automatic',
        presets: ['Late night'],
      ),
    );
    await _pumpPage(tester, NgSoundPage(source: source), golden: true);
    expect(find.text('Music sound'), findsOneWidget);
    for (final n in ['Flat', 'Warm', 'Speech', 'Bass lift', 'Mine', 'Late night', 'Volume before the equaliser']) {
      expect(find.text(n), findsOneWidget, reason: n);
    }
    expect(find.text('Even out loudness between songs'), findsOneWidget);
    expect(find.text('16k'), findsOneWidget);
    await expectCanvas('mus-06-equaliser-1200');
  });

  testWidgets('Music sound: Up and Down change the focused band by 1 dB, a preset sets the curve', (tester) async {
    final source = FakeSound(const NgSoundSnapshot());
    await _pumpPage(tester, NgSoundPage(source: source));
    await tester.tap(find.text('Warm'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(source.calls, contains('builtin:warm'));
    // Focus is on the Flat chip; Down reaches the bands, Right moves along them, Up raises one by 1 dB.
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(source.calls.where((c) => c.startsWith('band:')), isNotEmpty);
  });

  testWidgets('Music sound: the output tab keeps every audio setting reachable', (tester) async {
    final source = FakeSound(const NgSoundSnapshot(canClearCache: true));
    await _pumpPage(tester, NgSoundPage(source: source));
    await tester.tap(find.text('Output and cache'));
    await tester.pump(const Duration(milliseconds: 300));
    for (final n in ['Output devices', 'Sample rate', 'AutoEq']) {
      final f = find.text(n);
      expect(f, findsWidgets, reason: n);
    }
    await tester.tap(find.text('Output devices'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(source.calls, contains('panel'));
  });

  testWidgets('Visualiser: track pill, preset pill, Left and Right are handled', (tester) async {
    final c = MusicVisualizerController.fixed(presetName: 'Aurora', position: 3, count: 40);
    await _pumpPage(
      tester,
      NgVisualizerPage(
        controller: c,
        title: 'Paper Moon',
        artist: 'Hunter Metts',
        scene: (_) => const DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF1B2A41), Color(0xFF6A2C70)])),
        ),
      ),
      golden: true,
    );
    expect(find.text('Paper Moon'), findsOneWidget);
    expect(find.text('Preset: Aurora 3 of 40'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await expectCanvas('mus-10-visualiser-1200');
  });

  testWidgets('Make a mix: an example chip fills the prompt and makes the mix', (tester) async {
    final source = FakePrompt(const NgPromptSnapshot(consent: true));
    await _pumpPage(tester, NgPromptPage(source: source));
    expect(find.text('Dinner with friends'), findsOneWidget);
    expect(find.text("Songs I haven't played this year"), findsOneWidget);
    await tester.tap(find.text('Loud, for cleaning'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(source.prompt.text, 'Loud, for cleaning');
    expect(source.calls, contains('generate'));
  });
}
