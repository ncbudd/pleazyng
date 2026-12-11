import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/parts/ng_logo_glow.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// G12: a mostly dark title logo gets a soft light lift behind it so it stays readable on a dark backdrop; a light
/// logo is drawn as it is.

Future<Uint8List> _logoPng(Color color, String text) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: 56, fontWeight: FontWeight.w800, fontFamily: NgTokens.tv.fontFamily),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  canvas.translate(8, 4);
  painter.paint(canvas, Offset.zero);
  final image = await recorder.endRecording().toImage((painter.width + 16).ceil(), (painter.height + 8).ceil());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Widget _logo(ImageProvider provider, {required bool glow}) {
  Widget image(BuildContext _) => Image(image: provider, fit: BoxFit.contain, alignment: Alignment.bottomLeft);
  return SizedBox(
    height: 72,
    child: glow ? NgLogoGlow(provider: provider, builder: image) : Builder(builder: image),
  );
}

void main() {
  setUpAll(() async {
    await loadNgFonts();
  });

  testWidgets('a dark logo is lifted, a light one is not; golden against a dark backdrop', (tester) async {
    final dark = MemoryImage(await tester.runAsync(() => _logoPng(const Color(0xFF1A1F3D), 'DARK LOGO')) as Uint8List);
    final light = MemoryImage(
      await tester.runAsync(() => _logoPng(const Color(0xFFF2EDE6), 'LIGHT LOGO')) as Uint8List,
    );
    // The decoded pictures are in the cache before the page is pumped.
    await tester.runAsync(() async {
      for (final p in [dark, light]) {
        final done = Completer<void>();
        final stream = p.resolve(ImageConfiguration.empty);
        late final ImageStreamListener l;
        l = ImageStreamListener((_, _) {
          if (!done.isCompleted) done.complete();
          stream.removeListener(l);
        });
        stream.addListener(l);
        await done.future;
      }
    });

    await pumpCanvas(
      tester,
      Scaffold(
        backgroundColor: const Color(0xFF14151A),
        body: Padding(
          padding: const EdgeInsets.all(64),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _logo(dark, glow: false),
              const SizedBox(height: 40),
              _logo(dark, glow: true),
              const SizedBox(height: 40),
              _logo(light, glow: true),
            ],
          ),
        ),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }

    final lifts = tester.widgetList<NgLogoLift>(find.byType(NgLogoLift)).map((w) => w.dark).toList();
    expect(lifts, [true, false]);
    await expectCanvas('s3c-logo-glow-1200');
  });
}
