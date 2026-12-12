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
    // The logo box: up to 420 x 52, aspect kept.
    expect(NgSpotlightLayout.logoSize(6), const Size(312, 52));
    expect(NgSpotlightLayout.logoSize(2), const Size(104, 52));
    expect(NgSpotlightLayout.logoSize(0), const Size(420, 52));
  });

  test('the hero shows its text title until the logo shape is known, and again if the logo failed', () {
    expect(NgHeroHead.showsText(null), isTrue, reason: 'unknown shape (slow server): text, never blank');
    expect(NgHeroHead.showsText(NgLogoShapeKind.failed), isTrue);
    expect(NgHeroHead.showsText(NgLogoShapeKind.narrow), isFalse);
    expect(NgHeroHead.showsText(NgLogoShapeKind.wide), isFalse);
  });

  testWidgets('NgHeroHead is never empty: text first, then the logo takes over', (tester) async {
    Widget host(bool text) => Directionality(
      textDirection: TextDirection.ltr,
      child: NgHeroHead(
        showText: text,
        text: const Text('All Wishes Come True'),
        logo: const SizedBox(key: ValueKey('logo'), width: 100, height: 40),
      ),
    );
    await tester.pumpWidget(host(true));
    expect(find.text('All Wishes Come True'), findsOneWidget);
    expect(find.byKey(const ValueKey('logo')), findsNothing);
    await tester.pumpWidget(host(false));
    await tester.pump(const Duration(milliseconds: 100));
    // Mid cross-fade both are there; nothing is ever missing.
    expect(find.byKey(const ValueKey('logo')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('All Wishes Come True'), findsNothing);
    expect(find.byKey(const ValueKey('logo')), findsOneWidget);
  });
}
