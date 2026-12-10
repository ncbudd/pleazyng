import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/parts/ng_art.dart';
import 'package:plezy/ng/tv/widgets/ng_frost.dart';
import 'package:plezy/ng/tv/widgets/ng_dither_mask.dart';
import 'package:plezy/ng/tv/player/ng_player_scrim.dart';

/// Screen goldens for engineer C's pages at any canvas: the board canvas (960 x 540 dp) and the TV canvas
/// (1200 x 675 dp, the 0.8 scale), both at a device pixel ratio of 2, so the PNGs are 1920 x 1080 and 2400 x 1350.
/// Overlays pushed on the root navigator are inside the capture.

const Size boardCanvas = Size(960, 540);
const Size tvCanvas = Size(1200, 675);

const ValueKey<String> s3cBoardKey = ValueKey('s3c-board');

/// Real board art (test/ng/s3c/art, downscaled from design/images): `art:<file>` paths resolve to these files.
class BoardArt {
  BoardArt._();

  static final Map<String, MemoryImage> _cache = {};

  static String get _dir {
    final here = Directory.current.path;
    return '$here/test/ng/s3c/art';
  }

  static ImageProvider? resolve(String path) {
    if (!path.startsWith('art:')) return null;
    final file = File('$_dir/${path.substring(4)}');
    if (!file.existsSync()) throw StateError('No board art ${file.path}');
    return _cache.putIfAbsent(file.path, () => MemoryImage(file.readAsBytesSync()));
  }

  /// Decodes every art file in [paths] and pre-blurs the detail frost of each of [frosts], in real async, BEFORE
  /// the page is pumped: work started inside the test's fake clock would never finish.
  static Future<void> prepare(
    WidgetTester tester,
    Iterable<String?> paths, {
    Iterable<String> frosts = const [],
  }) async {
    await tester.runAsync(() async {
      for (final p in paths) {
        if (p == null) continue;
        final provider = resolve(p);
        if (provider == null) continue;
        final done = Completer<void>();
        final stream = provider.resolve(ImageConfiguration.empty);
        late final ImageStreamListener listener;
        listener = ImageStreamListener(
          (_, _) {
            if (!done.isCompleted) done.complete();
            stream.removeListener(listener);
          },
          onError: (_, _) {
            if (!done.isCompleted) done.complete();
          },
        );
        stream.addListener(listener);
        await done.future;
      }
      for (final path in frosts) {
        final provider = resolve(path);
        if (provider == null) continue;
        final ui.Image? image = await NgPreBlurCache.instance.get('frost:s1:$path', provider, NgBlurRecipe.frost);
        image?.width;
      }
    });
  }
}

/// Lets callbacks on futures that [BoardArt.prepare] completed in real async reach the page (they run on the real
/// event loop, not the test clock), then pumps.
Future<void> settleArt(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

/// Pumps [page] on [canvas] for a golden (motion frozen, real soft shadows).
/// [golden]: real soft shadows (flutter_test draws them unblurred); [expectCanvas] puts the test default back.
Future<void> pumpCanvas(WidgetTester tester, Widget page, {Size canvas = boardCanvas, bool golden = false}) async {
  NgHeroMaskCache.debugSynchronous = true;
  NgFadeScrim.debugSynchronous = true;
  NgKit.debugFreezeMotion = true;
  addTearDown(() => NgKit.debugFreezeMotion = false);
  if (golden) debugDisableShadows = false;
  final out = canvas * 2;
  tester.view.physicalSize = out * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    NgArtScope(
      resolve: BoardArt.resolve,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        builder: (context, child) => RepaintBoundary(
          key: s3cBoardKey,
          child: SizedBox(
            width: out.width,
            height: out.height,
            child: FittedBox(
              fit: BoxFit.fill,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(size: canvas, devicePixelRatio: 2),
                child: SizedBox.fromSize(size: canvas, child: child),
              ),
            ),
          ),
        ),
        home: page,
      ),
    ),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await tester.pump();
}

/// Compares the capture with `test/ng/goldens/<name>.png`.
Future<void> expectCanvas(String name) async {
  try {
    await expectLater(find.byKey(s3cBoardKey), matchesGoldenFile('../goldens/$name.png'));
  } finally {
    debugDisableShadows = true;
  }
}
