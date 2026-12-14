import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/home/ng_spotlight.dart';

/// S2-SPEC: the 74-high logo box (kicker 18) is for logos narrower than 3:1; wider ones use kicker 28 and 46 to 110.
void main() {
  test('logos narrower than 3:1 are narrow, 3:1 and wider are wide', () {
    expect(NgLogoShape.kindOf(1.6), NgLogoShapeKind.narrow);
    expect(NgLogoShape.kindOf(2.99), NgLogoShapeKind.narrow);
    expect(NgLogoShape.kindOf(3), NgLogoShapeKind.wide);
    expect(NgLogoShape.kindOf(6.5), NgLogoShapeKind.wide);
    // The logo box (12-12: 25% bigger than 420 x 52): up to 525 x 65, aspect kept.
    expect(NgSpotlightLayout.logoSize(6), const Size(390, 65));
    expect(NgSpotlightLayout.logoSize(2), const Size(130, 65));
    expect(NgSpotlightLayout.logoSize(0), const Size(525, 65));
  });

  test(
    'a hero with a logo never shows text first: nothing while the shape is learned, the logo after, text only on failure',
    () {
      expect(NgHeroHead.stateOf(null), NgHeroHeadState.pending);
      expect(NgHeroHead.stateOf(NgLogoShapeKind.failed), NgHeroHeadState.text);
      expect(NgHeroHead.stateOf(NgLogoShapeKind.narrow), NgHeroHeadState.logo);
      expect(NgHeroHead.stateOf(NgLogoShapeKind.wide), NgHeroHeadState.logo);
    },
  );

  testWidgets('NgHeroHead: the reserved box is empty, then the logo fades in; the title text never appears', (
    tester,
  ) async {
    Widget host(NgHeroHeadState state) => Directionality(
      textDirection: TextDirection.ltr,
      child: NgHeroHead(
        state: state,
        text: const Text('All Wishes Come True'),
        logo: const SizedBox(key: ValueKey('logo'), width: 100, height: 40),
      ),
    );
    await tester.pumpWidget(host(NgHeroHeadState.pending));
    expect(find.text('All Wishes Come True'), findsNothing, reason: 'no text title while the logo is on its way');
    expect(find.byKey(const ValueKey('logo')), findsNothing);
    await tester.pumpWidget(host(NgHeroHeadState.logo));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('All Wishes Come True'), findsNothing);
    expect(find.byKey(const ValueKey('logo')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('logo')), findsOneWidget);
    await tester.pumpWidget(host(NgHeroHeadState.text));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('All Wishes Come True'), findsOneWidget);
  });
}
