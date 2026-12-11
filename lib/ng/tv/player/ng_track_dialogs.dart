import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../focus/back_press.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_sentence_case.dart';
import '../kit/ng_value_dialogs.dart';
import '../theme/ng_tokens.dart';

/// The dialogs under the Audio and subtitles sheet (his `TrackSheet` footer) in the NG look. Each takes the
/// question from his code and gives the answer back; his code does the work.

/// A whole number adjusted with Left and Right (the subtitle replay lead-in); OK saves, Back cancels.
Future<int?>? ngValueStep(BuildContext context, TvValueStepRequest r) => showNgValueDialog<int>(
  context,
  title: r.title,
  initial: r.initial,
  step: (value, delta) => (value + delta * r.step).clamp(r.min, r.max),
  builder: (context, value) =>
      NgNumberValueView(value: '$value', unit: r.unit, atStart: value <= r.min, atEnd: value >= r.max),
  name: 'ng-value-step',
);

/// The language, forced and SDH choices before a subtitle file is uploaded.
Future<TvSubtitleAttachResult?>? ngSubtitleAttach(BuildContext context, TvSubtitleAttachRequest r) =>
    showNgOverlay<TvSubtitleAttachResult>(
      context,
      name: 'ng-subtitle-attach',
      builder: (_) => NgCentered(child: _NgSubtitleAttach(request: r)),
    );

class _NgSubtitleAttach extends StatefulWidget {
  const _NgSubtitleAttach({required this.request});

  final TvSubtitleAttachRequest request;

  @override
  State<_NgSubtitleAttach> createState() => _NgSubtitleAttachState();
}

class _NgSubtitleAttachState extends State<_NgSubtitleAttach> {
  late String _language = widget.request.language;
  late bool _forced = widget.request.forced;
  late bool _sdh = widget.request.hearingImpaired;
  String? _error;

  Future<void> _editLanguage() async {
    final value = await showNgInputDialog(
      context,
      title: widget.request.languageLabel,
      initial: _language,
      placeholder: widget.request.languageHint,
    );
    if (value != null && mounted) {
      setState(() {
        _language = value.trim();
        _error = null;
      });
    }
  }

  void _upload() {
    final code = widget.request.normalizeLanguage(_language);
    if (code == null) {
      setState(() => _error = widget.request.invalidLanguage);
      return;
    }
    Navigator.of(context).pop(TvSubtitleAttachResult(language: code, forced: _forced, hearingImpaired: _sdh));
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    return NgDialogCard(
      title: r.title,
      body: r.fileName,
      width: 480,
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            NgRow(
              key: const ValueKey('ng-attach-language'),
              label: r.languageLabel,
              autofocus: true,
              end: NgRowEnd.value(_language),
              onPressed: () => unawaited(_editLanguage()),
            ),
            NgSwitchRow(label: r.forcedLabel, value: _forced, onChanged: (v) => setState(() => _forced = v)),
            NgSwitchRow(label: r.hearingImpairedLabel, value: _sdh, onChanged: (v) => setState(() => _sdh = v)),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_error!, style: NgKit.text(13, 18, NgKit.error, weight: FontWeight.w600)),
              ),
          ],
        ),
      ),
      actions: [
        NgPill(key: const ValueKey('ng-attach-upload'), label: r.uploadLabel, onPressed: _upload),
        NgPill(label: t.common.cancel, onPressed: () => Navigator.of(context).pop()),
      ],
    );
  }
}

/// His movie audio tools: attach or mix a file, the two volumes, the delay, remove.
Future<void>? ngAudioAttach(BuildContext context, TvAudioAttachModel model) => showNgOverlay<void>(
  context,
  name: 'ng-audio-attach',
  builder: (_) => NgCentered(child: NgAudioAttachCard(model: model)),
);

class NgAudioAttachCard extends StatelessWidget {
  const NgAudioAttachCard({super.key, required this.model});

  final TvAudioAttachModel model;

  static const _steps = 21;

