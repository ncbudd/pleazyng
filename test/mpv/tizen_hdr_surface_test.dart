import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/models.dart';
import 'package:plezy/mpv/player/platform/player_system.dart';
import 'package:plezy/mpv/video.dart';

class _ReplacingHdrSurface extends PlayerSystem {
  _ReplacingHdrSurface() : super('tvmpv');

  int surface = 1;
  final rectangles = <Rect>[];

  @override
  bool get usesDesktopPlane => true;
  @override
  int get videoSurfaceGeneration => surface;
  @override
  Widget videoSurface({Widget? desktopPlane}) => desktopPlane!;

  @override
  Future<void> setVideoRect({
    required int left,
    required int top,
    required int right,
    required int bottom,
    required double devicePixelRatio,
  }) async {
    rectangles.add(Rect.fromLTRB(left.toDouble(), top.toDouble(), right.toDouble(), bottom.toDouble()));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('org.snapetech.pleazyng/system_video');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  for (final lg in [true, false]) {
    test('rejected TV plane retries the selected picture once, then forgets it (LG=$lg)', () async {
      final player = PlayerSystem('tvmpv');
      final creates = <Map<dynamic, dynamic>>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'create') {
          creates.add(call.arguments as Map);
          if (creates.length == 1) throw PlatformException(code: 'plane-unavailable');
          return 3;
        }
        if (call.method == 'state') return {'loaded': true, 'ready': true, 'frame': true};
        if (call.method == 'tracks') return [];
        return null;
      });
      try {
        if (lg) player.requireWebOsDolbyVisionOutputForNextOpen();
        player.prepareTvVideoFallback(baseAvailable: true, baseOnly: !lg, hdr: true, nativeHdrOutput: !lg);
        await player.open(Media('file:///layered.mkv'), play: false);
        expect(creates, hasLength(2));
        expect(creates.first[lg ? 'requireWebOsDolbyVisionOutput' : 'nativeHdrOutput'], true);
        expect(creates.last['uri'], creates.first['uri']);
        expect(creates.last['baseLayerOnly'], lg ? isNull : isTrue);
        expect(creates.last['composeDolbyVision'], lg ? isTrue : isNull);
        expect(creates.last['nativeHdrOutput'], isNull);
        expect(creates.last['requireWebOsDolbyVisionOutput'], isNull);
        expect(player.usingWebOsDolbyVisionPlane, false);
        expect(player.canRetryTvTexture, false);
        await player.open(Media('file:///next.mp4'), play: false);
        expect(creates, hasLength(3));
        expect(creates.last['composeDolbyVision'], isNull);
        expect(creates.last['baseLayerOnly'], isNull);
      } finally {
        await player.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
  }

  test('native HDR publishes its plane before dimensions or a first frame exist', () async {
    final rectangles = <Map<dynamic, dynamic>>[];
    final player = PlayerSystem('tvmpv');
    var announcedReady = false;
    var offeredBeforeReady = false;
    void layout() {
      if (!player.usesDesktopPlane) return;
      offeredBeforeReady |= !announcedReady && !player.state.hasRenderedFrame;
      unawaited(player.setVideoRect(left: 0, top: 0, right: 1920, bottom: 1080, devicePixelRatio: 1));
    }

    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'create':
          return -3;
        case 'state':
          announcedReady = rectangles.isNotEmpty;
          return {
            'nativePlane': true,
            'loaded': true,
            'ready': announcedReady,
            'frame': announcedReady,
            'width': announcedReady ? 3840 : 0,
            'height': announcedReady ? 2160 : 0,
          };
        case 'planeRect':
          rectangles.add(call.arguments as Map);
          return null;
        case 'tracks':
          return [];
      }
      return null;
    });
    player.surfaceRevision.addListener(layout);
    try {
      player.prepareTvMotion(false, nativeHdrOutput: true);
      await player.open(Media('file:///paused-hdr.mkv'), play: false).timeout(const Duration(seconds: 2));
      expect(rectangles, isNotEmpty);
      expect(offeredBeforeReady, isTrue);
      expect(player.canRetryTvTexture, isTrue);
      expect(player.state.hasRenderedFrame, isTrue);
    } finally {
      player.surfaceRevision.removeListener(layout);
      await player.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test('a cancelled preparation cannot publish its late native plane', () async {
    final readState = Completer<void>();
    final releaseState = Completer<void>();
    final player = PlayerSystem('tvmpv');
    var planeWasVisible = false;
    void observe() => planeWasVisible |= player.usesDesktopPlane;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') return -3;
      if (call.method == 'state') {
        readState.complete();
        await releaseState.future;
        return {'nativePlane': true, 'ready': false, 'loaded': true};
      }
      return null;
    });
    player.surfaceRevision.addListener(observe);
    try {
      player.prepareTvMotion(false, nativeHdrOutput: true);
      final opening = player.open(Media('file:///cancelled.mkv'), play: false);
      await readState.future;
      final stopping = player.stop();
      releaseState.complete();
      await Future.wait([opening, stopping]);
      expect(planeWasVisible, isFalse);
      expect(player.usesDesktopPlane, isFalse);
    } finally {
      player.surfaceRevision.removeListener(observe);
      await player.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  testWidgets('a replaced HDR surface receives the same rectangle within the same media session', (tester) async {
    final player = _ReplacingHdrSurface();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox.expand(child: Video(player: player)),
        ),
      );
      expect(player.rectangles, hasLength(1));
      final original = player.rectangles.single;
      final session = player.mediaSessionGeneration;
      player.surface++;
      player.surfaceRevision.value++;
      await tester.pump();
      expect(player.mediaSessionGeneration, session);
      expect(player.rectangles, [original, original]);
      player.surfaceRevision.value++;
      await tester.pump();
      expect(player.rectangles, hasLength(2), reason: 'An unchanged surface still suppresses duplicate geometry');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(player.dispose);
    }
  });
}
