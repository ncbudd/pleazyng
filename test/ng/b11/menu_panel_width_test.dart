import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;

/// The "..." menu rows (icon, label, checkbox) fit their longest label on one line: "Share watched across c..."
/// was cut off.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  test('the longest overflow-menu label fits the panel without ellipsis', () {
    // Panel 12 + row 12 padding each side, 22 icon + 10, 10 + 18 checkbox.
    final room = NgTokens.tv.menuPanelWidth - 24 - 24 - 22 - 10 - 10 - 18;
    for (final label in [t.ng.shareWatched, t.ng.mergeCopies]) {
      final painter = TextPainter(
        text: TextSpan(
          text: label,
          style: NgKit.text(12.5, 18, const Color(0xFFFFFFFF), weight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(painter.width, lessThanOrEqualTo(room), reason: label);
    }
  });
}
