import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../core/music/ng_sound_model.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_pressable.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';
import '../settings/ng_settings.dart' show ngSentenceCase;
import 'ng_music_form.dart';
import 'ng_sound_source.dart';

/// Opens the Music sound page (`mus-06`) over Keith's audio policy.
Future<void> showNgSound(BuildContext context, {NgSoundSource? source}) async {
  final owned = source == null;
  final data = source ?? AppNgSoundSource(context);
  unawaited(data.load());
  try {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => NgSoundPage(source: data)));
  } finally {
    if (owned && data is ChangeNotifier) (data as ChangeNotifier).dispose();
  }
}

enum _SoundTab { equaliser, output }

/// Music sound: the ten-band equaliser with its presets, the volume before it and the loudness leveling on the first
/// tab; the output, rates, caches, AutoEQ and the per-output curve (all of Keith's audio settings) on the second.
class NgSoundPage extends StatefulWidget {
  const NgSoundPage({super.key, required this.source});

  final NgSoundSource source;

  @override
  State<NgSoundPage> createState() => _NgSoundPageState();
}

class _NgSoundPageState extends State<NgSoundPage> {
  _SoundTab _tab = _SoundTab.equaliser;

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
  }

  @override
  void dispose() {
    widget.source.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final m = t.ng.b11.music;
    final s = widget.source;
    final snap = s.snapshot;
    return NgFormPage(
      name: 'music-sound',
      title: m.soundTitle,
      subtitle: snap.error ?? (snap.hasAudio ? null : m.soundNoAudio),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              NgTab(
                key: const ValueKey('ng-sound-tab-eq'),
                label: m.soundTabEq,
                chosen: _tab == _SoundTab.equaliser,
                onSelected: () => setState(() => _tab = _SoundTab.equaliser),
              ),
              const SizedBox(width: 18),
              NgTab(
                key: const ValueKey('ng-sound-tab-out'),
                label: m.soundTabOutput,
                chosen: _tab == _SoundTab.output,
                onSelected: () => setState(() => _tab = _SoundTab.output),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: NgSoundBody(source: s, tab: _tab == _SoundTab.equaliser ? NgSoundTab.equaliser : NgSoundTab.output),
          ),
          if (_tab == _SoundTab.equaliser) const NgSoundHints(),
          const SizedBox(height: 8),
          Row(
            children: [
              NgPill(
                key: const ValueKey('ng-sound-save'),
                label: snap.saved ? m.promptSaved : t.common.save,
                icon: snap.saved ? 'check' : null,
                busy: snap.busy,
                enabled: snap.hasAudio && !snap.busy,
                onPressed: () => unawaited(s.save()),
              ),
              const SizedBox(width: 10),
              NgPill(
                key: const ValueKey('ng-sound-preset'),
                label: ngSentenceCase(t.mpvConfig.saveAsPreset),
                enabled: snap.hasAudio && !snap.busy,
                onPressed: () => unawaited(_savePreset(context, s)),
              ),
              const SizedBox(width: 10),
              NgPill(
                key: const ValueKey('ng-sound-reset'),
                label: t.common.reset,
                enabled: !snap.busy,
                onPressed: s.reset,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _savePreset(BuildContext context, NgSoundSource source) async {
  final text = await showNgInputDialog(
    context,
    title: ngSentenceCase(t.mpvConfig.saveAsPreset),
    placeholder: t.mpvConfig.presetName,
  );
  if (text == null || text.trim().isEmpty) return;
  await source.save(presetName: text);
}

enum NgSoundTab { equaliser, output }

/// The equaliser's key hints, at the foot of the page and of the Settings pane.
class NgSoundHints extends StatelessWidget {
  const NgSoundHints({super.key});

  @override
  Widget build(BuildContext context) {
    final m = t.ng.b11.music;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 0, 6),
      child: NgKeyHints([(m.soundKeyBands, m.soundHintPick), (m.soundKeyAdjust, '1 dB')]),
    );
  }
}

/// The sound settings' content (the equaliser or the output and cache rows), shared by the full page and by the
/// Settings detail panels. With [settings] it lists in place (no scroll of its own) and ends with the save rows.
class NgSoundBody extends StatefulWidget {
  const NgSoundBody({super.key, required this.source, required this.tab, this.settings = false});

  final NgSoundSource source;
  final NgSoundTab tab;
  final bool settings;

  @override
  State<NgSoundBody> createState() => _NgSoundBodyState();
}

class _NgSoundBodyState extends State<NgSoundBody> {
  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
  }

  @override
  void dispose() {
    widget.source.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool _same(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > .01) return false;
    }
    return true;
  }

  String _levelLabel(String mode) => switch (mode) {
    'track' => t.common.mediaKind.track,
    'album' => t.common.mediaKind.album,
    'automatic' => t.settings.playbackBufferAuto,
    _ => t.common.off,
  };

  String _rateLabel(int rate) => rate == 0 ? t.settings.playbackBufferAuto : '$rate Hz';

  Future<void> _number(String title, int current, void Function(int) set) async {
    final text = await showNgInputDialog(context, title: title, initial: '$current', placeholder: '0');
    final n = text == null ? null : int.tryParse(text.trim());
    if (n != null) set(n);
  }

  Future<void> _pickLevel(NgSoundSnapshot snap) async {
    final mode = await showNgChoiceDialog<String>(
      context,
      title: t.musicExperience.normalization,
      options: [
        for (final m in ['track', 'album', 'automatic']) (m, _levelLabel(m)),
      ],
      current: snap.leveling,
    );
    if (mode != null) widget.source.setLeveling(mode);
  }

  Future<void> _pickRate(NgSoundSnapshot snap) async {
    final rate = await showNgChoiceDialog<int>(
      context,
      title: t.ng.b11.music.soundRate,
      options: [
        for (final r in [0, 44100, 48000, 88200, 96000, 176400, 192000]) (r, _rateLabel(r)),
      ],
      current: snap.sampleRate,
    );
    if (rate != null) widget.source.setSampleRate(rate);
  }

  Future<void> _pickOutput(NgSoundSnapshot snap) async {
    if (snap.outputs.length > 1) {
      final out = await showNgChoiceDialog<String>(
        context,
        title: t.videoSettings.audioOutput,
        options: [for (final e in snap.outputs.entries) (e.key, e.value)],
        current: snap.output,
      );
      if (out != null) widget.source.setOutput(out);
    } else {
      final text = await showNgInputDialog(
        context,
        title: t.videoSettings.audioOutput,
        initial: snap.output,
        required: false,
      );
      if (text != null) widget.source.setOutput(text);
    }
  }

  Future<void> _editGraphic(NgSoundSnapshot snap) async {
    final text = await showNgInputDialog(
      context,
      title: t.musicTools.autoEqGraphicEq,
      initial: snap.graphicEq,
      required: false,
    );
    if (text == null) return;
    widget.source.setGraphicEq(text);
    widget.source.applyGraphicEq();
  }

  List<Widget> _actionRows(NgSoundSnapshot snap) {
    final s = widget.source;
    final m = t.ng.b11.music;
    return [
      NgRow(
        key: const ValueKey('ng-sound-save'),
        label: snap.saved ? m.promptSaved : t.common.save,
        enabled: snap.hasAudio && !snap.busy,
        onPressed: () => unawaited(s.save()),
      ),
      NgRow(
        key: const ValueKey('ng-sound-preset'),
        label: ngSentenceCase(t.mpvConfig.saveAsPreset),
        enabled: snap.hasAudio && !snap.busy,
        onPressed: () => unawaited(_savePreset(context, s)),
      ),
      NgRow(key: const ValueKey('ng-sound-reset'), label: t.common.reset, enabled: !snap.busy, onPressed: s.reset),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final snap = widget.source.snapshot;
    final children = widget.tab == NgSoundTab.equaliser ? _equaliser(snap) : _output(snap);
    if (widget.settings) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...children, ..._actionRows(snap)]);
    }
    return NgSheetList(
      fadeColor: NgTokens.of(context).base,
      gap: widget.tab == NgSoundTab.equaliser ? 6 : 2,
      children: children,
    );
  }

  List<Widget> _equaliser(NgSoundSnapshot snap) {
    final m = t.ng.b11.music;
    final s = widget.source;
    final builtIns = {'flat': m.soundFlat, 'warm': m.soundWarm, 'speech': m.soundSpeech, 'bass': m.soundBass};
    String? chosenBuiltIn;
    for (final e in ngEqBuiltIns.entries) {
      if (_same(snap.bands, e.value)) chosenBuiltIn = e.key;
    }
    return [
      Padding(
        padding: const EdgeInsets.only(left: 6, top: 4),
        child: Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            for (final e in builtIns.entries)
              NgChip(
                key: ValueKey('ng-sound-preset-${e.key}'),
                label: e.value,
                chosen: chosenBuiltIn == e.key,
                autofocus: e.key == 'flat',
                onPressed: () => s.setBuiltIn(e.key),
              ),
            for (var i = 0; i < snap.presets.length; i++)
              NgChip(key: ValueKey('ng-sound-saved-$i'), label: snap.presets[i], onPressed: () => s.setSaved(i)),
            NgChip(
              key: const ValueKey('ng-sound-mine'),
              label: m.soundMine,
              chosen: chosenBuiltIn == null,
              onPressed: () {},
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: _EqBands(bands: snap.bands, onChanged: s.setBand, enabled: !snap.busy),
      ),
      NgSliderRow(
        key: const ValueKey('ng-sound-preamp'),
        label: m.soundPreamp,
        index: ((snap.preamp + 24) * 2).round().clamp(0, 48),
        count: 49,
        onChanged: (i) => s.setPreamp(i / 2 - 24),
        valueLabel: (i) {
          final v = i / 2 - 24;
          return '${v == v.roundToDouble() ? v.round() : v.toStringAsFixed(1)} dB';
        },
      ),
      NgSwitchRow(
        key: const ValueKey('ng-sound-loudness'),
        label: m.soundLoudness,
        value: snap.leveling != 'off',
        onChanged: (on) => s.setLeveling(on ? 'automatic' : 'off'),
      ),
      if (snap.leveling != 'off')
        NgRow(
          key: const ValueKey('ng-sound-level-mode'),
          label: t.musicExperience.normalization,
          end: NgRowEnd.value(_levelLabel(snap.leveling)),
          onPressed: () => unawaited(_pickLevel(snap)),
        ),
    ];
  }

  List<Widget> _output(NgSoundSnapshot snap) {
    final m = t.ng.b11.music;
    final s = widget.source;
    return [
      NgRow(
        key: const ValueKey('ng-sound-output'),
        label: t.videoSettings.audioOutput,
        end: NgRowEnd.value(snap.output),
        onPressed: () => unawaited(_pickOutput(snap)),
      ),
      if (snap.hasAudio)
        NgRow(
          key: const ValueKey('ng-sound-devices'),
          label: m.soundOutputDevices,
          end: NgRowEnd.chevron(),
          onPressed: () => unawaited(s.openOutputPanel(context)),
        ),
      NgRow(
        key: const ValueKey('ng-sound-rate'),
        label: m.soundRate,
        end: NgRowEnd.value(_rateLabel(snap.sampleRate)),
        onPressed: () => unawaited(_pickRate(snap)),
      ),
      NgSwitchRow(
        key: const ValueKey('ng-sound-exclusive'),
        label: t.musicTools.exclusiveOutput,
        value: snap.exclusive,
        onChanged: s.setExclusive,
      ),
      NgRow(
        key: const ValueKey('ng-sound-cache'),
        label: t.settings.streamBufferSizeMiB(size: snap.cacheMiB),
        end: NgRowEnd.chevron(),
        onPressed: () =>
            unawaited(_number(t.settings.streamBufferSizeMiB(size: snap.cacheMiB), snap.cacheMiB, s.setCache)),
      ),
      NgRow(
        key: const ValueKey('ng-sound-prefetch'),
        label: t.performanceOverlay.cacheLimitMiB(size: snap.prefetchMiB),
        end: NgRowEnd.chevron(),
        onPressed: () => unawaited(
          _number(t.performanceOverlay.cacheLimitMiB(size: snap.prefetchMiB), snap.prefetchMiB, s.setPrefetch),
        ),
      ),
      NgSwitchRow(
        key: const ValueKey('ng-sound-wifi'),
        label: t.settings.downloadOnWifiOnly,
        value: snap.prefetchWifiOnly,
        onChanged: s.setPrefetchWifiOnly,
      ),
      if (snap.canClearCache)
        NgRow(
          key: const ValueKey('ng-sound-clear'),
          label: '${t.common.clear} · ${t.performanceOverlay.cacheLimit}',
          enabled: !snap.busy,
          onPressed: () => unawaited(s.clearCache()),
        ),
      NgRow(
        key: const ValueKey('ng-sound-buffer'),
        label: '${t.settings.playbackBuffer}: ${snap.bufferSeconds} s',
        end: NgRowEnd.chevron(),
        onPressed: () => unawaited(
          _number('${t.settings.playbackBuffer}: ${snap.bufferSeconds} s', snap.bufferSeconds, s.setBuffer),
        ),
      ),
      NgRow(
        key: const ValueKey('ng-sound-autoeq'),
        label: t.musicTools.autoEq,
        end: NgRowEnd.chevron(),
        onPressed: () => unawaited(s.pickHeadphone(context)),
      ),
      NgRow(
        key: const ValueKey('ng-sound-graphic'),
        label: t.musicTools.autoEqGraphicEq,
        end: NgRowEnd.chevron(),
        onPressed: () => unawaited(_editGraphic(snap)),
      ),
      NgRow(
        key: const ValueKey('ng-sound-out-save'),
        label: '${t.musicTools.outputPreset} · ${t.common.save}',
        caption: t.musicTools.outputPresetHint,
        enabled: snap.hasAudio && !snap.busy,
        onPressed: () => unawaited(s.assignOutput()),
      ),
      NgRow(
        key: const ValueKey('ng-sound-out-reset'),
        label: '${t.musicTools.outputPreset} · ${t.common.reset}',
        enabled: snap.hasAudio && !snap.busy,
        onPressed: () => unawaited(s.assignOutput(remove: true)),
      ),
      NgRow(
        key: const ValueKey('ng-sound-out-preview'),
        label: '${t.musicTools.outputPreset} · ${t.common.preview}',
        enabled: snap.hasAudio && !snap.busy,
        onPressed: () => unawaited(s.previewOutput()),
      ),
    ];
  }
}

