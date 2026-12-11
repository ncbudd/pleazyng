import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../core/music/ng_prompt_model.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../kit/ng_text_input.dart';
import '../theme/ng_tokens.dart';
import 'ng_music_form.dart';
import 'ng_music_parts.dart';
import 'ng_prompt_source.dart';

/// Opens the Make a mix page (`mus-11`) over Keith's prompt playlist logic.
Future<void> showNgPrompt(BuildContext context, {NgPromptSource? source}) async {
  final owned = source == null;
  final data = source ?? AppNgPromptSource(context);
  unawaited(data.load());
  try {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => NgPromptPage(source: data)));
  } finally {
    if (owned && data is ChangeNotifier) (data as ChangeNotifier).dispose();
  }
}

/// "Make a mix": say or type what to hear, the opt-in helper proposes songs, they are matched to the library and
/// can be played or saved as a playlist. The provider, model, key and consent live under "Online helper".
class NgPromptPage extends StatefulWidget {
  const NgPromptPage({super.key, required this.source, this.artworkFor});

  final NgPromptSource source;

  /// Replaces the server pictures (tests).
  final Widget? Function(NgPromptMatch match)? artworkFor;

  @override
  State<NgPromptPage> createState() => _NgPromptPageState();
}

class _NgPromptPageState extends State<NgPromptPage> {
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

  Future<void> _editPrompt() async {
    final m = t.ng.b11.music;
    await ngEditText(context, widget.source.prompt, title: m.promptTitle, placeholder: t.musicTools.promptHint);
  }

  Future<void> _make() async {
    final s = widget.source;
    if (s.snapshot.busy) {
      s.cancel();
    } else if (!s.snapshot.consent || s.endpoint.text.trim().isEmpty || s.model.text.trim().isEmpty) {
      await _helper();
    } else {
      await s.generate();
    }
  }

  Future<void> _helper() async {
    await showNgOverlay<void>(
      context,
      name: 'music-helper',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (_) => _HelperPanel(source: widget.source),
    );
  }

  Future<void> _save() async {
    final m = t.ng.b11.music;
    final c = widget.source.title;
    final text = await showNgInputDialog(context, title: m.promptSaveTitle, initial: c.text, placeholder: m.promptName);
    if (text == null || !mounted) return;
    await widget.source.save(text);
  }

  Future<void> _rowMenu(int i, NgPromptMatch match) async {
    final snap = widget.source.snapshot;
    final options = <(String, String)>[
      for (final c in match.candidates) ('copy:${c.key}', c.label),
      if (match.selected != null) ('remove', t.musicExperience.remove),
      if (i > 0) ('up', t.fileSources.moveUp),
      if (i < snap.matches.length - 1) ('down', t.fileSources.moveDown),
    ];
    if (options.isEmpty) return;
    final pick = await showNgChoiceDialog<String>(
      context,
      title: match.title,
      options: options,
      current: match.selected == null ? null : 'copy:${match.selected}',
    );
    if (!mounted || pick == null) return;
    if (pick == 'remove') {
      widget.source.choose(i, null);
    } else if (pick == 'up') {
      widget.source.move(i, i - 1);
    } else if (pick == 'down') {
      widget.source.move(i, i + 1);
    } else if (pick.startsWith('copy:')) {
      widget.source.choose(i, pick.substring(5));
    }
  }

  String _summary(NgPromptSnapshot snap) {
    final m = t.ng.b11.music;
    final d = snap.duration;
    if (d == null) return m.promptSongsOnly(n: snap.selectedCount);
    final h = d.inHours;
    final min = d.inMinutes % 60;
    final len = h > 0 ? '$h h $min min' : '$min min';
    return m.promptSongs(n: snap.selectedCount, length: len);
  }

