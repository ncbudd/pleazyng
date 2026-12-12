import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/ng/tv/player/ng_track_dialogs.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

/// The subtitle and audio delay controls (the timing card of the player's More sheet): the focused slider row is
/// white, so its label and value must draw in ink, never white on white (Nick 12-12, item 4 of the earlier notes).
TvTimingCard _card(String title) => TvTimingCard(
  title: title,
  offsetText: '+250 ms',
  slider: TvOptionSlider(
    label: title,
    value: 250,
    min: -500,
    max: 500,
    divisions: 20,
    valueText: '+250 ms',
    onChanged: (_) {},
    onChangeEnd: (_) {},
  ),
  actions: [TvTimingAction(label: 'Reset', onTap: () {})],
);

Color _colour(WidgetTester tester, String text) {
  final style = tester.widget<Text>(find.text(text)).style;
  expect(style, isNotNull, reason: text);
  return style!.color!;
}

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  for (final title in ['Subtitle timing', 'Audio timing']) {
    testWidgets('$title: the focused row is ink on white, the same row unfocused is light on dark', (tester) async {
      await pumpCanvas(
        tester,
        Builder(builder: (context) => ngTimingCard(context, _card(title))!),
        canvas: tvCanvas,
      );
      await tester.pump(const Duration(milliseconds: 400));
      // The slider row opens focused (autofocus): white row, so ink text for the label and the value.
      expect(_colour(tester, '+250 ms').computeLuminance(), lessThan(.12), reason: 'label in ink on the white row');
      expect(_colour(tester, '+250').computeLuminance(), lessThan(.12), reason: 'value in ink on the white row');

      // Down to Reset: the slider row is a plain row again, light text.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 400));
      expect(_colour(tester, '+250 ms').computeLuminance(), greaterThan(.4), reason: 'label light when not focused');
      expect(_colour(tester, '+250').computeLuminance(), greaterThan(.3), reason: 'value light when not focused');
    });
  }
}
