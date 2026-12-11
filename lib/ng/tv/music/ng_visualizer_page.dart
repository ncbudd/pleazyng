import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../widgets/music/music_visualizer.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_kit_theme.dart';
import '../theme/ng_tokens.dart';

/// Builds the live scene (Keith's `MusicVisualizer` with `showChrome: false`) for the page's controller.
typedef NgVisualizerScene = Widget Function(MusicVisualizerController controller);

/// The full-screen visualiser (`mus-10`): the scene fills the screen, the track sits in a pill at the bottom left and
/// the preset ("Preset: Aurora 3 of 40") in a pill at the bottom right. Left and Right step the preset, OK opens the
/// options (every command of Keith's control bar), Back leaves.
class NgVisualizerPage extends StatefulWidget {
  const NgVisualizerPage({
    super.key,
    required this.scene,
    required this.title,
    this.artist,
    this.cover,
    this.controller,
  });

  final NgVisualizerScene scene;
  final String title;
  final String? artist;

  /// The small cover in the track pill (already built by the caller).
  final Widget? cover;

  /// Tests pass a fixed controller; the app lets the page own one.
  final MusicVisualizerController? controller;

  @override
  State<NgVisualizerPage> createState() => _NgVisualizerPageState();
}

class _NgVisualizerPageState extends State<NgVisualizerPage> {
  late final MusicVisualizerController _c = widget.controller ?? MusicVisualizerController();
  final FocusNode _focus = FocusNode(debugLabel: 'ng-visualizer');

  @override
  void initState() {
    super.initState();
    _c.addListener(_changed);
  }

  @override
  void dispose() {
    _c.removeListener(_changed);
    if (widget.controller == null) _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _options() async {
    final m = t.visualizerUi;
    final pick = await showNgChoiceDialog<String>(
      context,
      title: m.visualizationOptions,
      options: [
        ('browse', m.browseAndDownloadPresets),
        ('original', m.originalScenes),
        ('lock', '${m.lockPreset}${_c.locked ? ' ✓' : ''}'),
        ('shuffle', '${m.shufflePresets}${_c.shuffle ? ' ✓' : ''}'),
        ('interval', m.changeEverySeconds(seconds: _c.intervalSeconds)),
        ('quality', '${m.lowerResolution}${_c.lowResolution ? ' ✓' : ''}'),
        ('retry', m.reloadPreset),
        ('diagnostics', m.playbackDetails),
      ],
      current: '',
    );
    if (pick == null || !mounted) return;
    if (pick == 'browse') {
      await _c.browse(context);
    } else {
      _c.option(pick);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final style = NgKit.text(15, 20, tokens.textPrimary, weight: FontWeight.w600);
    final sub = NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500);
    Widget pill(Widget child) => DecoratedBox(
      decoration: BoxDecoration(color: const Color(0xB3141210), borderRadius: BorderRadius.circular(999)),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: child),
    );
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
        final k = event.logicalKey;
        if (k == LogicalKeyboardKey.arrowLeft) {
          _c.step(-1);
        } else if (k == LogicalKeyboardKey.arrowRight) {
          _c.step(1);
        } else if (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter) {
          if (event is KeyDownEvent) unawaited(_options());
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: Material(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.scene(_c),
            Positioned(
              left: 48,
              bottom: 40,
              child: pill(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.cover != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(width: 36, height: 36, child: widget.cover),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title, style: style),
                        if ((widget.artist ?? '').isNotEmpty) Text(widget.artist!, style: sub),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 48,
              bottom: 40,
              child: pill(
                Text(
                  _c.count == 0
                      ? ''
                      : t.ng.b11.music.visualizerPreset(name: _c.presetName, n: _c.position, count: _c.count),
                  key: const ValueKey('ng-viz-preset'),
                  style: style,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
