import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/dolby_vision_playback.dart';

void main() {
  const pq =
      'native-dv=unavailable;lease-state=leased;atomic-presenter=leased;carrier=bt2020-pq-rgb10;'
      'hdr10plus=kernel-confirmed;hdr10=inactive;acknowledged-pictures=8;fel-composed-pictures=6';
  const nvapi =
      'native-dv=unverified;lease-state=nvapi-mode7-presented;acknowledged-pictures=9;fel-composed-pictures=9';
  const dxgi =
      'native-dv=unavailable;carrier=bt2020-pq-rgb10;hdr10plus=inactive;lease-state=dxgi-pq10-presented;'
      'acknowledged-pictures=5;fel-composed-pictures=4';
  const p7 = DolbyVisionPlayback(profile: 7);

  test('presenter notation distinguishes host modes without promoting layer or display proof', () {
    const p8 = DolbyVisionPlayback(profile: 8);
    expect(p7.presentationNotation(pq), 'KMS HDR10+ · FEL_COMPOSED ×6/8');
    expect(p8.presentationNotation(pq), 'KMS HDR10+');
    expect(p7.presentationNotation(nvapi), 'NVAPI M7 · FEL_COMPOSED ×9/9');
    expect(p8.presentationNotation(nvapi), 'NVAPI M7');
    expect(p7.presentationNotation(dxgi), 'DXGI PQ10 · FEL_COMPOSED ×4/5');
    expect(p8.presentationNotation(dxgi), 'DXGI PQ10');
    expect(p7.layerNotation, 'BL / EL?');
    final fallback = pq.replaceFirst('hdr10plus=kernel-confirmed;hdr10=inactive', 'hdr10=kernel-confirmed');
    expect(p8.presentationNotation(fallback), 'KMS HDR10');
    final dv = pq
        .replaceFirst('unavailable', 'standard-kernel-confirmed')
        .replaceFirst('bt2020-pq-rgb10', 'standard-rgb8');
    expect(p8.presentationNotation(dv), isNull);
    final rgb = dv.replaceFirst('hdr10plus=kernel-confirmed', 'hdr10plus=inactive');
    expect(p8.presentationNotation(rgb), 'KMS DV RGB8');
    final ll = rgb
        .replaceFirst('standard-kernel', 'low-latency-kernel')
        .replaceFirst('standard-rgb8', 'low-latency-422-12');
    expect(p8.presentationNotation(ll), 'KMS LLDV');
  });

  test('stale, mixed and inactive counters cannot promote a presentation', () {
    const base = DolbyVisionPlayback(profile: 7, enhancement: DolbyVisionLayerUse.discarded);
    expect(base.presentationNotation(pq), isNull);
    expect(const DolbyVisionPlayback().presentationNotation(pq), isNull);
    expect(p7.presentationNotation(pq.replaceFirst('pictures=8', 'pictures=0')), isNull);
    expect(p7.presentationNotation(pq.replaceFirst('pictures=6', 'pictures=9')), 'KMS HDR10+');
    expect(p7.presentationNotation(pq.replaceFirst('leased', 'released')), isNull);
    expect(p7.presentationNotation(pq.replaceFirst('hdr10=inactive', 'hdr10=kernel-confirmed')), isNull);
    expect(p7.presentationNotation(nvapi.replaceFirst('nvapi-mode7-presented', 'probing')), isNull);
    expect(p7.presentationNotation(dxgi.replaceFirst('inactive', 'kernel-confirmed')), isNull);
    expect(p7.presentationNotation(dxgi.replaceFirst('dxgi-pq10-presented', 'presentation-released')), isNull);
    expect(p7.presentationNotation(dxgi.replaceFirst('unavailable', 'unverified')), isNull);
    expect(p7.presentationNotation('$nvapi;acknowledged-pictures=9'), isNull);
  });

  test('P7 decoder and gpu-next advertisements never establish FEL composition', () {
    for (final route in ['dv-decoder', 'reshaped', 'fel-graph-active', null]) {
      final report = DolbyVisionPlayback.fromStats({'dvSourceProfile': 7, 'dvRoute': route});
      expect(report.enhancement, DolbyVisionLayerUse.unknown);
      expect(report.layerNotation, 'BL / EL?');
    }
  });

  test('mpv conversion and base routes explicitly discard the P7 enhancement', () {
    for (final route in ['dv-decoder-p81', 'base-layer']) {
      final report = DolbyVisionPlayback.fromStats({'dvSourceProfile': 7, 'dvRoute': route});
      expect(report.enhancement, DolbyVisionLayerUse.discarded);
      expect(report.layerNotation, 'BL / EL−');
    }
  });

  test('ExoPlayer must actually activate conversion before reporting discarded EL', () {
    for (final mode in ['DV81', 'HEVC_STRIP']) {
      final requested = {'dvSourceProfile': 7, 'dvConversionMode': mode};
      expect(DolbyVisionPlayback.fromStats(requested).enhancement, DolbyVisionLayerUse.unknown);
      expect(
        DolbyVisionPlayback.fromStats({...requested, 'dvConversionActive': true}).enhancement,
        DolbyVisionLayerUse.discarded,
      );
    }
  });

  test('non-P7 and stale reports cannot acquire a P7 enhancement label', () {
    for (final profile in [null, 5, 8, 10, 20]) {
      expect(
        DolbyVisionPlayback.fromStats({'dvSourceProfile': profile, 'dvRoute': 'dv-decoder-p81'}).layerNotation,
        isEmpty,
      );
    }
    expect(DolbyVisionPlayback.fromStats({'dvSourceProfile': '7'}).layerNotation, 'BL / EL?');
  });
}
