import 'media_stream.dart';
import 'media_version.dart';

/// Only route a single, identified HD video to the SDR texture renderer.
/// The native side also checks the decoded size, transfer and primaries.
bool supportsWebOsHdDetail(MediaVersion? version) {
  if (version == null || version.parts.length != 1) return false;
  final width = version.width ?? 0;
  final height = version.height ?? 0;
  if (width < 1280 || width > 1920 || height < 540 || height > 1080) return false;
  final streams = version.parts.single.streams.where((s) => s.kind == MediaStreamKind.video);
  if (streams.length != 1) return false;
  final video = streams.single;
  final fps = video.frameRate;
  return !video.hdr &&
      !video.dolbyVision &&
      video.dolbyVisionProfile == null &&
      video.interlaced != true &&
      (fps == null || (fps > 0 && fps <= 30.1));
}