  @override
  Widget build(BuildContext context) {
    final m = t.ng.b11.music;
    final tokens = NgTokens.of(context);
    final s = widget.source;
    final snap = s.snapshot;
    final hasPicks = snap.selectedCount > 0;
    return NgFormPage(
      name: 'music-prompt',
      title: m.promptTitle,
      subtitle: m.promptSub,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: NgTextField(
                        key: const ValueKey('ng-prompt-field'),
                        controller: s.prompt,
                        icon: 'search',
                        placeholder: t.musicTools.promptHint,
                        autofocus: true,
                        enabled: !snap.busy,
                        onOpenKeyboard: () => unawaited(_editPrompt()),
                      ),
                    ),
                    const SizedBox(width: 12),
                    NgPill(
                      key: const ValueKey('ng-prompt-make'),
                      label: snap.busy ? t.common.cancel : m.promptMake,
                      busy: snap.busy,
                      onPressed: () => unawaited(_make()),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final (i, example) in [m.promptExample1, m.promptExample2, m.promptExample3].indexed)
                      NgChip(
                        key: ValueKey('ng-prompt-example-$i'),
                        label: example,
                        enabled: !snap.busy,
                        onPressed: () {
                          s.prompt.text = example;
                          unawaited(_make());
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(child: _results(snap, tokens)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    NgPill(
                      key: const ValueKey('ng-prompt-play'),
                      label: t.common.play,
                      icon: 'play',
                      enabled: hasPicks && !snap.busy,
                      onPressed: () => unawaited(s.play()),
                    ),
                    const SizedBox(width: 10),
                    NgPill(
                      key: const ValueKey('ng-prompt-save'),
                      label: snap.saved ? m.promptSaved : m.promptSavePill,
                      icon: snap.saved ? 'check' : 'plus',
                      enabled: hasPicks && !snap.busy && !snap.saved,
                      onPressed: () => unawaited(_save()),
                    ),
                    const SizedBox(width: 10),
                    NgPill(
                      key: const ValueKey('ng-prompt-again'),
                      label: m.promptTryAgain,
                      icon: 'refresh',
                      enabled: snap.matches.isNotEmpty && !snap.busy,
                      onPressed: () => unawaited(s.generate()),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 30),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(top: 230, right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.promptNote, style: NgKit.text(14, 22, tokens.textTertiary, weight: FontWeight.w500)),
                  const SizedBox(height: 14),
                  NgPill(
                    key: const ValueKey('ng-prompt-helper'),
                    label: m.promptHelper,
                    icon: 'gear',
                    onPressed: () => unawaited(_helper()),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _results(NgPromptSnapshot snap, NgTokens tokens) {
    final m = t.ng.b11.music;
    if (snap.error != null) {
      return NgStateBlock(icon: 'alert', kind: NgStateKind.error, title: snap.error!);
    }
    if (snap.busy && snap.matches.isEmpty) {
      return NgStateBlock(icon: 'search', title: m.promptWorking);
    }
    if (snap.matches.isEmpty) {
      return Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 12, top: 6),
          child: Text(
            snap.consent ? m.promptReady : m.promptNeedHelper,
            style: NgKit.text(15, 22, tokens.textTertiary, weight: FontWeight.w500),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 6),
          child: Text(_summary(snap), style: NgKit.text(13, 18, tokens.textTertiary, weight: FontWeight.w600)),
        ),
        Expanded(
          child: NgSheetList(
            fadeColor: tokens.base,
            children: [
              for (var i = 0; i < snap.matches.length; i++)
                NgRow(
                  key: ValueKey('ng-prompt-row-$i'),
                  label: snap.matches[i].title,
                  caption: _caption(snap.matches[i]),
                  height: 56,
                  warn: snap.matches[i].missing,
                  leading: NgMusicCover(
                    path: snap.matches[i].artPath,
                    serverId: snap.matches[i].serverId,
                    size: 40,
                    artwork: widget.artworkFor?.call(snap.matches[i]),
                  ),
                  end: snap.matches[i].missing
                      ? null
                      : snap.matches[i].selected == null
                      ? NgRowEnd.value(t.musicExperience.remove, chevron: false)
                      : null,
                  onPressed: snap.matches[i].missing ? null : () => unawaited(_rowMenu(i, snap.matches[i])),
                  onMenu: () => unawaited(_rowMenu(i, snap.matches[i])),
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _caption(NgPromptMatch match) =>
      '${match.artist}${match.missing
          ? ' · ${t.musicTools.missing}'
          : match.ambiguous
          ? ' · ${match.candidates.length}'
          : ''}';
}

/// The online helper settings: provider URL, model, key and the consent. Nothing is sent without the consent.
class _HelperPanel extends StatefulWidget {
  const _HelperPanel({required this.source});

  final NgPromptSource source;

  @override
  State<_HelperPanel> createState() => _HelperPanelState();
}

class _HelperPanelState extends State<_HelperPanel> {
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

  Future<void> _edit(TextEditingController c, String title, {bool obscure = false}) async {
    await ngEditText(context, c, title: title, obscure: obscure);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final m = t.ng.b11.music;
    final s = widget.source;
    final snap = s.snapshot;
    String shown(TextEditingController c) => c.text.isEmpty ? m.promptNotSet : c.text;
    return NgSheetFrame(
      title: m.promptHelper,
      subtitle: m.promptHelperSub,
      width: 480,
      hints: ngBackCloses(),
      child: NgSheetList(
        children: [
          NgSwitchRow(
            key: const ValueKey('ng-helper-consent'),
            label: t.musicTools.consent,
            value: snap.consent,
            autofocus: true,
            onChanged: s.setConsent,
          ),
          NgRow(
            key: const ValueKey('ng-helper-endpoint'),
            label: t.musicTools.provider,
            end: NgRowEnd.value(shown(s.endpoint)),
            onPressed: () => unawaited(_edit(s.endpoint, t.musicTools.provider)),
          ),
          NgRow(
            key: const ValueKey('ng-helper-model'),
            label: t.musicTools.model,
            end: NgRowEnd.value(shown(s.model)),
            onPressed: () => unawaited(_edit(s.model, t.musicTools.model)),
          ),
          NgRow(
            key: const ValueKey('ng-helper-key'),
            label: t.musicTools.apiKey,
            end: NgRowEnd.value(s.apiKey.text.isEmpty ? m.promptNotSet : m.promptKeySet),
            onPressed: () => unawaited(_edit(s.apiKey, t.musicTools.apiKey, obscure: true)),
          ),
        ],
      ),
    );
  }
}
