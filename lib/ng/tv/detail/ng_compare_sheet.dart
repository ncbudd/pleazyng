import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../utils/media_copy_label.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_stream.dart';
import '../../../media/media_version.dart';
import '../../../media/runtime_playback_capabilities.dart';
import '../../../services/video_decode_capabilities.dart';
import '../../core/detail/ng_versions.dart';
import '../home/ng_captions.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';
import 'ng_detail_parts.dart';

/// The "When I press Play" row of the compare sheet: the current choice, and what OK does (it returns the new
/// value to show, or null to keep the old one).
class NgWhenPlay {
  const NgWhenPlay({required this.value, required this.onPressed});

  final String value;
  final Future<String?> Function(BuildContext sheetContext) onPressed;
}

/// Opens the Compare versions sheet (S2 movie-compare) over the movie page; focus starts on [focusKey]'s tile.
Future<void> showNgCompareSheet(
  BuildContext context, {
  required MediaItem item,
  required List<NgVersionOption> options,
  required ValueChanged<NgVersionOption> onPlay,
  String? focusKey,
  NgWhenPlay? whenPlay,
}) => showNgOverlay<void>(
  context,
  name: 'ng-compare-versions',
  dim: NgCompareSheet.dim,
  motion: NgOverlayMotion.fromRight,
  builder: (overlayContext) => NgCompareSheet(
    item: item,
    options: options,
    focusKey: focusKey,
    whenPlay: whenPlay,
    onPlay: (o) {
      Navigator.of(overlayContext).pop();
      onPlay(o);
    },
  ),
);

/// The Compare versions sheet: a Play tile per version across the top (best first, 3D last), then one row per
/// fact that tells them apart (S2 movie-compare): label column 96, value columns on the tile pitch (196), rows
/// 28 apart with a hairline above each. Sized to its columns, right edge 36 from the canvas edge; wide comparisons scroll
/// together under the Play tiles, keeping the fact labels fixed.
class NgCompareSheet extends StatelessWidget {
  const NgCompareSheet({
    super.key,
    required this.item,
    required this.options,
    required this.onPlay,
    this.focusKey,
    this.whenPlay,
  });

  final NgWhenPlay? whenPlay;
  final MediaItem item;
  final List<NgVersionOption> options;
  final ValueChanged<NgVersionOption> onPlay;
  final String? focusKey;

  static const double labelLeft = 22;
  static const double columnsLeft = 116;
  static const double tilesTop = 56;
  static const double rulesTop = 128;
  static const double rowPitch = 28;
  static const double fullPitch = 196;
  static const double minWidth = 726;

  /// Two copies need less room than the three-tile layout: the sheet hugs them.
  static const double minWidthTwo = 560;

  /// The page behind the sheet dims to .58 (REVIEW-FRESH-R3).
  static const Color dim = Color(0x94050608);