  Widget _gain(String label, double value, ValueChanged<double> change, bool enabled) => NgSliderRow(
    label: label,
    index: (value * (_steps - 1)).round().clamp(0, _steps - 1),
    count: _steps,
    enabled: enabled,
    valueLabel: (i) => '${(i * 100 / (_steps - 1)).round()}%',
    onChanged: (i) {
      change(i / (_steps - 1));
      model.commitGain();
    },
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final busy = model.busy;
      return NgDialogCard(
        title: model.title,
        body: model.label,
        width: 520,
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              NgRow(
                key: const ValueKey('ng-audio-replace'),
                label: t.viewing.replaceSoundtrack,
                autofocus: true,
                enabled: !busy,
                onPressed: () => model.pick(mix: false),
              ),
              NgRow(
                key: const ValueKey('ng-audio-mix'),
                label: t.viewing.mixMovie,
                enabled: !busy,
                onPressed: () => model.pick(mix: true),
              ),
              if (model.hasAudio) ...[
                if (model.mix) ...[
                  _gain(t.viewing.movieLevel, model.movieGain, model.setMovieGain, !busy),
                  _gain(t.viewing.commentaryLevel, model.voiceGain, model.setVoiceGain, !busy),
                ],
                NgRow(
                  key: const ValueKey('ng-audio-delay-less'),
                  label: '-100 ms',
                  caption: '${model.delayMs} ms',
                  enabled: !busy,
                  onPressed: () => model.nudgeDelay(-100),
                ),
                NgRow(
                  key: const ValueKey('ng-audio-delay-more'),
                  label: '+100 ms',
                  enabled: !busy,
                  onPressed: () => model.nudgeDelay(100),
                ),
                NgRow(
                  key: const ValueKey('ng-audio-clear'),
                  label: t.viewing.clearAudio,
                  destructive: true,
                  enabled: !busy,
                  onPressed: model.clear,
                ),
              ],
              if (model.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(model.error!, style: NgKit.text(13, 18, NgKit.error, weight: FontWeight.w600)),
                ),
            ],
          ),
        ),
        actions: [
          NgPill(
            key: const ValueKey('ng-audio-close'),
            label: t.common.close,
            enabled: !busy,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    },
  );
}

/// The digits typed in the Live TV player as a small pill at the top right: "Channel 12_".
Widget? ngChannelEntryPill(BuildContext context, String digits) {
  final tokens = NgTokens.of(context);
  return DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xE60E1014),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: const Color(0x24FFFFFF)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      child: Text(
        '${t.ng.s3c.liveChannel.pill(digits: digits)}_',
        key: const ValueKey('ng-channel-entry'),
        style: NgKit.text(18, 24, tokens.textPrimary, weight: FontWeight.w700, tabular: true),
      ),
    ),
  );
}

/// The Media info and File info sheets: the NG sheet frame around his body. His fields keep their own rows; the
/// theme under the frame is the NG ink so they read as part of it. Up and Down page a body with nothing to focus.
Widget ngInfoSheet(BuildContext context, TvInfoSheetRequest r) {
  // A Material under the frame's own decoration: his list tiles paint their ink on it.
  Widget body = Material(
    type: MaterialType.transparency,
    child: ngInkTheme(context, _NgInfoBody(pageScroll: r.pageScroll, child: r.child)),
  );
  final back = r.onBack;
  if (back != null) body = BackKeyOwner(onBack: back, autofocus: true, child: body);
  return NgSheetFrame(title: ngSentenceCase(r.title), subtitle: r.subtitle, width: 600, child: body);
}

class _NgInfoBody extends StatefulWidget {
  const _NgInfoBody({required this.pageScroll, required this.child});

  final bool pageScroll;
  final Widget child;

  @override
  State<_NgInfoBody> createState() => _NgInfoBodyState();
}

class _NgInfoBodyState extends State<_NgInfoBody> {
  final ScrollController _scroll = ScrollController();
  final FocusNode _node = FocusNode(debugLabel: 'ng-info-sheet');

  @override
  void initState() {
    super.initState();
    if (widget.pageScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && FocusManager.instance.primaryFocus?.context == null) _node.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _node.dispose();
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final dir = event.logicalKey == LogicalKeyboardKey.arrowDown
        ? 1
        : event.logicalKey == LogicalKeyboardKey.arrowUp
        ? -1
        : 0;
    if (dir == 0 || !_scroll.hasClients) return KeyEventResult.ignored;
    final p = _scroll.position;
    final target = (p.pixels + dir * p.viewportDimension * 0.5).clamp(0.0, p.maxScrollExtent);
    if (target != p.pixels) {
      unawaited(_scroll.animateTo(target, duration: const Duration(milliseconds: 150), curve: Curves.easeOut));
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.pageScroll) return widget.child;
    return Focus(
      focusNode: _node,
      autofocus: true,
      onKeyEvent: _key,
      child: PrimaryScrollController(controller: _scroll, child: widget.child),
    );
  }
}

