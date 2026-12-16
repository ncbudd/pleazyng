import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_display_criteria.dart';
import 'package:plezy/media/media_part.dart';
import 'package:plezy/media/media_stream.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/media/webos_hd_detail.dart';
import 'package:plezy/media/webos_hd_pacing.dart';

import 'package:plezy/services/playback_initialization_types.dart';

void main() {
  MediaVersion source({
    String? codec,
    int w = 1920,
    int h = 960,
    bool hdr = false,
    bool dv = false,
    double fps = 23.976,
    bool interlaced = false,
  }) => MediaVersion(
    id: 'v',
    videoCodec: codec,
    width: w,
    height: h,
    parts: [
      MediaPart(
        id: 'p',
        streams: [
          MediaStream(
            id: 's',
            kind: MediaStreamKind.video,
            hdr: hdr,
            dolbyVision: dv,
            frameRate: fps,
            interlaced: interlaced,
          ),
        ],
      ),
    ],
  );

  test('HD detail accepts progressive HD including cropped cinema sources', () {
    for (final v in [source(), source(h: 1080), source(w: 1280, h: 720)]) {
      expect(webOsHdDetailBlockReason(v, null, isTranscoding: false), isNull);
    }
  });
  test('HD detail leaves UHD, HDR, DV, high-rate and unknown versions alone', () {
    for (final v in [
      null,
      const MediaVersion(id: 'v', width: 1920, height: 1080),
      source(hdr: true),
      source(dv: true),
      source(w: 3840, h: 2152, dv: true),
      source(w: 3840, h: 1920),
      source(interlaced: true),
      source(fps: 60),
    ]) {
      expect(webOsHdDetailBlockReason(v, null, isTranscoding: false), isNotNull);
    }
  });

  test('use resolved HD selection even when the first version is UHD', () {
    final result = PlaybackInitializationResult(
      availableVersions: [source(w: 3840, h: 2160), source(fps: 0)],
      selectedMediaIndex: 1,
    );
    expect(webOsHdDetailBlockReason(result.selectedVersion, null, isTranscoding: result.isTranscoding), isNull);
  });
  test('resolved display dimensions suffice without a duplicate track list', () {
    const hd = MediaDisplayCriteria(width: 1920, height: 960, transfer: 'bt709');
    expect(webOsHdDetailBlockReason(null, hd, isTranscoding: false), isNull);
    expect(webOsHdDetailBlockReason(source(), hd, isTranscoding: true), isNotNull);
    expect(webOsHdDetailBlockReason(source(w: 3840), hd, isTranscoding: false), isNotNull);
    for (final display in const [
      MediaDisplayCriteria(transfer: 'smpte2084'),
      MediaDisplayCriteria(doviProfile: 5),
      MediaDisplayCriteria(primaries: 'bt2020'),
      MediaDisplayCriteria(fps: 50),
      MediaDisplayCriteria(width: 3840),
    ]) {
      expect(webOsHdDetailBlockReason(source(), display, isTranscoding: false), isNotNull);
    }
  });

  test('LG bypasses Main 10 before open while Tizen retains the film-rate SDR path', () {
    for (final d in const [MediaDisplayCriteria(bitDepth: 10), MediaDisplayCriteria(codecProfile: 'Main 10')]) {
      expect(tvHdDetail10(d), isTrue);
      for (final height in [960, 1080]) {
        final v = source(codec: 'hevc', h: height);
        expect(webOsHdDetailBlockReason(v, d, isTranscoding: false), '10-bit source');
        expect(webOsHdDetailBlockReason(v, d, isTranscoding: false, allowTenBit: true), isNull);
      }
      for (final v in [
        source(codec: 'av1'),
        source(codec: 'hevc', fps: 30),
        source(codec: 'hevc', hdr: true),
        source(codec: 'hevc', dv: true),
      ]) {
        expect(webOsHdDetailBlockReason(v, d, isTranscoding: false, allowTenBit: true), isNotNull);
      }
    }
  });

  test('known high bit depth bypasses the texture before a seek', () {
    for (final display in const [
      MediaDisplayCriteria(bitDepth: 10),
      MediaDisplayCriteria(bitDepth: 12),
      MediaDisplayCriteria(codecProfile: 'Main 10'),
      MediaDisplayCriteria(codecProfile: 'main10'),
      MediaDisplayCriteria(codecProfile: 'High_10'),
    ]) {
      expect(webOsHdDetailBlockReason(source(), display, isTranscoding: false), contains('bit'));
    }
    for (final display in const [
      MediaDisplayCriteria(bitDepth: 8, codecProfile: 'Main 10'),
      MediaDisplayCriteria(codecProfile: 'Main'),
      MediaDisplayCriteria(),
    ]) {
      expect(webOsHdDetailBlockReason(source(), display, isTranscoding: false), isNull);
    }
  });

  test('a frozen first texture retries promptly, excluding pauses and seeks', () {
    final meter = WebOsHdPacing();
    bool sample(int now, {bool active = true}) =>
        meter.sample(nowMs: now, positionMs: 22000, frames: 3, fps: 23.976, active: active);
    expect(sample(0), isFalse);
    expect(sample(800), isFalse);
    expect(sample(1000, active: false), isFalse);
    expect(sample(2200), isFalse);
    expect(sample(3000), isFalse);
    expect(sample(3200), isTrue);
  });

  test('only continuous slow playback triggers a native retry', () {
    final meter = WebOsHdPacing();
    bool sample(int now, int frames, {bool active = true, int offset = 0}) =>
        meter.sample(nowMs: now, positionMs: now + offset, frames: frames, fps: 24, active: active);
    for (var i = 0; i <= 4; i++) {
      expect(sample(i * 1000, i * 24), isFalse);
    }
    expect(meter.updates, 96);
    expect(meter.activeMs, 4000);
    expect(sample(5000, 97), isFalse);
    expect(sample(6000, 98, active: false), isFalse);
    expect(sample(12000, 99), isFalse);
    expect(sample(13000, 100), isFalse);
    expect(meter.activeMs, 6000);
    for (var i = 0; i <= 4; i++) {
      expect(sample(14000 + i * 1000, 101 + i, offset: 30000), i == 4);
    }
  });

  test('interrupted and discontinuous samples do not count as dropped playback', () {
    final meter = WebOsHdPacing();
    for (var i = 0; i < 12; i++) {
      if (i.isEven) meter.interrupt();
      expect(meter.sample(nowMs: i * 1000, positionMs: 0, frames: i, fps: 24, active: true), isFalse);
    }
    expect(meter.activeMs, 6000);
    expect(meter.sample(nowMs: 18000, positionMs: 0, frames: 14, fps: 24, active: true), isFalse);
    expect(meter.activeMs, 6000);
  });
}
