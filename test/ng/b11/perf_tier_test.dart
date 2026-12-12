import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/parts/ng_logo_glow.dart';
import 'package:plezy/ng/tv/theme/ng_perf.dart';
import 'package:plezy/ng/tv/widgets/ng_glass.dart';

void main() {
  tearDown(() => NgPerf.debugReduced = null);

  test('the hero art never drifts: no Ken Burns code is left in the NG tree', () {
    // Nick 12-12: "the hero image is moving around on Home, Movies, TV Shows". The drift is removed, not just off.
    final hits = [
      for (final f in Directory('lib/ng').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart') && f.readAsStringSync().contains(RegExp('KenBurns|kenBurns')))
          f.path,
    ];
    expect(hits, isEmpty);
  });

  test('the reduced tier caps blur radii and makes glass flat', () {
    NgPerf.debugReduced = false;
    expect(NgPerf.blur(52), 52);
    expect(NgGlassBackdrop.flat, isFalse);
    NgPerf.debugReduced = true;
    expect(NgPerf.blur(52), 16);
    expect(NgPerf.blur(8), 8);
    expect(NgPerf.motion(const Duration(milliseconds: 300)), Duration.zero);
    expect(NgGlassBackdrop.flat, isTrue);
  });

  testWidgets('the dark-logo lift draws two glows on a capable device and none on the reduced tier', (tester) async {
    Widget lift(Key key) => Directionality(
      textDirection: TextDirection.ltr,
      child: NgLogoLift(key: key, dark: true, child: const SizedBox(width: 40, height: 20)),
    );
    NgPerf.debugReduced = false;
    await tester.pumpWidget(lift(const Key('a')));
    expect(find.byType(ImageFiltered), findsNWidgets(2));
    NgPerf.debugReduced = true;
    await tester.pumpWidget(lift(const Key('b')));
    expect(find.byType(ImageFiltered), findsNothing);
  });
}
