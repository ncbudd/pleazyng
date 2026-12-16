import 'media_display_criteria.dart';
import 'media_stream.dart';
import 'media_version.dart';

/// Null means the selected rendition can try the SDR filter. The native
/// renderer also checks decoded dimensions, transfer and primaries.
String? webOsHdDetailBlockReason(MediaVersion? version, MediaDisplayCriteria? display, {required bool isTranscoding}) {
  if (isTranscoding) return 'transcode';
  if (display?.hasDolbyVision == true || display?.isHdr == true || display?.primaries?.contains('2020') == true) {
    return 'HDR or wide gamut';
  }
  if ((version?.parts.length ?? 0) > 1) return 'multiple parts';
  final videos = version?.parts.firstOrNull?.streams.where((s) => s.kind == MediaStreamKind.video);
  if (videos != null && videos.length > 1) return 'multiple video tracks';
  final video = videos?.firstOrNull;
  if (video?.hdr == true || video?.dolbyVision == true || (video?.dolbyVisionProfile ?? 0) > 0) return 'HDR or DV';
  if (video?.interlaced == true) return 'interlaced';
  if ([video?.frameRate, display?.fps].nonNulls.any((fps) => !fps.isFinite || fps < 0 || fps > 30.1)) {
    return 'frame rate';
  }
  // Some servers provide dimensions in display criteria without a track list.
  if (video == null && (display?.width == null || display?.height == null)) return 'missing video info';
  final widths = [version?.width, display?.width].nonNulls.where((v) => v > 0);
  final heights = [version?.height, display?.height].nonNulls.where((v) => v > 0);
  if (widths.isEmpty || heights.isEmpty) return 'unknown size';
  if (widths.any((v) => v < 1280 || v > 1920) || heights.any((v) => v < 540 || v > 1080)) return 'outside HD';
  return null;
}
