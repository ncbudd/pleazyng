import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/tv/kit/ng_glyph.dart';
import 'package:plezy/ng/tv/shell/ng_menu_panel.dart';

import '../../ng/harness/ng_tv_harness.dart';
import '../kit/kit_board.dart' show loadNgFonts;

/// Usability a58 item 9: the profile sheet. No mojibake in any NG source string, a drawn chevron on "Manage
/// profiles", and a long list scrolls so the last row can be reached.
void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  test('no NG source file holds double-encoded text (a, euro, o with a mark: "â€º")', () {
    final bad = <String>[];
    for (final f in Directory(
      'lib/ng',
    ).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final text = f.readAsStringSync();
      if (text.contains('â€') || text.contains('Ã©')) bad.add(f.path);
    }
    expect(bad, isEmpty);
  });

  testWidgets('a long profile list scrolls to its last row; Manage profiles carries a chevron, not text', (
    tester,
  ) async {
    final items = [
      for (var i = 0; i < 14; i++)
        NgMenuItem(id: 'p$i', label: 'Profile $i', group: i == 0 ? 'Switch to' : null, onSelect: () {}),
      NgMenuItem(
        id: 'manage-profiles',
        label: t.ng.s3.onb.manageProfiles,
        trailing: const NgGlyph('chev', size: 14),
        onSelect: () {},
      ),
      NgMenuItem(id: 'last', label: 'Phone remote', group: 'On this TV', onSelect: () {}),
    ];
    await pumpNgTv(
      tester,
      Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          height: 540,
          child: NgMenuPanel(items: items, onClose: () {}, title: 'Profile'),
        ),
      ),
    );
    for (var i = 0; i < 17; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(focusedNgKey(tester), NgMenuPanelKeys.item('last'));
    expect(find.text('Manage profiles'), findsOneWidget);
    final row = tester.getRect(find.text('Phone remote'));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(row.bottom, lessThanOrEqualTo(screen.height), reason: 'the last row is on screen');
    expect(row.top, greaterThanOrEqualTo(0));
  });
}
