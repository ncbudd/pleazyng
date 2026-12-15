import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../focus/back_press.dart';
import '../../../focus/dpad_navigator.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_pressable.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';
import '../../../i18n/strings.g.dart';

/// Every user-facing string of the player extras (ply-03, ply-04, ply-06, ply-07), in English. To be moved to
/// i18n.
abstract final class NgExtrasStrings {
  // ply-03 playback details.
  static String get playbackDetails => t.ng.s3c.player.extras.playbackDetails;

  // ply-04 timing bar.
  static String get keyLeftRight => t.ng.s3c.player.extras.keyLeftRight;
  static String get timingSteps => t.ng.s3c.player.extras.timingSteps;
  static String get keyOk => t.ng.s3c.player.extras.keyOk;
  static String get resetsToZero => t.ng.s3c.player.extras.resetsToZero;
  static String get keyBack => t.ng.s3c.player.extras.keyBack;
  static String get closes => t.ng.s3c.player.extras.closes;

  /// "+0.35 s" / "-0.10 s" / "0.00 s".
  static String timingValue(Duration value) {
    final ms = value.inMilliseconds;
    final abs = ms.abs();
    final text = '${abs ~/ 1000}.${((abs % 1000) ~/ 10).toString().padLeft(2, '0')} s';
    if (ms == 0) return text;
    return ms > 0 ? '+$text' : '-$text';
  }

  /// What a screen reader says for the value box: "Subtitle timing, +0.25 s".
  static String timingLabel(String title, String value) =>
      t.ng.s3c.player.extras.timingLabel(title: title, value: value);

  // ply-06 stream picker.
  static String get filterAll => t.ng.s3c.player.extras.filterAll;
  static String get filterReady => t.ng.s3c.player.extras.filterReady;
  static String get filter4k => t.ng.s3c.player.extras.filter4k;
  static String get filterHd => t.ng.s3c.player.extras.filterHd;

  /// A filter chip with its count: "Ready now 6".
  static String filter(String name, int count) => t.ng.s3c.player.extras.filter(count: count, name: name);
  static String get ready => t.ng.s3c.player.extras.ready;
  static String get notReady => t.ng.s3c.player.extras.notReady;

  /// Line 2 of a stream row: "Dolby Atmos 7.1 · 48 GB · Real-Debrid · Ready".
  static String streamLine(String sound, String size, String source, {required bool isReady}) => [
    for (final part in [sound, size, source])
      if (part.isNotEmpty) part,
    isReady ? ready : notReady,
  ].join(' · ');
  static String get noStreams => t.ng.s3c.player.extras.noStreams;
  static String get plays => t.ng.s3c.player.extras.plays;
  static String get keyHoldOk => t.ng.s3c.player.extras.keyHoldOk;
  static String get streamMore => t.ng.s3c.player.extras.streamMore;

  // ply-07 mini player.
  static String get play => t.ng.s3c.player.extras.play;
  static String get pause => t.ng.s3c.player.extras.pause;
  static String get next => t.ng.s3c.player.extras.next;

  /// The cover's name for a screen reader: "Now playing, Be at Peace with Yourself".
  static String nowPlaying(String title) => t.ng.s3c.player.extras.nowPlaying(title: title);
}

bool _isLeft(LogicalKeyboardKey key) => key == LogicalKeyboardKey.arrowLeft;
bool _isRight(LogicalKeyboardKey key) => key == LogicalKeyboardKey.arrowRight;
bool _isUp(LogicalKeyboardKey key) => key == LogicalKeyboardKey.arrowUp;
bool _isDown(LogicalKeyboardKey key) => key == LogicalKeyboardKey.arrowDown;

// ---------------------------------------------------------------------------------------------------------------
// 1. Playback details (S3 ply-03)
// ---------------------------------------------------------------------------------------------------------------

/// The eight labelled lines of the playback details panel, as on ply-03: Video, Colour, Audio, Speed, Buffer,
/// Dropped frames, Decoder, From. Each is a (label, value) pair; the adapter writes both.
@immutable
class NgPlaybackStats {
  const NgPlaybackStats({required this.lines});