/// His Material widgets in the NG ink and type, for the pages that keep his controls inside an NG frame.
Widget ngInkTheme(BuildContext context, Widget child) {
  final tokens = NgTokens.of(context);
  final base = Theme.of(context);
  return Theme(
    data: base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        onSurface: tokens.textPrimary,
        onSurfaceVariant: tokens.textSecondary,
        primary: tokens.textPrimary,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: tokens.textPrimary,
        displayColor: tokens.textPrimary,
        fontFamily: NgKit.text(14, 20, tokens.textPrimary).fontFamily,
      ),
    ),
    child: child,
  );
}

/// One row of his player options pages in the NG row: choices carry the check, switches the NG switch, a value
/// opens its page with a chevron.
Widget? ngOptionRow(BuildContext context, TvOptionRow r) {
  if (r.toggle != null) {
    return NgSwitchRow(
      label: ngSentenceCase(r.label),
      caption: r.caption,
      value: r.toggle!,
      enabled: r.enabled && r.onTap != null,
      onChanged: r.onTap == null ? null : (_) => r.onTap!(),
      focusNode: r.focusNode,
      autofocus: r.autofocus,
      small: r.caption == null,
    );
  }
  return NgRow(
    label: ngSentenceCase(r.label),
    caption: r.caption,
    small: r.caption == null,
    current: r.checked,
    currentFill: false,
    enabled: r.enabled && r.onTap != null,
    focusNode: r.focusNode,
    autofocus: r.autofocus,
    end: r.checked
        ? NgRowEnd.check()
        : r.value != null
        ? NgRowEnd.value(r.value!, chevron: r.chevron)
        : r.chevron
        ? NgRowEnd.chevron()
        : null,
    onPressed: r.onTap,
  );
}

/// A slider row of his player options pages as the NG slider row; each step is applied and saved at once.
Widget? ngOptionSlider(BuildContext context, TvOptionSlider s) {
  final steps = s.divisions < 1 ? 1 : s.divisions;
  final index = (((s.value - s.min) / (s.max - s.min)) * steps).round().clamp(0, steps);
  double at(int i) => s.min + (s.max - s.min) * i / steps;
  return NgSliderRow(
    label: ngSentenceCase(s.label),
    caption: s.caption,
    index: index,
    count: steps + 1,
    onChanged: (i) {
      s.onChanged(at(i));
      s.onChangeEnd(at(i));
    },
    valueLabel: (i) => i == index ? s.valueText : _stepText(at(i), s),
  );
}

/// The player Subtitle / Audio timing card: the offset slider (a step per press, held keys repeat), then every
/// timing action as a row. Opaque over the film like the More sheet; Back closes.
Widget? ngTimingCard(BuildContext context, TvTimingCard c) {
  final s = c.slider;
  final steps = s.divisions < 1 ? 1 : s.divisions;
  final index = (((s.value - s.min) / (s.max - s.min)) * steps).round().clamp(0, steps);
  double at(int i) => s.min + (s.max - s.min) * i / steps;
  return NgSheetFrame(
    title: c.title,
    // The width and place of the Audio and subtitles panel it is opened from, so it covers that panel.
    width: 500,
    over: NgSurfaceOver.video,
    child: NgSheetList(
      fadeColor: NgKit.playerSurface,
      children: [
        NgSliderRow(
          label: c.offsetText,
          autofocus: true,
          directKeys: true,
          index: index,
          count: steps + 1,
          onChanged: (i) {
            s.onChanged(at(i));
            s.onChangeEnd(at(i));
          },
          valueLabel: (i) {
            final v = at(i).round();
            return v > 0 ? '+$v' : '$v';
          },
        ),
        for (final a in c.actions)
          NgRow(
            label: a.label,
            small: true,
            enabled: a.enabled && a.onTap != null,
            end: a.value != null ? NgRowEnd.value(a.value!) : null,
            onPressed: a.onTap,
          ),
      ],
    ),
  );
}

String _stepText(double v, TvOptionSlider s) {
  final unit = s.valueText.replaceFirst(RegExp(r'^[-+]?[0-9.,]+\s*'), '');
  final n = v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);
  return unit.isEmpty ? n : '$n $unit';
}
