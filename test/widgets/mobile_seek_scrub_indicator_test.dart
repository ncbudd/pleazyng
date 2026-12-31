import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/widgets/video_controls/widgets/mobile_seek_scrub_indicator.dart';

void main() {
  testWidgets('scrub direction stays accessible when the sign mirrors', (tester) async {
    for (final direction in TextDirection.values) {
      for (final forward in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: direction,
              child: MobileSeekScrubIndicator(
                target: const Duration(minutes: 1),
                delta: Duration(seconds: forward ? 5 : -5),
                forward: forward,
              ),
            ),
          ),
        );
        expect(find.bySemanticsLabel(forward ? t.fileSources.skipForward : t.viewing.rewind), findsOneWidget);
      }
    }
  });
}
