import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/extras/ng_extras_pages.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';

import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// The extras of a title (det-07), the extras settings and a transcript, in the NG kit. Fake titles only.

TvExtrasEntry _entry(String id, String title, String caption, List<String> log, {List<TvExtrasPassage>? passages}) =>
    TvExtrasEntry(
      id: id,
      title: title,
      caption: caption,
      thumbnail: (context, w, h) => ColoredBox(
        color: const Color(0xFF2A3B4C),
        child: SizedBox(width: w, height: h),
      ),
      progress: () async => id == 'a' ? 'Resume · 1:05' : null,
      passages: passages ?? const [],
      menu: const [('hide', 'Hide this extra'), ('transcript', 'Search transcript')],
      onPlay: () => log.add('play $id'),
      onMenu: (v) => log.add('$id $v'),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    UiHooks.tvScreens = ngTvScreens;
  });
  tearDown(() => UiHooks.tvScreens = null);

  Widget themed(Widget child) => Theme(
    data: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
    child: child,
  );

  testWidgets('extras page: groups by kind, cards play, hold opens the menu, search and actions; golden', (
    tester,
  ) async {
    final log = <String>[];
    String? searched;
    await pumpCanvas(
      tester,
      themed(
        Builder(
          builder: (context) => ngExtrasPage(
            context,
            TvExtrasPage(
              title: 'Example Film',
              groups: [
                TvExtrasGroup(
                  label: 'Trailer',
                  entries: [
                    _entry('a', 'Official trailer', 'Online · Trailer · 2:10 · en', log),
                    _entry('b', 'Teaser', 'Online · Trailer · 1:02 · en', log),
                  ],
                ),
                TvExtrasGroup(
                  label: 'Making of',
                  entries: [_entry('c', 'Building the set', 'In your library · Making of · 22:00 · en', log)],
                ),
              ],
              notices: const ['Unwatched titles hide extras unless their spoiler status is verified.'],
              emptyText: 'No verified extras found for this title.',
              loading: false,
              query: '',
              onSearch: (q) => searched = q,
              actions: [
                TvExtrasAction(label: 'Find more', onTap: () => log.add('more')),
                TvExtrasAction(label: 'Add a link', onTap: () => log.add('add')),
                TvExtrasAction(label: 'Extras settings', onTap: () => log.add('settings')),
              ],
            ),
          )!,
        ),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Extras'), findsOneWidget);
    expect(find.text(t.ng.s3c.extras.videos(n: 3)), findsOneWidget);
    expect(find.text('Trailer'), findsOneWidget);
    expect(find.textContaining('Resume · 1:05'), findsOneWidget);
    await expectCanvas('det-07-extras-1200');

    await tester.tap(find.text('Teaser'));
    await tester.tap(find.text('Find more'));
    await tester.tap(find.text('Add a link'));
    await tester.tap(find.text('Extras settings'));
    expect(log, ['play b', 'more', 'add', 'settings']);

    await tester.longPress(find.text('Building the set'));
    await tester.pumpAndSettle();
    expect(find.text('Hide this extra'), findsOneWidget);
    await tester.tap(find.text('Search transcript'));
    await tester.pumpAndSettle();
    expect(log.last, 'c transcript');

    await tester.tap(find.text('Search extras or a topic'));
    await tester.pumpAndSettle();
    expect(searched, isNull, reason: 'the keyboard dialog opened; nothing was asked yet');
  });

  testWidgets('extras page with nothing found says so and keeps its actions', (tester) async {
    await pumpCanvas(
      tester,
      themed(
        Builder(
          builder: (context) => ngExtrasPage(
            context,
            TvExtrasPage(
              title: 'Example Film',
              groups: const [],
              notices: const [],
              emptyText: 'No verified extras found for this title.',
              loading: false,
              query: '',
              onSearch: (_) {},
              actions: [TvExtrasAction(label: 'Extras settings', onTap: () {})],
            ),
          )!,
        ),
      ),
      canvas: tvCanvas,
    );
    expect(find.text('No verified extras found for this title.'), findsOneWidget);
    expect(find.text('Extras settings'), findsOneWidget);
  });

  testWidgets('extras settings: switches, addresses (a token is never drawn), AI choice, actions, Save; golden', (
    tester,
  ) async {
    var ai = 0;
    var saved = 0;
    final switched = <bool>[];
    await pumpCanvas(
      tester,
      themed(
        Builder(
          builder: (context) => ngExtrasSettings(
            context,
            TvExtrasSettings(
              title: 'Extras settings',
              switches: [
                TvExtrasSwitch(label: 'Discover verified online extras', value: false, onChanged: switched.add),
                TvExtrasSwitch(
                  label: 'Show extras that may contain spoilers',
                  caption: 'Unwatched titles hide extras unless their spoiler status is verified.',
                  value: true,
                  onChanged: (_) {},
                ),
              ],
              discovery: [
                TvExtrasField(
                  label: 'Discovery server address',
                  value: 'https://extras.example.org',
                  onChanged: (_) {},
                ),
                TvExtrasField(label: 'Discovery access token', value: 'not-drawn', obscure: true, onChanged: (_) {}),
              ],
              aiLabel: 'AI assistance',
              aiOptions: const ['Off', 'On this device', 'On my server', 'Cloud'],
              aiCurrent: ai,
              aiEnabled: true,
              aiNotices: const ['AI receives your question only when you search.'],
              aiFields: const [],
              onAiChanged: (i) => ai = i,
              actions: [TvExtrasAction(label: 'Clear discovery cache', onTap: () {})],
              error: null,
              saveLabel: 'Save',
              canSave: true,
              onSave: () => saved++,
            ),
          )!,
        ),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    expect(find.text('Discovery server address'), findsOneWidget);
    expect(find.text('not-drawn'), findsNothing, reason: 'a token is never drawn');
    await expectCanvas('det-07-extras-settings-1200');
    await tester.tap(find.text('Discover verified online extras'));
    await tester.pump();
    expect(switched, [true]);
    await tester.tap(find.text('Save'));
    expect(saved, 1);
  });

  testWidgets('transcript: search, the passages start playback, import; golden', (tester) async {
    final log = <String>[];
    await pumpCanvas(
      tester,
      themed(
        Builder(
          builder: (context) => ngExtrasTranscript(
            context,
            TvExtrasTranscript(
              title: 'Search transcript',
              heading: 'Interview: the director',
              query: '',
              busy: false,
              notice: null,
              passages: [
                TvExtrasPassage(time: '0:42', text: 'We built the set by hand.', onTap: () => log.add('0:42')),
                TvExtrasPassage(time: '3:10', text: 'The light was real.', onTap: () => log.add('3:10')),
              ],
              emptyText: null,
              hint: 'Use a transcript you have permission to process.',
              importLabel: 'Import SRT or VTT transcript',
              onSearch: (_) {},
              onImport: () => log.add('import'),
            ),
          )!,
        ),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    await expectCanvas('det-07-extras-transcript-1200');
    await tester.tap(find.text('The light was real.'));
    await tester.tap(find.text('Import SRT or VTT transcript'));
    expect(log, ['3:10', 'import']);
  });
}
