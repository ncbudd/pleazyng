import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_part.dart';
import 'package:plezy/media/media_stream.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/media/webos_hd_detail.dart';

void main() {
  MediaVersion source({
    int w = 1920,
    int h = 960,
    bool hdr = false,
    bool dv = false,
    double fps = 23.976,
    bool interlaced = false,
  }) => MediaVersion(
    id: 'v',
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
      expect(supportsWebOsHdDetail(v), isTrue);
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
      expect(supportsWebOsHdDetail(v), isFalse);
    }
  });
}