  final List<(String label, String value)> lines;
}

// ignore: unused-code
/// The playback details panel (ply-03): opaque, x 48 to 398, y 27 to 277; label at y 43; eight lines 12/16 from
/// y 68 at a 24 pitch (name 96 wide in t3, value t1). Never focusable; the film keeps playing. It fills its
/// parent and keeps the board's left and top numbers.
class NgStatsPanel extends StatelessWidget {
  const NgStatsPanel({super.key, required this.stats});

  final ValueListenable<NgPlaybackStats> stats;

  static const double left = 48;
  static const double top = 27;
  static const double width = 350;
  static const double height = 250;
  static const double _inset = 20;
  static const double _labelTop = 16; // y 43
  static const double _linesTop = 41; // y 68
  static const double _pitch = 24;
  static const double _nameWidth = 96;
  static const int _maxLines = 8;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          height: height,
          child: ExcludeFocus(
            child: IgnorePointer(
              child: NgSurfaceBox(
                over: NgSurfaceOver.video,
                child: ValueListenableBuilder<NgPlaybackStats>(
                  valueListenable: stats,
                  builder: (context, value, _) {
                    final lines = value.lines.length > _maxLines ? value.lines.sublist(0, _maxLines) : value.lines;
                    return Stack(
                      children: [
                        Positioned(
                          left: _inset,
                          right: _inset,
                          top: _labelTop,
                          child: Text(
                            NgExtrasStrings.playbackDetails,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w600),
                          ),
                        ),
                        for (var i = 0; i < lines.length; i++)
                          Positioned(
                            left: _inset,
                            right: 16,
                            top: _linesTop + i * _pitch,
                            height: 16,
                            child: Row(
                              children: [
                                SizedBox(
                                  width: _nameWidth,
                                  child: Text(
                                    lines[i].$1,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                    style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    lines[i].$2,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                    style: NgKit.text(
                                      12,
                                      16,
                                      tokens.textPrimary,
                                      weight: FontWeight.w500,
                                      tabular: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// 2. Timing bar (S3 ply-04, S3-KIT §2.22)
// ---------------------------------------------------------------------------------------------------------------

/// The subtitle / audio timing bar: an opaque panel 500 x 84 at y 14, centred on the canvas; icon and [title]
/// at y 22, the value in a ringed box between two chevron marks on the right, hints at y 68; a sample subtitle
/// line 88 up from the canvas bottom. The value box is the only stop and is in adjust mode: Left/Right change
/// by 0.05 s (a held key by 0.5 s), OK resets to 0, Back or Down closes and keeps the value (the change is
/// heard at once, so there is nothing to cancel).
class NgTimingBar extends StatefulWidget {
  const NgTimingBar({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    required this.onClose,
    this.sampleLine,
  });

  final String title;
  final Duration value;
  final ValueChanged<Duration> onChanged;
  final VoidCallback onClose;

  /// A subtitle line shown where subtitles sit, so the change can be judged.
  final String? sampleLine;

  static const double width = 500;
  static const double height = 84;
  static const double top = 14;

  /// The sample line's top is this far up from the canvas bottom (540 - 452).
  static const double sampleUp = 88;
  static const Duration step = Duration(milliseconds: 50);
  static const Duration heldStep = Duration(milliseconds: 500);

  @override
  State<NgTimingBar> createState() => _NgTimingBarState();
}

class _NgTimingBarState extends State<NgTimingBar> {
  final FocusNode _valueNode = FocusNode(debugLabel: 'ng-timing-value');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _valueNode.canRequestFocus) _valueNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _valueNode.dispose();
    super.dispose();
  }

  /// Runs before the box's own OK handling: arrows adjust, Back and Down close, OK is left to the box.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (_isLeft(key) || _isRight(key)) {
      if (event is KeyUpEvent) return KeyEventResult.handled;
      final by = event is KeyRepeatEvent ? NgTimingBar.heldStep : NgTimingBar.step;
      widget.onChanged(widget.value + (_isRight(key) ? by : -by));
      return KeyEventResult.handled;
    }
    if (_isUp(key)) return KeyEventResult.handled;
    if (_isDown(key) || key.isBackKey) {
      if (event is KeyDownEvent) widget.onClose();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _reset() {
    if (widget.value != Duration.zero) widget.onChanged(Duration.zero);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final tokens = NgTokens.of(context);
      final valueText = NgExtrasStrings.timingValue(widget.value);
      final sample = widget.sampleLine;
      return Stack(
        children: [
          Positioned(
            left: (size.width - NgTimingBar.width) / 2,
            top: NgTimingBar.top,
            width: NgTimingBar.width,
            height: NgTimingBar.height,
            child: NgSurfaceBox(
              over: NgSurfaceOver.video,
              child: Stack(
                children: [
                  // Icon and title at y 22; the value box and its marks share the row's centre line (y 42).
                  Positioned(
                    left: 21,
                    right: 21,
                    top: 8,
                    height: 40,
                    child: Row(
                      children: [
                        NgGlyph('sub', size: 16, color: tokens.textPrimary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            widget.title,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: NgKit.text(16, 20, tokens.textPrimary, weight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Marks, not buttons.
                        NgGlyph('left', size: 16, color: tokens.textTertiary),
                        const SizedBox(width: 10),
                        NgPressable(
                          focusNode: _valueNode,
                          onKeyEvent: _onKey,
                          onPressed: _reset,
                          semanticLabel: NgExtrasStrings.timingLabel(widget.title, valueText),
                          builder: (context, state) => NgBox(
                            height: 36,
                            constraints: const BoxConstraints(minWidth: 72),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            alignment: Alignment.center,
                            decoration: ShapeDecoration(
                              color: ngControlFill(state, tokens: tokens, rest: tokens.restFill),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: state.ringed
                                    ? BorderSide(
                                        color: tokens.accent,
                                        width: 2.5,
                                        strokeAlign: BorderSide.strokeAlignOutside,
                                      )
                                    : BorderSide(color: tokens.innerLine),
                              ),
                              shadows: state.focused && !state.pressed ? NgKit.lift : const [],
                            ),
                            child: Text(
                              valueText,
                              maxLines: 1,
                              softWrap: false,
                              style: NgKit.text(15, 20, tokens.textPrimary, weight: FontWeight.w700, tabular: true),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        NgGlyph('chev', size: 16, color: tokens.textTertiary),
                      ],
                    ),
                  ),
                  // Hints at y 68.
                  Positioned(
                    left: 21,
                    top: 54,
                    child: NgKeyHints([
                      (NgExtrasStrings.keyLeftRight, NgExtrasStrings.timingSteps),
                      (NgExtrasStrings.keyOk, NgExtrasStrings.resetsToZero),
                      (NgExtrasStrings.keyBack, NgExtrasStrings.closes),
                    ]),
                  ),
                ],
              ),
            ),
          ),
          if (sample != null && sample.isNotEmpty)
            Positioned(
              left: NgKit.safeLeft,
              right: NgKit.safeLeft,
              top: size.height - NgTimingBar.sampleUp,
              child: IgnorePointer(
                child: Text(
                  sample,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w600).copyWith(
                    shadows: const [
                      Shadow(color: Color(0xE6000000), offset: Offset(0, 1), blurRadius: 3),
                      Shadow(color: Color(0x99000000), blurRadius: 8),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

// ---------------------------------------------------------------------------------------------------------------
// 3. Stream picker (S3 ply-06)
// ---------------------------------------------------------------------------------------------------------------

/// One way to play a title from an add-on: [title] "4K · Dolby Vision", [sound] "Dolby Atmos 7.1", [size]
/// "48 GB", [source] "Real-Debrid".
@immutable
class NgStreamOption {
  const NgStreamOption({
    required this.id,
    required this.title,
    required this.sound,
    required this.size,
    required this.source,
    this.ready = true,
    this.stereo3d = false,
  });

  final String id;
  final String title;
  final String sound;
  final String size;
  final String source;

  /// Ready now, or the source needs a few minutes first.
  final bool ready;
  final bool stereo3d;

  /// The first word of [title], which TV-SPEC §5 fixes as the resolution: "4K", "1080p", "720p", "SD".
  String get resolution {
    final text = title.trimLeft();
    final end = text.indexOf(' ');
    return end < 0 ? text : text.substring(0, end);
  }
}

enum _StreamFilter { all, ready, uhd, hd }

/// The stream picker (ply-06): an opaque side panel 500 wide, right edge 36 from the canvas right, 14 from top
/// and bottom; title at (448, 30), one line at y 58, filter chips at y 84, two-line rows from y 124 at a 58
/// pitch, hints 47 up from the canvas bottom. Focus starts on the first ready row that is not 3D; Up from the
/// first row reaches the chips; 3D rows are listed last and never take the starting focus; OK plays; Hold OK,
/// the Menu key or Right calls [onMore]; Back closes.
class NgStreamPicker extends StatefulWidget {
  const NgStreamPicker({
    super.key,
    required this.title,
    this.subtitle,
    required this.options,
    required this.onPlay,
    required this.onClose,
    this.onMore,
  });

  final String title;
  final String? subtitle;

  /// Best first; the picker only moves 3D rows to the end.
  final List<NgStreamOption> options;
  final ValueChanged<NgStreamOption> onPlay;
  final VoidCallback onClose;

  /// Subtitles, copy the link.
  final ValueChanged<NgStreamOption>? onMore;

  static const double width = 500;

  @override
  State<NgStreamPicker> createState() => _NgStreamPickerState();
}

class _NgStreamPickerState extends State<NgStreamPicker> {
  // Nodes live as long as the picker (as the Tracks sheet).
  final Map<String, FocusNode> _rowNodes = {};
  final Map<_StreamFilter, FocusNode> _chipNodes = {
    for (final f in _StreamFilter.values) f: FocusNode(debugLabel: 'ng-streams-chip-${f.name}'),
  };
  _StreamFilter _filter = _StreamFilter.all;
  String? _lastRowId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final start = _start(_shown());
      _focusFirst([if (start != null) _row(start.id), _chipNodes[_filter]]);
    });
  }

  @override
  void didUpdateWidget(NgStreamPicker old) {
    super.didUpdateWidget(old);
    if (_filter != _StreamFilter.all && _count(_filter) == 0) _filter = _StreamFilter.all;
  }

  @override
  void dispose() {
    for (final n in _rowNodes.values) {
      n.dispose();
    }
    for (final n in _chipNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  FocusNode _row(String id) => _rowNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ng-streams-row-$id'));

  /// The caller's order with 3D last.
  List<NgStreamOption> _ordered() => [
    for (final o in widget.options)
      if (!o.stereo3d) o,
    for (final o in widget.options)
      if (o.stereo3d) o,
  ];

  static bool _matches(NgStreamOption o, _StreamFilter f) => switch (f) {
    _StreamFilter.all => true,
    _StreamFilter.ready => o.ready,
    _StreamFilter.uhd => o.resolution == '4K',
    _StreamFilter.hd => o.resolution == '1080p' || o.resolution == '720p',
  };

  int _count(_StreamFilter f) => widget.options.where((o) => _matches(o, f)).length;

  List<NgStreamOption> _shown() => [
    for (final o in _ordered())
      if (_matches(o, _filter)) o,
  ];

  /// The best stream that is ready now and not 3D; else the first that is not 3D; never 3D.
  static NgStreamOption? _start(List<NgStreamOption> shown) =>
      shown.where((o) => o.ready && !o.stereo3d).firstOrNull ?? shown.where((o) => !o.stereo3d).firstOrNull;

  /// Focuses the first candidate that is on screen.
  void _focusFirst(Iterable<FocusNode?> candidates) {
    for (final n in candidates) {
      if (n != null && n.context != null && n.canRequestFocus) {
        n.requestFocus();
        return;
      }
    }
  }

  void _enterRows() {
    final shown = _shown();
    if (shown.isEmpty) return;
    final last = _lastRowId;
    final start = _start(shown);
    _focusFirst([
      if (last != null && shown.any((o) => o.id == last)) _rowNodes[last],
      if (start != null) _row(start.id),
      for (final o in shown) _row(o.id),
    ]);
  }

  /// Up/Down through the rows; Up from the first row: the chips. No wrap; Left/Right do nothing here (a row
  /// with [NgStreamPicker.onMore] takes Right itself).
  KeyEventResult _onRowsKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (_isLeft(key) || _isRight(key)) return KeyEventResult.handled;
    final up = _isUp(key);
    if (!up && !_isDown(key)) return KeyEventResult.ignored;
    if (event is KeyUpEvent) return KeyEventResult.handled;
    final shown = _shown();
    final focus = FocusManager.instance.primaryFocus;
    final i = shown.indexWhere((o) => _rowNodes[o.id] == focus);
    if (i < 0) return KeyEventResult.handled;
    if (up && i == 0) {
      if (event is KeyDownEvent) _focusFirst([_chipNodes[_filter], _chipNodes[_StreamFilter.all]]);
      return KeyEventResult.handled;
    }
    final j = i + (up ? -1 : 1);
    if (j < shown.length) _focusFirst([_row(shown[j].id)]);
    return KeyEventResult.handled;
  }

  /// Left/Right along the chips (no wrap), Down into the rows, Up nothing.
  KeyEventResult _onChipsKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (_isUp(key)) return KeyEventResult.handled;
    if (_isDown(key)) {
      if (event is KeyDownEvent) _enterRows();
      return KeyEventResult.handled;
    }
    if (_isLeft(key) || _isRight(key)) {
      if (event is KeyDownEvent) {
        final stops = [
          for (final f in _StreamFilter.values)
            if (_chipNodes[f]!.canRequestFocus && _chipNodes[f]!.context != null) f,
        ];
        final i = stops.indexWhere((f) => _chipNodes[f]!.hasFocus);
        final j = i + (_isLeft(key) ? -1 : 1);
        if (i >= 0 && j >= 0 && j < stops.length) _chipNodes[stops[j]]!.requestFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  final BackPressGate _backGate = BackPressGate();

  KeyEventResult _onPanelKey(FocusNode node, KeyEvent event) {
    if (!event.logicalKey.isBackKey) return KeyEventResult.ignored;
    return _backGate.handle(event, widget.onClose);
  }

  Widget _chip(_StreamFilter f) {
    final name = switch (f) {
      _StreamFilter.all => NgExtrasStrings.filterAll,
      _StreamFilter.ready => NgExtrasStrings.filterReady,
      _StreamFilter.uhd => NgExtrasStrings.filter4k,
      _StreamFilter.hd => NgExtrasStrings.filterHd,
    };
    final count = _count(f);
    return NgChip(
      key: ValueKey('ng-streams-chip-${f.name}'),
      label: NgExtrasStrings.filter(name, count),
      chosen: f == _filter,
      // A filter with nothing behind it is skipped by the D-pad.
      enabled: f == _StreamFilter.all || count > 0,
      focusNode: _chipNodes[f],
      onPressed: () {
        if (f != _filter) setState(() => _filter = f);
      },
    );
  }

  Widget _rowFor(NgStreamOption o) {
    final more = widget.onMore;
    return NgRow(
      key: ValueKey('ng-streams-row-${o.id}'),
      label: o.title,
      caption: NgExtrasStrings.streamLine(o.sound, o.size, o.source, isReady: o.ready),
      focusNode: _row(o.id),
      onFocusChange: (focused) {
        if (focused) _lastRowId = o.id;
      },
      onMenu: more == null ? null : () => more(o),
      onPressed: () => widget.onPlay(o),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final shown = _shown();
    final subtitle = widget.subtitle;
    return Stack(
      children: [
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: NgStreamPicker.width,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onPanelKey,
            child: NgSurfaceBox(
              sheet: true,
              over: NgSurfaceOver.video,
              child: Stack(
                children: [
                  // Title at (448, 30): 24 in, 16 down.
                  Positioned(left: 24, right: 24, top: 16, child: NgPanelTitle(widget.title)),
                  // One line at y 58.
                  if (subtitle != null && subtitle.isNotEmpty)
                    Positioned(
                      left: 24,
                      right: 24,
                      top: 44,
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500, tabular: true),
                      ),
                    ),
                  // Filter chips at y 84, 8 apart.
                  Positioned(
                    left: 24,
                    right: 24,
                    top: 70,
                    height: 28,
                    child: Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onKeyEvent: _onChipsKey,
                      child: Row(
                        children: [
                          for (final f in _StreamFilter.values) ...[
                            if (f != _StreamFilter.all) const SizedBox(width: 8),
                            _chip(f),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // Two-line rows from y 124 at a 58 pitch (54 + 4); the list scrolls with the focus.
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 110,
                    bottom: 44,
                    child: shown.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.only(left: 12, top: 8),
                            child: Text(
                              NgExtrasStrings.noStreams,
                              style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500),
                            ),
                          )
                        : Focus(
                            canRequestFocus: false,
                            skipTraversal: true,
                            onKeyEvent: _onRowsKey,
                            child: NgSheetList(
                              fadeColor: NgKit.playerSurface,
                              gap: 4,
                              children: [for (final o in shown) _rowFor(o)],
                            ),
                          ),
                  ),
                  // Hints at y 493 on the board: the cap box ends 15 above the panel's bottom.
                  Positioned(
                    left: 24,
                    bottom: 15,
                    child: NgKeyHints([
                      (NgExtrasStrings.keyOk, NgExtrasStrings.plays),
                      if (widget.onMore != null) (NgExtrasStrings.keyHoldOk, NgExtrasStrings.streamMore),
                      (NgExtrasStrings.keyBack, NgExtrasStrings.closes),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// 4. Mini player (S3 ply-07)
// ---------------------------------------------------------------------------------------------------------------

/// The mini player bar (ply-07): opaque, 420 x 64, radius 20; cover 48, title 14/700, artist line, Play/Pause
/// and Next (40) at the right, a 2 dp progress line along the bottom. Three stops left to right: the cover (OK
/// opens Now playing), Play/Pause, Next. It never takes focus by itself; Up and Back are left to the page.
/// Place it with [positioned].
class NgMiniPlayer extends StatefulWidget {
  const NgMiniPlayer({
    super.key,
    required this.title,
    required this.artist,
    this.coverPath,
    required this.playing,
    required this.progress,
    required this.onPlayPause,
    required this.onNext,
    required this.onOpen,
    this.image,
  });

  final String title;
  final String artist;
  final String? coverPath;
  final bool playing;

  /// 0 to 1.
  final double progress;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;

  /// OK on the cover: Now playing.
  final VoidCallback onOpen;

  /// Builds the cover for a server image path.
  final Widget Function(BuildContext context, String path)? image;

  /// The board: x 492 to 912, y 440 to 504 on 960 x 540.
  static const double width = 420;
  static const double height = 64;
  static const double marginRight = 48;
  static const double marginBottom = 36;

  /// Anchors [bar] to the right and bottom of [canvas] with the board's margins, for the caller's Stack.
  static Widget positioned(BuildContext context, Size canvas, Widget bar) => Positioned(
    left: canvas.width - marginRight - width,
    top: canvas.height - marginBottom - height,
    width: width,
    height: height,
    child: bar,
  );

  @override
  State<NgMiniPlayer> createState() => _NgMiniPlayerState();
}

class _NgMiniPlayerState extends State<NgMiniPlayer> {
  final FocusNode _coverNode = FocusNode(debugLabel: 'ng-mini-cover');
  final FocusNode _playNode = FocusNode(debugLabel: 'ng-mini-play');
  final FocusNode _nextNode = FocusNode(debugLabel: 'ng-mini-next');

  @override
  void dispose() {
    _coverNode.dispose();
    _playNode.dispose();
    _nextNode.dispose();
    super.dispose();
  }

  /// Left/Right between the three stops, no wrap. Everything else goes on to the page.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (!_isLeft(key) && !_isRight(key)) return KeyEventResult.ignored;
    final stops = [_coverNode, _playNode, _nextNode];
    final i = stops.indexWhere((n) => n.hasFocus);
    if (i < 0) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      final j = i + (_isLeft(key) ? -1 : 1);
      if (j >= 0 && j < stops.length) stops[j].requestFocus();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final path = widget.coverPath;
    final art = path == null || path.isEmpty ? null : widget.image?.call(context, path);
    final progress = widget.progress.isNaN ? 0.0 : widget.progress.clamp(0.0, 1.0).toDouble();
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: NgBox(
        width: NgMiniPlayer.width,
        height: NgMiniPlayer.height,
        decoration: ShapeDecoration(
          color: NgKit.playerSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: NgKit.surfaceLine),
          ),
          shadows: NgKit.surfaceShadow,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                // Cover 8 in; Next ends 36 from the bar's right edge (board: its centre is x 856).
                padding: const EdgeInsets.fromLTRB(8, 8, 36, 8),
                child: Row(
                  children: [
                    NgPressable(
                      focusNode: _coverNode,
                      onPressed: widget.onOpen,
                      semanticLabel: NgExtrasStrings.nowPlaying(widget.title),
                      builder: (context, state) => SizedBox.square(
                        dimension: 48,
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: tokens.placeholder,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: state.ringed
                                  ? BorderSide(
                                      color: tokens.accent,
                                      width: 2.5,
                                      strokeAlign: BorderSide.strokeAlignOutside,
                                    )
                                  : BorderSide.none,
                            ),
                            shadows: state.focused && !state.pressed ? NgKit.lift : const [],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ?art,
                                if (state.pressed) const ColoredBox(color: NgKit.pressedTint),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: NgKit.text(14, 18, tokens.textPrimary, weight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.artist,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: NgKit.text(12, 16, tokens.textSecondary, weight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    _MiniRoundButton(
                      icon: widget.playing ? 'pause' : 'play',
                      name: widget.playing ? NgExtrasStrings.pause : NgExtrasStrings.play,
                      focusNode: _playNode,
                      onPressed: widget.onPlayPause,
                    ),
                    const SizedBox(width: 6),
                    _MiniRoundButton(
                      icon: 'next',
                      name: NgExtrasStrings.next,
                      focusNode: _nextNode,
                      onPressed: widget.onNext,
                    ),
                  ],
                ),
              ),
            ),
            // The 2 dp progress line along the bottom, clear of the rounded corners.
            Positioned(
              left: 12,
              right: 12,
              bottom: 2,
              child: IgnorePointer(child: NgBar(fraction: progress, height: 2)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A 40 dp round button of the mini player: the kit icon button's circle, ring, scale and lift, without the
/// name under it (the bar is 64 tall and the board shows none); the name is the semantic label.
class _MiniRoundButton extends StatelessWidget {
  const _MiniRoundButton({required this.icon, required this.name, required this.focusNode, required this.onPressed});

  final String icon;
  final String name;
  final FocusNode focusNode;
  final VoidCallback onPressed;

  static const double size = 40;

  @override
  Widget build(BuildContext context) => NgPressable(
    focusNode: focusNode,
    onPressed: onPressed,
    semanticLabel: name,
    builder: (context, state) {
      final tokens = NgTokens.of(context);
      final lifted = state.focused && !state.pressed;
      return AnimatedScale(
        scale: lifted ? 1.08 : 1,
        duration: tokens.focusMove,
        curve: NgKit.ease,
        child: SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: ngControlFill(state, tokens: tokens, rest: tokens.restFill),
              shape: CircleBorder(
                side: state.ringed
                    ? BorderSide(color: tokens.accent, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside)
                    : BorderSide(color: tokens.innerLine),
              ),
              shadows: lifted ? NgKit.lift : const [],
            ),
            child: Center(child: NgGlyph(icon, size: 18, color: state.ringed ? tokens.accent : tokens.textPrimary)),
          ),
        ),
      );
    },
  );
}
