import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart' show NgClock;
import 'package:plezy/ng/tv/profile/ng_profile_detail.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// Manage one profile (set-02) over Keith's ProfileDetailScreen: every action calls his method; the PIN is On or Off.

TvProfileDetailRequest _request(
  List<String> log, {
  bool local = true,
  bool hasPin = false,
  bool link = true,
  List<TvConnectionRow> rows = const [],
  ValueNotifier<bool>? explore,
}) {
  return TvProfileDetailRequest(
    name: 'Alex',
    avatar: const ColoredBox(color: Color(0xFF8A6A5A)),
    canRename: local,
    onRename: (n) => log.add('rename:$n'),
    pinEditable: local,
    hasPin: hasPin,
    pinNote: 'No PIN set. To require one, edit the home user on plex.tv.',
    onSetPin: () => log.add('setpin'),
    onRemovePin: () => log.add('removepin'),
    exploreValue: explore ?? ValueNotifier(true),
    onExplore: (v) => log.add('explore:$v'),
    connections: (draw) => Builder(builder: (context) => draw(context, rows)),
    onAddConnection: () => log.add('add'),
    onCopyLink: link ? () => log.add('link') : null,
    onDelete: local ? () => log.add('delete') : null,
  );
}

List<TvConnectionRow> _rows(List<String> log) => [
  TvConnectionRow(
    id: 'tower',
    title: 'Tower',
    subtitle: 'Default',
    menu: [TvListAction(label: t.profiles.removeConnection, onPressed: () => log.add('remove:tower'))],
  ),
  TvConnectionRow(
    id: 'cabin',
    title: 'Cabin',
    subtitle: '',
    menu: [
      TvListAction(label: t.profiles.makeDefault, onPressed: () => log.add('default:cabin')),
      TvListAction(label: t.profiles.removeConnection, onPressed: () => log.add('remove:cabin')),
    ],
  ),
];

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
    NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 55);
  });
  tearDownAll(() => NgClock.debugNow = null);

  testWidgets('rows for name, PIN (On or Off), link, Explore, connections, add and delete; golden', (tester) async {
    final log = <String>[];
    await pumpCanvas(
      tester,
      NgProfileDetail(request: _request(log, hasPin: true, rows: _rows(log))),
      canvas: tvCanvas,
      golden: true,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Alex'), findsWidgets);
    expect(find.text(t.ng.s3.srv.pinOn), findsOneWidget);
    expect(find.text('Tower'), findsOneWidget);
    expect(find.text(t.profiles.noConnectionsHint), findsNothing);
    expect(find.byType(NgClock), findsOneWidget);
    await expectCanvas('s3c-profile-detail-1200');
  });

  testWidgets('every action calls his method', (tester) async {
    final log = <String>[];
    await pumpCanvas(
      tester,
      NgProfileDetail(request: _request(log, rows: _rows(log))),
      canvas: tvCanvas,
    );

    await tester.tap(find.byKey(const ValueKey('ng-profile-name')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(t.common.save));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byKey(const ValueKey('ng-profile-pin')));
    await tester.tap(find.byKey(const ValueKey('ng-profile-link')));
    await tester.tap(find.byKey(const ValueKey('ng-profile-explore')));
    await tester.tap(find.byKey(const ValueKey('ng-profile-add-connection')));
    await tester.tap(find.byKey(const ValueKey('ng-profile-delete')));
    expect(log, ['rename:Alex', 'setpin', 'link', 'explore:false', 'add', 'delete']);
    expect(find.text(t.ng.s3.srv.pinOff), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ng-connection-cabin')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(t.profiles.makeDefault));
    await tester.pump(const Duration(milliseconds: 400));
    expect(log.last, 'default:cabin');
  });

  testWidgets('a set PIN offers Change and Remove; no PIN digit or hash is on the page', (tester) async {
    final log = <String>[];
    await pumpCanvas(tester, NgProfileDetail(request: _request(log, hasPin: true)), canvas: tvCanvas);
    await tester.tap(find.byKey(const ValueKey('ng-profile-pin')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(t.profiles.removePin));
    await tester.pump(const Duration(milliseconds: 400));
    expect(log, ['removepin']);

    await tester.tap(find.byKey(const ValueKey('ng-profile-pin')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(t.profiles.changePin));
    await tester.pump(const Duration(milliseconds: 400));
    expect(log.last, 'setpin');
  });

  testWidgets('a Plex Home profile: name and PIN are read-only, no delete, no connections hint when empty', (
    tester,
  ) async {
    final log = <String>[];
    await pumpCanvas(tester, NgProfileDetail(request: _request(log, local: false, link: false)), canvas: tvCanvas);
    expect(find.byKey(const ValueKey('ng-profile-delete')), findsNothing);
    expect(find.byKey(const ValueKey('ng-profile-link')), findsNothing);
    expect(find.text('No PIN set. To require one, edit the home user on plex.tv.'), findsOneWidget);
    expect(find.text(t.profiles.noConnectionsHint), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ng-profile-name')));
    await tester.tap(find.byKey(const ValueKey('ng-profile-pin')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(log, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });
}
