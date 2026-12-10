import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/home/ng_spotlight.dart';

/// S2-SPEC: the 74-high logo box (kicker 18) is for logos narrower than 3:1; wider ones use kicker 28 and 46 to 110.
void main() {
  test('logos narrower than 3:1 are narrow, 3:1 and wider are wide', () {
    expect(NgLogoShape.kindOf(1.6), NgLogoShapeKind.narrow);
    expect(NgLogoShape.kindOf(2.99), NgLogoShapeKind.narrow);
    expect(NgLogoShape.kindOf(3), NgLogoShapeKind.wide);
    expect(NgLogoShape.kindOf(6.5), NgLogoShapeKind.wide);
    expect(NgSpotlightLayout.logoBottom - NgSpotlightLayout.logoTop, 74);
    expect(NgSpotlightLayout.logoBottom - NgSpotlightLayout.logoTopWide, 64);
  });
}
