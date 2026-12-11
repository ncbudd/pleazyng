import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/screens/video_player_screen.dart' show liveChannelIndexForNumber;
import 'package:plezy/ng/tv/player/ng_stream_page.dart';
import 'package:plezy/ng/tv/player/ng_subtitle_search.dart';
import 'package:plezy/ng/tv/player/ng_track_dialogs.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_subtitle_style.dart';
import 'package:plezy/services/settings_service.dart';
import '../../test_helpers/prefs.dart';
import 'package:plezy/ng/tv/player/ng_version_quality.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// The player sheets that used to be his: Version and quality, the stream picker wiring, subtitle search and the
/// in-player subtitle style.

late BuildContext _ctx;

Widget _page() => Scaffold(
  backgroundColor: NgTokens.tv.base,
  body: Builder(
    builder: (context) {
      _ctx = context;
      return const SizedBox.expand();
    },
  ),
);

Future<void> _open(WidgetTester tester, {bool golden = false}) =>
    pumpCanvas(tester, _page(), canvas: tvCanvas, golden: golden);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  group('version and quality', () {
    NgVersionQualityConfig config({List<String>? log, bool versions = true, bool qualities = true}) =>
        NgVersionQualityConfig(
          title: 'Version and quality',
          versions: versions
              ? const [
                  NgVersionQualityOption(label: '4K HDR · Remux', selected: true),
                  NgVersionQualityOption(label: '1080p · x265'),
                ]
              : const [],
          qualities: qualities
              ? const [
                  NgVersionQualityOption(label: 'Original', detail: '38.2 GB', selected: true),
                  NgVersionQualityOption(label: '1080p 8 Mbps', detail: '2.7 GB'),
                  NgVersionQualityOption(label: '480p 1.5 Mbps', detail: '0.5 GB', enabled: false),
                ]
              : const [],
          onVersion: (i) => log?.add('version $i'),
          onQuality: (i) => log?.add('quality $i'),
        );

    testWidgets('two columns: the chosen rows are marked, a pick closes and reports', (tester) async {
      final log = <String>[];
      await _open(tester, golden: true);
      unawaited(showNgVersionQualitySheet(_ctx, config: config(log: log)));
      await _settle(tester);
      expect(find.text('Version'), findsOneWidget);
      expect(find.text('Quality'), findsOneWidget);
      expect(find.text('38.2 GB'), findsOneWidget);
      await expectCanvas('ply-version-quality-1200');
      await tester.tap(find.text('1080p · x265'));
      await tester.pumpAndSettle();
      expect(log, ['version 1']);
      expect(find.text('Quality'), findsNothing);
    });

    testWidgets('a disabled preset cannot be picked; quality alone fills one column', (tester) async {
      final log = <String>[];
      await _open(tester);
      unawaited(showNgVersionQualitySheet(_ctx, config: config(log: log, versions: false)));
      await _settle(tester);
      expect(find.text('Version'), findsNothing);
      await tester.tap(find.text('480p 1.5 Mbps'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(log, isEmpty);
      await tester.tap(find.text('1080p 8 Mbps'));
      await tester.pumpAndSettle();
      expect(log, ['quality 1']);
    });

    testWidgets('Back closes without a change', (tester) async {
      final log = <String>[];
      await _open(tester);
      unawaited(showNgVersionQualitySheet(_ctx, config: config(log: log)));
      await _settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Version and quality'), findsNothing);
      expect(log, isEmpty);
    });
  });

  group('stream picker', () {
    TvStreamPickerRequest request({
      List<String>? log,
      bool loading = false,
      bool failed = false,
      List<TvStreamRow>? rows,
      bool partial = false,
    }) => TvStreamPickerRequest(
      title: 'Choose a stream',
      heading: 'Avatar',
      rows:
          rows ??
          [
            TvStreamRow(
              id: 'a',
              label: '4K · Dolby Vision',
              addonName: 'Real-Debrid',
              description: 'Dolby Atmos 7.1\n48 GB',
              activate: () => log?.add('play a'),
              actions: [
                TvStreamAction(label: 'Play on this device', onPressed: () => log?.add('native a')),
                TvStreamAction(label: 'Choose a subtitle', onPressed: () => log?.add('subtitle a')),
              ],
              notes: const ['3 subtitle tracks'],
            ),
            TvStreamRow(
              id: 'b',
              label: 'Avatar 2009 1080p WEB-DL DDP5.1',
              addonName: 'TorBox',
              description: '9.8 GB',
              ready: false,
              notes: const ['Preparing through your debrid service…'],
              activate: () => log?.add('play b'),
            ),
            TvStreamRow(
              id: 'c',
              label: 'Avatar.mkv',
              addonName: 'Cloud files',
              cloud: true,
              activate: () => log?.add('play cloud'),
            ),
          ],
      loading: loading,
      failed: failed,
      partial: partial,
      stateActions: [
        TvStreamAction(label: 'Retry', onPressed: () => log?.add('retry')),
        TvStreamAction(label: 'Manage streaming services', onPressed: () => log?.add('manage')),
      ],
    );

    testWidgets('rows read their resolution, sound and size out of the add-on text; OK does his action', (
      tester,
    ) async {
      final log = <String>[];
      await pumpCanvas(
        tester,
        NgStreamPage(request: request(log: log)),
        canvas: tvCanvas,
        golden: true,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Avatar'), findsOneWidget);
      expect(find.text('4K · Dolby Vision'), findsOneWidget);
      expect(find.text('1080p · Avatar 2009 1080p WEB-DL DDP5.1'), findsOneWidget);
      expect(find.textContaining('Atmos 7.1 · 48 GB · Real-Debrid · 3 subtitle tracks · Ready'), findsOneWidget);
      expect(
        find.textContaining('DDP5.1 · 9.8 GB · TorBox · Preparing through your debrid service… · Not ready'),
        findsOneWidget,
      );
      await expectCanvas('ply-06-stream-page-1200');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(log, ['play a']);
    });

    testWidgets('Right lists the row\'s other actions and runs the chosen one', (tester) async {
      final log = <String>[];
      await pumpCanvas(
        tester,
        NgStreamPage(request: request(log: log)),
        canvas: tvCanvas,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Play on this device'), findsOneWidget);
      expect(find.text('Choose a subtitle'), findsOneWidget);
      await tester.tap(find.text('Choose a subtitle'));
      await tester.pumpAndSettle();
      expect(log, ['subtitle a']);
    });

    testWidgets('failed list shows his buttons; each runs his method', (tester) async {
      final log = <String>[];
      await pumpCanvas(
        tester,
        NgStreamPage(
          request: request(log: log, failed: true, rows: const []),
        ),
        canvas: tvCanvas,
        golden: true,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text("Couldn't check the connected add-ons."), findsOneWidget);
      await expectCanvas('ply-06-stream-failed-1200');
      await tester.tap(find.text('Manage streaming services'));
      await tester.pump();
      expect(log, ['manage']);
    });

    testWidgets('empty list says so and keeps the buttons', (tester) async {
      await pumpCanvas(
        tester,
        NgStreamPage(request: request(rows: const [], partial: true)),
        canvas: tvCanvas,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('No streams were found for this title.'), findsOneWidget);
      expect(find.text("Some add-ons couldn't be reached."), findsOneWidget);
    });
  });

  group('subtitle search', () {
    Widget host(TvSubtitleSearchRequest r) => ColoredBox(
      color: const Color(0xFF111010),
      child: Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: 700,
          height: 560,
          child: ColoredBox(
            color: const Color(0xFF1A1816),
            child: NgSubtitleSearchBody(request: r),
          ),
        ),
      ),
    );

    TvSubtitleSearchRequest request({
      List<String>? log,
      bool searching = false,
      String? error,
      List<TvSubtitleResult>? results,
      int hidden = 0,
      TvLanguageList? languages,
    }) => TvSubtitleSearchRequest(
      title: 'Search Subtitles',
      languageName: 'English',
      query: '',
      queryHint: 'Avatar',
      searching: searching,
      error: error,
      hiddenCount: hidden,
      onToggleHidden: hidden > 0 ? () => log?.add('toggle hidden') : null,
      onLanguage: () => log?.add('language'),
      onQuery: (v) => log?.add('query $v'),
      onBack: () => log?.add('back'),
      languages: languages,
      results:
          results ??
          [
            TvSubtitleResult(
              id: 'a',
              title: 'Avatar.2009.1080p',
              detail: 'English · Format SRT · Provider Example',
              perfect: true,
              score: 98,
              onDownload: () => log?.add('download a'),
              onToggleRejected: () => log?.add('hide a'),
            ),
            TvSubtitleResult(
              id: 'b',
              title: 'Avatar 2009 HI',
              detail: 'English · Hearing impaired · Format SRT',
              score: 70,
              onDownload: () => log?.add('download b'),
            ),
          ],
    );

    testWidgets('matches list with score; OK downloads, Menu hides', (tester) async {
      final log = <String>[];
      await pumpCanvas(tester, host(request(log: log)), canvas: tvCanvas, golden: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Avatar.2009.1080p'), findsOneWidget);
      expect(find.text('98'), findsOneWidget);
      await expectCanvas('dlg-13-subtitle-search-1200');
      await tester.tap(find.text('Avatar 2009 HI'));
      await tester.pump();
      expect(log, ['download b']);
    });

    testWidgets('language pill and the empty state with a hidden toggle', (tester) async {
      final log = <String>[];
      await pumpCanvas(
        tester,
        host(request(log: log, results: const [], hidden: 2)),
        canvas: tvCanvas,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('All matching subtitle revisions are hidden.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ng-subsearch-language')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ng-subsearch-show-hidden')));
      await tester.pump();
      expect(log, ['language', 'toggle hidden']);
    });

    testWidgets('the language list picks and goes back', (tester) async {
      final log = <String>[];
      final langs = TvLanguageList(
        all: const [(code: 'en', name: 'English'), (code: 'es', name: 'Spanish')],
        currentCode: 'en',
        onSelected: (c, n) => log.add('lang $c'),
      );
      await pumpCanvas(
        tester,
        host(request(log: log, languages: langs)),
        canvas: tvCanvas,
        golden: true,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await expectCanvas('dlg-13-subtitle-language-1200');
      await tester.tap(find.text('Spanish'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ng-subsearch-lang-back')));
      await tester.pump();
      expect(log, ['lang es', 'back']);
    });
  });

  group('subtitle style sheet', () {
    setUp(() async {
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      await SettingsService.getInstance();
    });
    tearDown(SettingsService.resetForTesting);

    Widget host(TvSubtitleStyleRequest r) => ColoredBox(
      color: const Color(0xFF111010),
      child: Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: 700,
          height: 640,
          child: ColoredBox(
            color: const Color(0xFF1A1816),
            child: NgSubtitleStyleBody(request: r),
          ),
        ),
      ),
    );

    testWidgets('rows and the live preview; a changed setting is applied by his method', (tester) async {
      var applied = 0;
      var resets = 0;
      await pumpCanvas(
        tester,
        host(
          TvSubtitleStyleRequest(
            title: 'Subtitle styling',
            onChanged: () async => applied++,
            onReset: () async => resets++,
          ),
        ),
        canvas: tvCanvas,
        golden: true,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Subtitle styling'), findsOneWidget);
      await expectCanvas('dlg-05-subtitle-style-1200');
      await SettingsService.instance.write(SettingsService.subtitleBold, true);
      await tester.pump();
      expect(applied, 1);
      await tester.tap(find.byKey(const ValueKey('ng-substyle-reset')));
      await tester.pump();
      expect(resets, 1);
    });
  });

  group('track footer dialogs', () {
    testWidgets('lead-in steps by 50 within its limits and OK returns it', (tester) async {
      int? result = -1;
      await pumpCanvas(
        tester,
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async => result = await ngValueStep(
                context,
                const TvValueStepRequest(title: 'Lead-in', initial: 100, min: 0, max: 150, step: 50, unit: 'ms'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        canvas: tvCanvas,
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(result, 150);
    });

    testWidgets('attach asks the language, checks it with his rule and returns the choices', (tester) async {
      TvSubtitleAttachResult? result;
      await pumpCanvas(
        tester,
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async => result = await ngSubtitleAttach(
                context,
                TvSubtitleAttachRequest(
                  title: 'Attach subtitle',
                  fileName: 'Show.en.srt',
                  language: 'xx1',
                  forced: false,
                  hearingImpaired: true,
                  languageLabel: 'Language code',
                  languageHint: 'ISO',
                  forcedLabel: 'Forced',
                  hearingImpairedLabel: 'SDH',
                  uploadLabel: 'Upload',
                  invalidLanguage: 'Enter a valid code.',
                  normalizeLanguage: (t) => t.length == 2 ? t : null,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        canvas: tvCanvas,
        golden: true,
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ng-attach-upload')));
      await tester.pump();
      expect(find.text('Enter a valid code.'), findsOneWidget);
      expect(result, isNull);
      await expectCanvas('dlg-track-attach-1200');
    });

    testWidgets('audio tools call his methods and show his state', (tester) async {
      final model = _AudioModel();
      await pumpCanvas(
        tester,
        Center(child: NgAudioAttachCard(model: model)),
        canvas: tvCanvas,
        golden: true,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Commentary.mka'), findsOneWidget);
      expect(find.text('0 ms'), findsOneWidget);
      await expectCanvas('dlg-track-audio-1200');
      await tester.tap(find.byKey(const ValueKey('ng-audio-delay-more')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ng-audio-mix')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ng-audio-clear')));
      await tester.pump();
      expect(model.log, ['delay 100', 'pick mix', 'clear']);
      expect(find.text('100 ms'), findsOneWidget);
    });
  });

  group('live channel entry', () {
    test('digits find the channel by number, leading zeros ignored', () {
      final channels = [
        LiveTvChannel(key: 'a', number: '2'),
        LiveTvChannel(key: 'b', number: '12'),
        LiveTvChannel(key: 'c'),
        LiveTvChannel(key: 'd', number: '104.1'),
      ];
      expect(liveChannelIndexForNumber(channels, '12'), 1);
      expect(liveChannelIndexForNumber(channels, '012'), 1);
      expect(liveChannelIndexForNumber(channels, '2'), 0);
      expect(liveChannelIndexForNumber(channels, '104'), -1);
      expect(liveChannelIndexForNumber(channels, '99'), -1);
    });

    testWidgets('the pill reads Channel 12_', (tester) async {
      await pumpCanvas(
        tester,
        Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Builder(builder: (c) => ngChannelEntryPill(c, '12')!),
          ),
        ),
        canvas: tvCanvas,
        golden: true,
      );
      expect(find.text('Channel 12_'), findsOneWidget);
      await expectCanvas('ply-channel-entry-1200');
    });
  });
}

class _AudioModel extends ChangeNotifier implements TvAudioAttachModel {
  final log = <String>[];
  @override
  String get title => 'Add audio file';
  @override
  String? get label => 'Commentary.mka';
  @override
  bool get hasAudio => true;
  @override
  bool get mix => true;
  @override
  double get movieGain => 0.8;
  @override
  double get voiceGain => 1;
  @override
  int delayMs = 0;
  @override
  bool get busy => false;
  @override
  String? get error => null;
  @override
  void pick({required bool mix}) => log.add(mix ? 'pick mix' : 'pick replace');
  @override
  void setMovieGain(double value) {}
  @override
  void setVoiceGain(double value) {}
  @override
  void commitGain() {}
  @override
  void nudgeDelay(int deltaMs) {
    delayMs += deltaMs;
    log.add('delay $deltaMs');
    notifyListeners();
  }

  @override
  void clear() => log.add('clear');
}
