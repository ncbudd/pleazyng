import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/adaptive_spotlight.dart';
import 'package:plezy/widgets/fitting_title_text.dart';

const episode = MediaItem.plex(
  id: '1',
  kind: MediaKind.episode,
  title: 'Finale',
  grandparentTitle: 'The very long title of an episodic television series',
  index: 1,
  parentIndex: 2,
  year: 2026,
  summary: 'An unexpected ending.',
  durationMs: 3600000,
  viewOffsetMs: 900000,
);

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(844, 390),
    const Size(768, 1024),
    const Size(1024, 768),
    const Size(1440, 900),
    const Size(2560, 1440),
  ]) {
    testWidgets('Spotlight adapts to $size and preserves both controls', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      var details = 0;
      MediaItem? played;
      for (final large in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: monoTheme(large ? MonoPalette.light : MonoPalette.dark),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(large ? 2 : 1),
                  padding: const EdgeInsets.only(top: 28, left: 10, right: 10),
                ),
                child: Directionality(
                  textDirection: large ? TextDirection.rtl : TextDirection.ltr,
                  child: Builder(
                    builder: (context) => Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        height: AdaptiveSpotlight.heightOf(context),
                        child: AdaptiveSpotlight(
                          item: episode,
                          client: null,
                          hideSpoilers: large,
                          onDetails: () => details++,
                          onPlay: (media) => played = media,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(FittingTitleText), findsOneWidget);
        final buttons = find.byType(FilledButton);
        expect(buttons, findsNWidgets(2));
        for (final button in [buttons.first, buttons.last]) {
          final rect = tester.getRect(button);
          expect(rect.height, greaterThanOrEqualTo(48));
          expect(rect.left, greaterThanOrEqualTo(10));
          expect(rect.right, lessThanOrEqualTo(size.width - 10));
          expect(rect.bottom, lessThanOrEqualTo(size.height));
        }
        if (large) {
          expect(find.text(episode.summary!), findsNothing);
        } else {
          expect(find.text(t.discover.findNext.details), findsOneWidget);
          if (size.width >= 900) expect(tester.getCenter(buttons.last).dx, lessThan(size.width * .6));
        }
        await tester.tap(buttons.first);
        await tester.tap(buttons.last);
        expect(played?.id, episode.id);
        expect(details, large ? 2 : 1);
        played = null;
      }
    });
  }
}
