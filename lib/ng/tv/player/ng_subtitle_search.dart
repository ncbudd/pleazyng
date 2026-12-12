import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_progress.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../kit/ng_take_focus.dart';
import '../theme/ng_tokens.dart';

/// His subtitle search sheet in the NG look (dlg-13): the language pill and the title pill on top, the matches
/// as rows. OK on a match downloads and applies it (his logic); hold OK or Menu hides the match from future
/// suggestions or brings it back. The language list is the same page with his languages as choice rows.
/// Only the body: the sheet around it is his.
Widget? ngSubtitleSearch(BuildContext context, TvSubtitleSearchRequest request) =>
    NgSubtitleSearchBody(request: request);

class NgSubtitleSearchBody extends StatefulWidget {
  const NgSubtitleSearchBody({super.key, required this.request});

  final TvSubtitleSearchRequest request;

  @override
  State<NgSubtitleSearchBody> createState() => _NgSubtitleSearchBodyState();
}

class _NgSubtitleSearchBodyState extends State<NgSubtitleSearchBody> {
  String _filter = '';

  Future<void> _editQuery() async {
    final r = widget.request;
    final value = await showNgInputDialog(
      context,
      title: r.title,
      initial: r.query,
      placeholder: r.queryHint,
      required: false,
    );
    if (value != null) r.onQuery(value.trim());
  }

  Future<void> _editFilter() async {
    final value = await showNgInputDialog(
      context,
      title: t.videoControls.language,
      initial: _filter,
      placeholder: t.videoControls.searchLanguages,
      required: false,
    );
    if (value != null && mounted) setState(() => _filter = value.trim());
  }

  Widget _title(NgTokens tokens, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
    child: Text(text, style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700)),
  );

  Widget _languages(BuildContext context, NgTokens tokens, TvLanguageList list) {
    final needle = _filter.toLowerCase();
    final shown = [
      for (final l in list.all)
        if (needle.isEmpty || l.name.toLowerCase().contains(needle) || l.code.toLowerCase().contains(needle)) l,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(tokens, t.videoControls.language),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            spacing: 8,
            children: [
              NgPill(
                key: const ValueKey('ng-subsearch-lang-back'),
                label: t.common.back,
                icon: 'chevron-left',
                small: true,
                onPressed: widget.request.onBack,
              ),
              NgPill(
                key: const ValueKey('ng-subsearch-lang-filter'),
                label: _filter.isEmpty ? t.videoControls.searchLanguages : _filter,
                icon: 'search',
                small: true,
                onPressed: () => unawaited(_editFilter()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            itemCount: shown.length,
            itemBuilder: (context, i) {
              final l = shown[i];
              final current = l.code == list.currentCode;
              return NgChoiceRow(
                key: ValueKey('ng-subsearch-lang-${l.code}'),
                label: l.name,
                chosen: current,
                autofocus: current || (i == 0 && !shown.any((x) => x.code == list.currentCode)),
                onPressed: () => list.onSelected(l.code, l.name),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _results(BuildContext context, NgTokens tokens) {
    final r = widget.request;
    if (r.searching) return const Center(child: NgSpinner());
    if (r.error != null) {
      return Center(
        child: NgStateBlock(icon: 'alert-triangle', title: r.error!, kind: NgStateKind.error, compact: true),
      );
    }
    if (r.results.isEmpty) {
      return Center(
        child: NgStateBlock(
          icon: 'search',
          title: r.hiddenCount > 0 ? 'All matching subtitle revisions are hidden.' : t.videoControls.noSubtitlesFound,
          compact: true,
          actions: [
            if (r.onToggleHidden != null)
              NgPill(
                key: const ValueKey('ng-subsearch-show-hidden'),
                label: t.subtitleSearchUi.showHiddenRevisionS(hiddenRejectedRevisionCount: r.hiddenCount),
                small: true,
                autofocus: true,
                onPressed: r.onToggleHidden,
              ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      children: [
        if (r.onToggleHidden != null)
          NgRow(
            key: const ValueKey('ng-subsearch-toggle-hidden'),
            label: r.showingHidden
                ? 'Hide ${r.hiddenCount} rejected revision(s)'
                : 'Show ${r.hiddenCount} rejected revision(s)',
            small: true,
            onPressed: r.onToggleHidden,
          ),
        for (var i = 0; i < r.results.length; i++) _resultRow(tokens, r.results[i], first: i == 0),
      ],
    );
  }

  Widget _resultRow(NgTokens tokens, TvSubtitleResult s, {required bool first}) {
    final meta = NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w600);
    return NgRow(
      key: ValueKey('ng-subsearch-row-${s.id}'),
      label: s.title,
      caption: s.detail.isEmpty ? null : s.detail,
      autofocus: first,
      enabled: s.onDownload != null || s.downloading,
      onPressed: s.onDownload,
      onMenu: s.onToggleRejected,
      end: s.downloading
          ? NgRowEnd.spinner()
          : NgRowEnd.custom(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (s.perfect)
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: NgGlyph('star', size: 16, color: Color(0xFFF5F7FA)),
                    ),
                  if (s.score != null) Text('${s.score}', style: meta),
                ],
              ),
            ),
    );
  }

  // The dialog is a real focus scope: on the device Keith's screen node held focus under it, so keys and Back never
  // reached it and it stayed up after Back (usability a58).
  @override
  Widget build(BuildContext context) => NgTakeFocus(child: _body(context));

  Widget _body(BuildContext context) {
    final tokens = NgTokens.of(context);
    final r = widget.request;
    final langs = r.languages;
    return Material(
      type: MaterialType.transparency,
      child: langs != null
          ? _languages(context, tokens, langs)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title(tokens, r.title),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      NgPill(
                        key: const ValueKey('ng-subsearch-language'),
                        label: r.languageName,
                        icon: 'globe',
                        small: true,
                        onPressed: r.onLanguage,
                      ),
                      NgPill(
                        key: const ValueKey('ng-subsearch-query'),
                        label: r.query.isEmpty ? r.queryHint : r.query,
                        icon: 'search',
                        small: true,
                        onPressed: () => unawaited(_editQuery()),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(child: _results(context, tokens)),
              ],
            ),
    );
  }
}
