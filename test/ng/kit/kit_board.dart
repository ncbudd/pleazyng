import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/services/bundled_fonts.dart';

/// Helpers for kit and screen goldens: 960 x 540 dp at a device pixel ratio of 2 (1920 x 1080 PNGs, directly
/// comparable with the S3 boards), Fira Sans loaded, motion frozen.

bool _fontsLoaded = false;

/// Loads the four Fira Sans weights under the UI family name, once per test file.
Future<void> loadNgFonts() async {
  if (_fontsLoaded) return;
  final loader = FontLoader(BundledFonts.uiFontFamily);
  for (final font in BundledFonts.uiFontAssets) {
    loader.addFont(BundledFonts.load(font));
  }
  await loader.load();
  await (FontLoader(
    'packages/material_symbols_icons/MaterialSymbolsRounded',
  )..addFont(rootBundle.load('packages/material_symbols_icons/lib/fonts/MaterialSymbolsRounded.ttf'))).load();
  _fontsLoaded = true;
}

const ValueKey<String> ngBoardKey = ValueKey('ng-board');

/// Pumps [board] for a golden. The golden capture renders at 1 pixel per logical pixel, so the surface is 1920 x
/// 1080 logical and the 960 x 540 dp board is scaled 2x into it (with a 960 x 540, ratio 2 MediaQuery inside), which
/// gives a 1920 x 1080 PNG like the boards.
/// The canvas of the app's 0.8 TV scale, for the adapt goldens (`<name>-1200`).
const Size ngWideCanvas = Size(1200, 675);

Future<void> pumpBoard(
  WidgetTester tester,
  Widget board, {
  bool settle = true,
  Size canvas = const Size(960, 540),
}) async {
  NgKit.debugFreezeMotion = true;
  addTearDown(() => NgKit.debugFreezeMotion = false);
  // flutter_test draws shadows unblurred by default; the boards have real soft shadows. expectBoard restores it.
  debugDisableShadows = false;
  tester.view.physicalSize = const Size(3840, 2160);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: RepaintBoundary(
        key: ngBoardKey,
        child: SizedBox(
          width: 1920,
          height: 1080,
          child: FittedBox(
            fit: BoxFit.fill,
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(size: canvas, devicePixelRatio: 2),
                child: SizedBox(width: canvas.width, height: canvas.height, child: board),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

/// Compares the board with `test/ng/goldens/<name>.png`.
Future<void> expectBoard(String name) async {
  try {
    await expectLater(find.byKey(ngBoardKey), matchesGoldenFile('../goldens/$name.png'));
  } finally {
    debugDisableShadows = true;
  }
}

/// The board background: `radial-gradient(farthest-corner at 30% 0%, #1E1A16, #121110 60%, #0D0C0B)`.
class BoardVignette extends StatelessWidget {
  const BoardVignette({super.key});

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: Color(0xFF121110),
      gradient: RadialGradient(
        center: Alignment(-0.4, -1),
        radius: 1.596,
        colors: [Color(0xFF1E1A16), Color(0xFF121110), Color(0xFF0D0C0B)],
        stops: [0, 0.6, 1],
      ),
    ),
  );
}

/// The kit boards' thin red safe-area line (outside the safe rectangle, 1 dp at .55).
class BoardSafeLine extends StatelessWidget {
  const BoardSafeLine({super.key});

  @override
  Widget build(BuildContext context) => Positioned(
    left: 47,
    top: 26,
    width: 866,
    height: 488,
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: const Color(0x8CEC6A5E))),
      ),
    ),
  );
}

/// Places [child] with its top-left at ([x], [y]).
Widget at(double x, double y, Widget child) => Positioned(left: x, top: y, child: child);

TextStyle get _t3 => NgKit.text(11, 14, NgTokens.tv.textTertiary, weight: FontWeight.w500);

/// A kit label (11/14 500 t3).
Widget kl(double x, double y, String text) => at(x, y, Text(text, softWrap: false, style: _t3));

/// A kit group label (13/18 700 t2).
Widget kg(double x, double y, String text) => at(
  x,
  y,
  Text(text, softWrap: false, style: NgKit.text(13, 18, NgTokens.tv.textSecondary, weight: FontWeight.w700)),
);

/// The kit board heading: title 26/32 at (48, 27), sub line 12/16 t3 at (48, 61).
List<Widget> kitHead(String title, String sub) => [
  at(48, 27, Text(title, softWrap: false, style: NgKit.text(26, 32, NgTokens.tv.textPrimary, weight: FontWeight.w700))),
  at(48, 61, Text(sub, softWrap: false, style: NgKit.text(12, 16, NgTokens.tv.textTertiary, weight: FontWeight.w500))),
];

/// The width of [text] in the UI font (the generator's `tw`).
double tw(String text, double size, FontWeight weight) {
  final p = TextPainter(
    text: TextSpan(
      text: text,
      style: NgKit.text(size, size * 1.2, const Color(0xFFFFFFFF), weight: weight),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final w = p.width;
  p.dispose();
  return w;
}

/// The generator's pill width: label at 700 + 32 padding (+ 23 with an icon).
double pw(String label, {bool icon = false}) => tw(label, 14, FontWeight.w700) + 32 + (icon ? 23 : 0);

/// One specimen for [flow]: the part, its width, its state label, its height (where the label goes).
typedef Specimen = (Widget part, double width, String label, double? height);

/// The generator's `flow`: lays specimens left to right with the state name 8 under each.
List<Widget> flow(double y, List<Specimen> items, {double x0 = 48, double gap = 22, double h = 36}) {
  final out = <Widget>[];
  var x = x0;
  for (final (part, w, label, hh) in items) {
    out.add(at(x, y, part));
    out.add(kl(x, y + (hh ?? h) + 8, label));
    final lw = tw(label, 11, FontWeight.w500);
    x += (w > lw ? w : lw) + gap;
  }
  return out;
}

/// A whole board: the vignette, [children] positioned on 960 x 540, the safe line when [safe].
Widget board(List<Widget> children, {bool safe = true, bool vignette = true}) => Stack(
  clipBehavior: Clip.hardEdge,
  children: [
    if (vignette) const Positioned.fill(child: BoardVignette()),
    ...children,
    if (safe) const BoardSafeLine(),
  ],
);