  /// What the sheet's "On this TV" row says for [o]: whether this TV decodes its video as it is, or the server has
  /// to convert it. Null while the TV's decoders are not known (nothing is claimed then).
  static String? onThisTv(NgVersionOption o, Translations$ng$s3c$detail$en s) {
    final codec = o.version?.videoCodec;
    if (codec == null || codec.isEmpty) return null;
    if (VideoDecodeCapabilities.videoEngine == 'mpv' && RuntimePlaybackCapabilities.videoDecoders == null) return null;
    return VideoDecodeCapabilities.sourceDecoderUnavailable(codec) ? s.onThisTvConverted : s.onThisTvDirect;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3c.detail;
    final canvas = MediaQuery.sizeOf(context);
    final maxWidth = canvas.width - 2 * NgKit.surfaceInsetX;
    final n = math.max(1, options.length);
    final wanted = columnsLeft + n * fullPitch + 14;
    final width = math.min(maxWidth, math.max(n <= 2 ? minWidthTwo : minWidth, wanted));
    final pitch = ((width - columnsLeft - 14) / n).clamp(168.0, fullPitch).toDouble();
    final rows = _rows(context, s);
    final footer = (whenPlay == null ? 0 : 53) + (options.any((o) => o.stereo3d) ? 68 : 36);
    final spacing = math.min(rowPitch, (canvas.height - rulesTop - footer) / math.max(1, rows.length));
    final start = options.indexWhere((o) => o.key == focusKey);
    final single = options.length == 1;
    final valueStyle = NgKit.text(13, 18, tokens.textPrimary, weight: FontWeight.w500, tabular: true);
    // Values that are the same on every copy step back; the ones that tell the copies apart stand out.
    final sameStyle = NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500, tabular: true);
    final labelStyle = NgKit.text(13, 18, tokens.textTertiary, weight: FontWeight.w500);
    final hairline = const Color(0x12F5F7FA);
    return Stack(
      children: [
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: width,
          child: NgSurfaceBox(
            sheet: true,
            over: NgSurfaceOver.page,
            child: Stack(
              children: [
                Positioned(
                  left: labelLeft,
                  top: 16,
                  right: 22,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      NgPanelTitle(s.compareTitle),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          [item.displayTitle, s.copiesOneTitle(n: options.length)].join(NgCaptions.separator),
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final (r, row) in rows.indexed) ...[
                  Positioned(
                    left: 14,
                    right: 14,
                    top: rulesTop + r * spacing,
                    height: 1,
                    child: ColoredBox(color: hairline),
                  ),
                  Positioned(
                    left: labelLeft,
                    top: rulesTop + r * spacing + 5,
                    width: columnsLeft - labelLeft - 6,
                    child: Text(
                      row.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                      style: labelStyle,
                    ),
                  ),
                ],
                Positioned(
                  left: columnsLeft - 6,
                  right: 14,
                  top: tilesTop - 8,
                  height: rulesTop - tilesTop + 8 + rows.length * spacing,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: pitch * n + 6,
                      child: Stack(
                        children: [
                          for (final (i, o) in options.indexed)
                            Positioned(
                              left: 6 + i * pitch,
                              top: 8,
                              child: Builder(
                                builder: (context) {
                                  final labels = ngTileLabels(
                                    o,
                                    single: single,
                                    resume: o.progress != null,
                                    // Picture and source already have their own rows below these narrower tiles.
                                    sharedResolution: false,
                                  );
                                  return NgPlayTile(
                                    key: ValueKey('ng-compare-${o.key}'),
                                    title: labels.title,
                                    subtitle: labels.subtitle,
                                    tag: labels.tag,
                                    stereo3d: o.stereo3d,
                                    resume: o.progress,
                                    width: pitch - 12,
                                    autofocus: i == (start < 0 ? 0 : start),
                                    onPressed: () => onPlay(o),
                                  );
                                },
                              ),
                            ),
                          for (final (r, row) in rows.indexed)
                            for (final (i, v) in row.values.indexed)
                              Positioned(
                                left: 8 + i * pitch,
                                top: rulesTop - tilesTop + 8 + r * spacing + 5,
                                width: pitch - 8,
                                child: Text(
                                  v,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: row.values.toSet().length == 1 && row.values.length > 1
                                      ? sameStyle
                                      : valueStyle,
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  top: rulesTop + rows.length * spacing,
                  height: 1,
                  child: ColoredBox(color: hairline),
                ),
                if (whenPlay != null)
                  Positioned(
                    left: 14,
                    right: 14,
                    top: rulesTop + rows.length * spacing + 9,
                    child: _WhenPlayRow(whenPlay: whenPlay!),
                  ),
                if (options.any((o) => o.stereo3d))
                  Positioned(
                    left: labelLeft,
                    right: 22,
                    bottom: 44,
                    child: Text(s.compareHint, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
                  ),
                Positioned(left: labelLeft, bottom: 15, child: NgKeyHints(ngBackCloses())),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The fact rows; a row whose values are all unknown is left out.
  List<({String label, List<String> values})> _rows(BuildContext context, Translations$ng$s3c$detail$en s) {
    String v(String? x) => x == null || x.isEmpty ? '–' : x;
    final rows = <({String label, List<String> values})>[
      (
        label: t.rateSheet.server,
        values: [for (final o in options) copyServerName(context, o.copy) ?? t.downloads.syncRuleUnknownServer],
      ),
      (label: s.rowVideo, values: [for (final o in options) v(_video(o))]),
      (label: s.rowPicture, values: [for (final o in options) v(ngRangeWord(o.format, o.version))]),
      (label: s.rowAudio, values: [for (final o in options) v(_audio(o.version))]),
      (label: s.rowAudioTracks, values: [for (final o in options) v(_count(o.version, MediaStreamKind.audio))]),
      (label: s.rowSubtitles, values: [for (final o in options) v(_subtitles(o.version, s))]),
      (label: s.rowEdition, values: [for (final o in options) v(o.edition)]),
      (label: s.rowLength, values: [for (final o in options) v(ngDuration(o.copy.durationMs))]),
      (label: s.rowSource, values: [for (final o in options) v(_source(o.source))]),
      (label: s.rowSize, values: [for (final o in options) v(_size(o.version))]),
      (label: s.rowLibrary, values: [for (final o in options) v(o.copy.libraryTitle?.trim())]),
      (label: s.rowOnThisTv, values: [for (final o in options) v(onThisTv(o, s))]),
    ];
    return [
      for (final r in rows)
        // A Library row only earns its place when it tells the copies apart.
        if (r.values.any((x) => x != '–') && (r.label != s.rowLibrary || r.values.toSet().length > 1)) r,
    ];
  }

  static Iterable<MediaStream> _streams(MediaVersion? version, MediaStreamKind kind) sync* {
    if (version == null) return;
    for (final part in version.parts) {
      for (final stream in part.streams) {
        if (stream.kind == kind) yield stream;
      }
    }
  }

  static String? _video(NgVersionOption o) {
    final res = o.resolutionWord;
    final codec = switch ((o.version?.videoCodec ?? '').toLowerCase()) {
      'hevc' || 'h265' => 'HEVC',
      'h264' || 'avc' => 'H.264',
      'av1' => 'AV1',
      'vp9' => 'VP9',
      'mpeg2video' => 'MPEG-2',
      '' => null,
      final other => other.toUpperCase(),
    };
    final picture = o.stereo3d && res != null ? '$res ${_stereoLayout(o.version) ?? '3D'}' : res;
    return [?picture, ?codec].join(NgCaptions.separator);
  }

  /// "side by side" or "top and bottom" from the file name of a 3D copy.
  static String? _stereoLayout(MediaVersion? version) {
    final name = [for (final p in version?.parts ?? const []) p.file ?? ''].join(' ').toLowerCase();
    if (RegExp(r'(h?sbs|side.by.side)').hasMatch(name)) return t.ng.s3c.detail.sideBySide;
    if (RegExp(r'(h?ou|h?tab|top.and.bottom|over.under)').hasMatch(name)) return t.ng.s3c.detail.topBottom;
    return null;
  }

  /// The main sound in full codec words ("English · TrueHD Atmos 7.1", "English · DD+ Atmos 5.1").
  static String? _audio(MediaVersion? version) {
    if (version == null) return null;
    final audio = _streams(version, MediaStreamKind.audio).toList();
    if (audio.isEmpty) return null;
    final main = audio.firstWhere((x) => x.isDefault, orElse: () => audio.first);
    final text = [main.codec, main.title, main.displayTitle].whereType<String>().join(' ').toLowerCase();
    final codec = switch ((main.codec ?? '').toLowerCase()) {
      'truehd' => 'TrueHD',
      'eac3' => 'DD+',
      'ac3' => 'DD',
      'dca' || 'dts' => text.contains('ma') ? 'DTS-HD MA' : 'DTS',
      'aac' => 'AAC',
      'flac' => 'FLAC',
      'opus' => 'Opus',
      'mp3' => 'MP3',
      'pcm' => 'PCM',
      '' => null,
      final other => other.toUpperCase(),
    };
    final object = text.contains('atmos')
        ? 'Atmos'
        : (text.contains('dts:x') || text.contains('dts-x'))
        ? 'DTS:X'
        : null;
    final sound = [?codec, ?object, ?ngChannelsWord(main.channels)].join(' ');
    return [?main.language, if (sound.isNotEmpty) sound].join(NgCaptions.separator);
  }

  static String? _count(MediaVersion? version, MediaStreamKind kind) {
    final n = _streams(version, kind).length;
    return n == 0 ? null : '$n';
  }

  static String? _subtitles(MediaVersion? version, Translations$ng$s3c$detail$en s) {
    final languages = {for (final x in _streams(version, MediaStreamKind.subtitle)) x.languageCode ?? x.language ?? ''}
      ..remove('');
    final n = languages.length;
    if (n == 0) return null;
    return s.languages(n: n);
  }

  static String? _source(NgSourceKind? kind) => switch (kind) {
    NgSourceKind.remux => 'Remux',
    NgSourceKind.web => 'WEB',
    NgSourceKind.disc => 'Blu-ray',
    null => null,
  };

  static String? _size(MediaVersion? version) {
    if (version == null) return null;
    final bytes = version.parts.fold<int>(0, (sum, p) => sum + (p.sizeBytes ?? 0));
    final size = bytes <= 0 ? null : '${(bytes / 1e9).toStringAsFixed(1)} GB';
    final bitrate = version.bitrate == null || version.bitrate! <= 0
        ? null
        : '${(version.bitrate! / 1000).round()} Mbps';
    return [?size, ?bitrate].join(NgCaptions.separator);
  }
}

class _WhenPlayRow extends StatefulWidget {
  const _WhenPlayRow({required this.whenPlay});

  final NgWhenPlay whenPlay;

  @override
  State<_WhenPlayRow> createState() => _WhenPlayRowState();
}

class _WhenPlayRowState extends State<_WhenPlayRow> {
  late String _value = widget.whenPlay.value;

  @override
  Widget build(BuildContext context) => NgRow(
    key: const ValueKey('ng-compare-when-play'),
    label: t.ng.s3c.detail.whenPlay,
    end: NgRowEnd.value(_value),
    onPressed: () async {
      final now = await widget.whenPlay.onPressed(context);
      if (now != null && mounted) setState(() => _value = now);
    },
  );
}
