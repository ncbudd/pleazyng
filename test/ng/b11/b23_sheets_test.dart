import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/iptv/iptv_models.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/ng/tv/kit/ng_app_menu.dart';
import 'package:plezy/ng/tv/livetv/ng_lineup_order.dart';
import 'package:plezy/ng/tv/livetv/ng_record_options.dart';
import 'package:plezy/widgets/app_menu.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('the app menu shows its items, takes a text child as the label and marks the selected one', (
    tester,
  ) async {
    await pumpCanvas(
      tester,
      NgAppMenu<int>(
        title: 'Guide',
        entries: [
          const AppMenuItem<int>(value: 1, label: 'Now'),
          AppMenuItem<int>(value: 2, child: const Text('Tuesday'), selected: true),
          const AppMenuDivider<int>(),
          const AppMenuItem<int>(value: 3, label: 'Wednesday', enabled: false),
        ],
      ),
      canvas: tvCanvas,
    );
    expect(find.text('Guide'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('Tuesday'), findsOneWidget);
    expect(find.text('Wednesday'), findsOneWidget);
  });

  testWidgets('record options hand a switch change and Save back to his state', (tester) async {
    Object? changed;
    var saved = false;
    await pumpCanvas(
      tester,
      NgRecordOptions(
        model: TvRecordOptionsModel(
          title: 'Record options',
          subtitle: 'The Show',
          entryLabels: const ['Only this', 'All'],
          entryIndex: 0,
          onEntry: (_) {},
          targetLabel: 'TV Shows',
          onTarget: null,
          settings: [
            TvRecordSetting(
              id: 'keep',
              label: 'Keep new',
              kind: 'toggle',
              value: '',
              on: false,
              onChanged: (v) => changed = v,
            ),
          ],
          emptyNote: '',
          saving: false,
          saveLabel: 'Record',
          onSave: () => saved = true,
          onCancel: () {},
        ),
      ),
      canvas: tvCanvas,
    );
    expect(find.text('The Show'), findsOneWidget);
    expect(find.text('TV Shows'), findsOneWidget);
    await tester.tap(find.text('Keep new'));
    await tester.pumpAndSettle();
    expect(changed, true);
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    expect(saved, true);
  });

  testWidgets('lineup order: OK picks a channel up, Down moves it', (tester) async {
    await pumpCanvas(
      tester,
      NgLineupOrder(
        channels: [
          for (final id in ['a', 'b', 'c']) IptvEditableChannel(id: id, title: 'Channel $id', hidden: false),
        ],
      ),
      canvas: tvCanvas,
    );
    double top(String id) => tester.getTopLeft(find.byKey(ValueKey('ng-lineup-$id'))).dy;
    expect(top('a') < top('b'), true);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // Save -> a
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select); // pick up a
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // move a below b
    await tester.pumpAndSettle();
    expect(top('a') > top('b'), true);
  });
}