/// The ten band sliders of the board: vertical tracks with a knob, the value over the focused one. Left and Right
/// move between bands, Up and Down change the gain by 1 dB.
class _EqBands extends StatelessWidget {
  const _EqBands({required this.bands, required this.onChanged, required this.enabled});

  final List<double> bands;
  final void Function(int index, double db) onChanged;
  final bool enabled;

  static const double _height = 150;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _height + 46,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (var i = 0; i < bands.length; i++)
          Expanded(
            child: _Band(
              key: ValueKey('ng-eq-band-$i'),
              label: ngEqBandLabels[i],
              db: bands[i],
              enabled: enabled,
              onChanged: (db) => onChanged(i, db),
            ),
          ),
      ],
    ),
  );
}

class _Band extends StatelessWidget {
  const _Band({super.key, required this.label, required this.db, required this.onChanged, required this.enabled});

  final String label;
  final double db;
  final ValueChanged<double> onChanged;
  final bool enabled;

  String get _value => '${db > 0 ? '+' : ''}${db == db.roundToDouble() ? db.round() : db.toStringAsFixed(1)} dB';

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return NgPressable(
      enabled: enabled,
      onPressed: () => onChanged(0),
      semanticLabel: '$label Hz, $_value',
      onKeyEvent: (node, event) {
        final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
        final down = event.logicalKey == LogicalKeyboardKey.arrowDown;
        if (!up && !down) return KeyEventResult.ignored;
        if (event is KeyDownEvent || event is KeyRepeatEvent) onChanged(db + (up ? 1 : -1));
        return KeyEventResult.handled;
      },
      builder: (context, state) {
        final focused = state.ringed;
        return Column(
          children: [
            SizedBox(
              height: 18,
              child: focused
                  ? Text(_value, style: NgKit.text(12, 16, tokens.textPrimary, weight: FontWeight.w700))
                  : null,
            ),
            SizedBox(
              height: _EqBands._height,
              width: 36,
              child: CustomPaint(
                painter: _BandPainter(db: db, focused: focused, accent: tokens.accent, tokens: tokens),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: NgKit.text(
                13,
                18,
                focused ? tokens.textPrimary : tokens.textTertiary,
                weight: focused ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BandPainter extends CustomPainter {
  _BandPainter({required this.db, required this.focused, required this.accent, required this.tokens});

  final double db;
  final bool focused;
  final Color accent;
  final NgTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final top = 10.0;
    final bottom = size.height - 10;
    final mid = (top + bottom) / 2;
    final y = mid - (db.clamp(-12.0, 12.0) / 12) * (bottom - top) / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(cx - 2.5, top, cx + 2.5, bottom), const Radius.circular(3)),
      Paint()..color = const Color(0x24F5F7FA),
    );
    canvas.drawLine(
      Offset(cx - 20, mid),
      Offset(cx + 20, mid),
      Paint()
        ..color = const Color(0x80F5F7FA)
        ..strokeWidth = 1.5,
    );
    if ((y - mid).abs() > .5) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - 2.5, y < mid ? y : mid, cx + 2.5, y < mid ? mid : y),
          const Radius.circular(2),
        ),
        Paint()..color = accent,
      );
    }
    canvas.drawCircle(Offset(cx, y), focused ? 11 : 9.5, Paint()..color = const Color(0xFFF5F7FA));
    if (focused) {
      canvas.drawCircle(
        Offset(cx, y),
        13.5,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(_BandPainter old) => old.db != db || old.focused != focused;
}
