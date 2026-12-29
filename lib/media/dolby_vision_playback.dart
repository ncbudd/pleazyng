/// Evidence about the enhancement layer, independent of the decoder name and
/// the display's HDR/Dolby Vision badge. A P7 decoder advertisement proves none
/// of these: some native decoders consume only BL + RPU.
enum DolbyVisionLayerUse { unknown, discarded }

/// Normalizes the existing native reports without turning a requested route
/// into a claim about rendered pixels. No platform is assumed FEL-capable.
class DolbyVisionPlayback {
  final int? profile;
  final DolbyVisionLayerUse enhancement;

  const DolbyVisionPlayback({this.profile, this.enhancement = DolbyVisionLayerUse.unknown});

  factory DolbyVisionPlayback.fromStats(Map<String, dynamic> stats) {
    final rawProfile = stats['dvSourceProfile'];
    final profile = rawProfile is int ? rawProfile : int.tryParse(rawProfile?.toString() ?? '');
    final route = stats['dvRoute'] as String?;
    final converting = stats['dvConversionActive'] == true;
    final mode = stats['dvConversionMode'];
    // These are known destructive routes in the bundled Android backends.
    // gpu-next/"reshaped" alone is insufficient: the old engine reshapes BL
    // while the experimental engine can also compose EL.
    final discarded =
        profile == 7 &&
        (route == 'dv-decoder-p81' ||
            route == 'base-layer' ||
            (converting && (mode == 'DV81' || mode == 'HEVC_STRIP')));
    return DolbyVisionPlayback(
      profile: profile,
      enhancement: discarded ? DolbyVisionLayerUse.discarded : DolbyVisionLayerUse.unknown,
    );
  }

  /// Transport and producer flags on acknowledged pictures, scoped to the
  /// current presenter. These cannot establish TV reception or pixel accuracy.
  String? presentationNotation(String? owner) {
    if (owner == null || profile == null || enhancement == DolbyVisionLayerUse.discarded) return null;
    final fields = <String, String>{};
    for (final pair in owner.split(';')) {
      final split = pair.indexOf('=');
      if (split <= 0) continue;
      final key = pair.substring(0, split);
      if (fields.containsKey(key)) return null;
      fields[key] = pair.substring(split + 1);
    }
    final pictures = int.tryParse(fields['acknowledged-pictures'] ?? '');
    if (pictures == null || pictures <= 0) return null;
    final mode = fields['native-dv'];
    String? output;
    if (fields['lease-state'] == 'leased' && fields['atomic-presenter'] == 'leased') {
      final dynamicHdr = fields['hdr10plus'] == 'kernel-confirmed';
      final staticHdr = fields['hdr10'] == 'kernel-confirmed';
      output = switch ((mode, fields['carrier'], dynamicHdr, staticHdr)) {
        ('standard-kernel-confirmed', 'standard-rgb8', false, false) => 'KMS DV RGB8',
        ('low-latency-kernel-confirmed', 'low-latency-422-12', false, false) => 'KMS LLDV',
        ('unavailable', 'bt2020-pq-rgb10', true, false) => 'KMS HDR10+',
        ('unavailable', 'bt2020-pq-rgb10', false, true) => 'KMS HDR10',
        _ => null,
      };
    } else if (fields['lease-state'] == 'nvapi-mode7-presented' && mode == 'unverified') {
      output = 'NVAPI M7';
    } else if (fields['lease-state'] == 'dxgi-pq10-presented' &&
        mode == 'unavailable' &&
        fields['carrier'] == 'bt2020-pq-rgb10' &&
        fields['hdr10plus'] == 'inactive') {
      output = 'DXGI PQ10';
    }
    if (output == null) return null;
    final flags = int.tryParse(fields['fel-composed-pictures'] ?? '');
    if (profile != 7 || flags == null || flags < 0 || flags > pictures) return output;
    return '$output · FEL_COMPOSED ×$flags/$pictures';
  }

  /// Technical notation appended to the existing playback-path row. No
  /// positive reconstruction label is synthesized from a native decoder,
  /// software renderer, profile conversion, or source metadata.
  String get layerNotation => profile != 7
      ? ''
      : switch (enhancement) {
          DolbyVisionLayerUse.discarded => 'BL / EL−',
          DolbyVisionLayerUse.unknown => 'BL / EL?',
        };
}
