import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';

import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// Pages with no board, built from the settings kit: the tracker library filter and connecting Seerr.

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
    child: ColoredBox(color: const Color(0xFF14110F), child: child),
  );

  testWidgets('library filter: hint, mode choice, a switch per library grouped by server; golden', (tester) async {
    final changed = <String>[];
    var mode = 0;
    await pumpCanvas(
      tester,
      themed(
        Builder(
          builder: (context) => ngTrackerLibraryFilter(
            context,
            TvLibraryFilter(
              title: 'Library filter',
              hint: 'Everything syncs except the libraries you switch on.',
              modeLabel: 'Mode',
              modeOptions: const ['Block list', 'Allow list'],
              modeCurrent: mode,
              onMode: (i) => mode = i,
              groups: [
                TvLibraryFilterGroup(
                  title: 'Home server',
                  items: [
                    TvLibraryFilterItem(label: 'Movies', value: true, onChanged: (v) => changed.add('Movies $v')),
                    TvLibraryFilterItem(label: 'Shows', value: false, onChanged: (v) => changed.add('Shows $v')),
                  ],
                ),
                const TvLibraryFilterGroup(title: 'Guest server', items: []),
              ],
              librariesLabel: 'Libraries',
              emptyText: 'No libraries',
            ),
          )!,
        ),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    expect(find.text('Home server'), findsOneWidget);
    await expectCanvas('set-22-library-filter-1200');
    await tester.tap(find.text('Shows'));
    await tester.pump();
    expect(changed, ['Shows true']);
    await tester.tap(find.text('Mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow list'));
    await tester.pumpAndSettle();
    expect(mode, 1);
  });

  testWidgets('Seerr connect: the address step, then sign in; a password is never drawn; golden', (tester) async {
    final log = <String>[];
    await pumpCanvas(
      tester,
      themed(
        Builder(
          builder: (context) => ngSeerrConnect(
            context,
            TvSeerrConnect(
              title: 'Connect Seerr',
              busy: false,
              error: 'Could not reach the server.',
              serverLine: 'https://requests.example.org',
              quickConnect: null,
              rows: [
                TvSeerrAction(
                  label: 'Home requests',
                  caption: 'https://requests.example.org',
                  value: 'Change',
                  onTap: () => log.add('change'),
                ),
                TvSeerrField(label: 'Username', value: 'example-user', onChanged: (v) => log.add('user $v')),
                TvSeerrField(label: 'Password', value: 'hunter2-not-drawn', obscure: true, onChanged: (_) {}),
                TvSeerrAction(label: 'Sign in', primary: true, onTap: () => log.add('sign in')),
                TvSeerrAction(label: 'Use Quick Connect', onTap: () => log.add('qc')),
              ],
            ),
          )!,
        ),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    expect(find.text('hunter2-not-drawn'), findsNothing);
    expect(find.text('Could not reach the server.'), findsOneWidget);
    await expectCanvas('set-21-seerr-connect-1200');
    await tester.tap(find.text('Sign in'));
    await tester.tap(find.text('Use Quick Connect'));
    await tester.tap(find.text('Home requests'));
    expect(log, ['sign in', 'qc', 'change']);
  });

  testWidgets('Seerr connect: a Quick Connect code shows its boxes, Cancel and Get a new code', (tester) async {
    final log = <String>[];
    await pumpCanvas(
      tester,
      themed(
        Builder(
          builder: (context) => ngSeerrConnect(
            context,
            TvSeerrConnect(
              title: 'Connect Seerr',
              busy: false,
              error: null,
              serverLine: 'https://requests.example.org',
              rows: const [],
              quickConnect: TvSeerrQuickConnect(
                code: '482913',
                onCancel: () => log.add('cancel'),
                onNewCode: () => log.add('new'),
              ),
            ),
          )!,
        ),
      ),
      canvas: tvCanvas,
    );
    expect(find.text(t.auth.quickConnectInstructions), findsOneWidget);
    await tester.tap(find.text(t.ng.s3.onb.newCode));
    await tester.tap(find.text(t.common.cancel));
    expect(log, ['new', 'cancel']);
  });
}
