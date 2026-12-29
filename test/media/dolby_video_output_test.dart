import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/dolby_vision_compatibility.dart';
import 'package:plezy/media/media_display_criteria.dart';
import 'package:plezy/services/jellyfin_display_metadata.dart';
import 'package:plezy/mpv/models.dart';

void main() {
  test('Audio transcoding does not describe the Plex video operation', () {
    Object decision(String value) => {
      'MediaContainer': {
        'Metadata': [
          {
            'Media': [
              {
                'Part': [
                  {
                    'decision': 'transcode',
                    'Stream': [
                      {'streamType': 2, 'decision': 'transcode'},
                      {'streamType': '1', 'decision': value},
                    ],
                  },
                ],
              },
            ],
          },
        ],
      },
    };
    expect(plexVideoOperation(decision('copy')), VideoOperation.copy);
    expect(plexVideoOperation(decision('transcode')), VideoOperation.encode);
    expect(plexVideoOperation(decision('')), VideoOperation.unknown);
    expect(plexVideoOperation(null), VideoOperation.unknown);
    expect(mediaBrowserVideoOperation('/a?AudioCodec=aac&VideoCodec=copy'), VideoOperation.copy);
    expect(mediaBrowserVideoOperation('/a?videocodec=h264'), VideoOperation.encode);
    expect(mediaBrowserVideoOperation('/a?VideoCodec=copy&VideoCodec=h264'), VideoOperation.unknown);
  });
  test('Original and encoded transfer are resolved independently', () {
    const source = MediaDisplayCriteria(doviProfile: 7, doviCompatibilityId: 6);
    expect(playbackVideoTransfer(source, originalVideo: true), 'smpte2084');
    expect(playbackVideoTransfer(source, originalVideo: false), isNull);
    expect(playbackVideoTransfer(source, originalVideo: false, output: HlsVideoOutputRange.hlg), 'arib-std-b67');
    expect(playbackVideoTransfer(source, originalVideo: false, output: HlsVideoOutputRange.sdr), 'bt709');
    expect(hlsMasterVideoOutputRange('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=2,CODECS="mp4a.40.2"\na.m3u8'), isNull);
    expect(
      hlsMasterVideoOutputRange('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=2,CODECS="hvc1.2",VIDEO-RANGE=HLG\na.m3u8'),
      HlsVideoOutputRange.hlg,
    );
  });
  test('Structured base data outranks titles and retains HDR10+ independently', () {
    MediaDisplayCriteria source(String range) => jellyfinDisplayCriteriaFromStream({}, {
      'DvProfile': 8,
      'VideoDoViTitle': 'Dolby Vision Profile 8.1',
      'VideoRangeType': range,
    })!;
    expect(compatibleDolbyVisionBaseLayer(source('DoViWithHLG')), DolbyVisionBaseLayer.hlg);
    expect(source('DoViWithHDR10Plus').hdr10PlusPresent, isTrue);
    expect(source('DoViWithHDR10').hdr10PlusPresent, isFalse);
    expect(
      serverHasDolbyVisionCompatibilityRoute(backend: DolbyVisionSdrBackend.emby, source: source('DoViWithHLG')),
      isTrue,
    );
  });
  test('Late native HDR plane rejection only enters DV recovery for DV sources', () {
    const source = MediaDisplayCriteria(doviProfile: 8, doviCompatibilityId: 4);
    const ordinary = MediaDisplayCriteria(transfer: 'smpte2084', primaries: 'bt2020');
    expect(isDolbyVisionVideoFailure(source, PlayerError.nativeHdrOutputUnavailable), isTrue);
    expect(isDolbyVisionVideoFailure(ordinary, PlayerError.nativeHdrOutputUnavailable), isFalse);
  });
  test('An advertised decoder cannot override invalid layer combinations', () {
    const bad = MediaDisplayCriteria(doviProfile: 8, doviCompatibilityId: 1, doviEnhancementLayerPresent: true);
    expect(compatibleDolbyVisionBaseLayer(bad), isNull);
    for (final display in [
      bad,
      const MediaDisplayCriteria(doviProfile: 7, doviCompatibilityId: 4),
      const MediaDisplayCriteria(doviProfile: 7, doviEnhancementLayerPresent: false),
    ]) {
      expect(
        shouldRequestCompatibleDolbyVisionRendition(
          requested: true,
          source: display,
          supportedNativeProfiles: const {7, 8},
          allowExperimentalProfile7: true,
        ),
        isTrue,
      );
    }
  });
}
