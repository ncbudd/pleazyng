import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../debug/ng_legacy_detector.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart' show NgKeyHints;
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_pressable.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_surfaces.dart';

/// A page of the extras flow outside the settings shell: the base colour, a title line and a scrolling body.
class _Page extends StatelessWidget {
  const _Page({required this.name, required this.header, required this.children, this.footer});

  final String name;
  final Widget header;
  final List<Widget> children;

  /// A key-hint line at the foot of the page.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return NgSurface(
      name: name,
      child: ColoredBox(
        color: tokens.base,
        child: Stack(
          children: [
            Positioned.fill(
              child: ListView(
                padding: EdgeInsets.fromLTRB(48, 28, 48, footer == null ? 40 : 72),
                children: [header, ...children],
              ),
            ),
            if (footer != null) Positioned(left: 48, bottom: 20, child: footer!),
          ],
        ),
      ),
    );
  }
}

Widget _heading(BuildContext context, String title, {String? trailing, bool busy = false}) {
  final tokens = NgTokens.of(context);
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NgKit.text(28, 34, tokens.textPrimary, weight: FontWeight.w700).copyWith(letterSpacing: -0.28),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 10),
          Text(trailing, style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500)),
        ],
        if (busy) ...[const SizedBox(width: 12), const NgSpinnerMark(size: 16)],
      ],
    ),
  );
}

// --- det-07: the extras of a title -------------------------------------------------------------------------

Widget? ngExtrasPage(BuildContext context, TvExtrasPage page) => _NgExtras(page: page);

class _NgExtras extends StatelessWidget {
  const _NgExtras({required this.page});

  final TvExtrasPage page;

  static const Size cardSize = Size(220, 124);

  Future<void> _search(BuildContext context) async {
    final text = await showNgInputDialog(
      context,
      title: t.bonusExtras.search,
      initial: page.query,
      placeholder: t.bonusExtras.search,
      required: false,
    );
    if (text != null) page.onSearch(text.trim());
  }

  Future<void> _menu(BuildContext context, TvExtrasEntry entry) async {
    final pick = await showNgOverlay<String>(
      context,
      name: 'ng-extra-menu',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (sheet) => NgSheetFrame(
        title: entry.title,
        subtitle: entry.caption,
        width: 340,
        child: NgSheetList(
          children: [
            for (final (i, o) in entry.menu.indexed)
              NgRow(label: o.$2, autofocus: i == 0, onPressed: () => Navigator.of(sheet).pop(o.$1)),
          ],
        ),
      ),
    );
    if (pick != null) entry.onMenu(pick);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final total = page.groups.fold<int>(0, (n, g) => n + g.entries.length);
    final withPassages = [for (final g in page.groups) ...g.entries.where((e) => e.passages.isNotEmpty)];
    return _Page(
      name: 'extras',
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(page.title, style: NgKit.text(14, 18, tokens.textSecondary, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          _heading(
            context,
            t.bonusExtras.title,
            trailing: total == 0 ? null : t.ng.s3c.extras.videos(n: total),
            busy: page.loading,
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                NgPill(
                  label: page.query.isEmpty ? t.bonusExtras.search : '“${page.query}”',
                  icon: 'search',
                  small: true,
                  autofocus: true,
                  onPressed: () => unawaited(_search(context)),
                ),
                for (final a in page.actions)
                  NgPill(label: a.label, small: true, enabled: a.enabled, onPressed: a.onTap),
              ],
            ),
          ),
          for (final n in page.notices)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(n, style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500)),
            ),
        ],
      ),
      children: [
        if (page.groups.isEmpty && !page.loading)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Text(page.emptyText, style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500)),
          ),
        for (final group in page.groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Text(group.label, style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700)),
          ),
          SizedBox(
            height: cardSize.height + 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: group.entries.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, i) {
                final entry = group.entries[i];
                return _ExtraCard(
                  entry: entry,
                  size: cardSize,
                  autofocus: false,
                  onMenu: () => unawaited(_menu(context, entry)),
                );
              },
            ),
          ),
        ],
        if (withPassages.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 6),
            child: Text(
              t.bonusExtras.transcript,
              style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700),
            ),
          ),
          for (final e in withPassages)
            for (final p in e.passages)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: NgRow(label: p.text, caption: '${e.title} · ${p.time}', onPressed: p.onTap),
              ),
        ],
      ],
    );
  }
}

class _ExtraCard extends StatefulWidget {
  const _ExtraCard({required this.entry, required this.size, required this.autofocus, required this.onMenu});

  final TvExtrasEntry entry;
  final Size size;
  final bool autofocus;
  final VoidCallback onMenu;

  @override
  State<_ExtraCard> createState() => _ExtraCardState();
}

class _ExtraCardState extends State<_ExtraCard> {
  late Future<String?> _progress = widget.entry.progress();

  @override
  void didUpdateWidget(_ExtraCard old) {
    super.didUpdateWidget(old);
    if (old.entry.id != widget.entry.id) _progress = widget.entry.progress();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final entry = widget.entry;
    final size = widget.size;
    return NgPressable(
      autofocus: widget.autofocus,
      onPressed: entry.onPlay,
      onLongPress: widget.onMenu,
      semanticLabel: entry.title,
      builder: (context, state) => SizedBox(
        width: size.width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NgCardFrame(
              size: size,
              radius: tokens.landscapeRadius,
              focused: state.focused,
              landscape: true,
              child: entry.thumbnail(context, size.width, size.height),
            ),
            const SizedBox(height: 8),
            Text(
              entry.title,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: NgKit.text(14, 18, state.focused ? tokens.textPrimary : tokens.textBody, weight: FontWeight.w600),
            ),
            FutureBuilder<String?>(
              future: _progress,
              builder: (context, snapshot) => Text(
                [entry.caption, ?snapshot.data].join(' · '),
                maxLines: 1, // Inter runs wider than Fira: a second line no longer fits the 176 dp card
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(12, 16, tokens.textSecondary, weight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- the extras settings -----------------------------------------------------------------------------------

Widget? ngExtrasSettings(BuildContext context, TvExtrasSettings s) => _NgExtrasSettings(settings: s);

class _NgExtrasSettings extends StatelessWidget {
  const _NgExtrasSettings({required this.settings});

  final TvExtrasSettings settings;

  Future<void> _edit(BuildContext context, TvExtrasField f) async {
    final text = await showNgInputDialog(
      context,
      title: f.label,
      initial: f.obscure ? '' : f.value,
      placeholder: f.label,
      obscure: f.obscure,
      required: false,
    );
    if (text != null) f.onChanged(text.trim());
  }

  Widget _field(BuildContext context, TvExtrasField f) => NgRow(
    label: f.label,
    // A token is never drawn; the row only says whether one is set.
    caption: f.obscure ? (f.value.isEmpty ? null : '••••••••') : (f.value.isEmpty ? null : f.value),
    end: NgRowEnd.chevron(),
    onPressed: () => unawaited(_edit(context, f)),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = settings;
    return _Page(
      name: 'extras-settings',
      header: _heading(context, s.title),
      children: [
        for (final sw in s.switches)
          NgSwitchRow(
            label: sw.label,
            caption: sw.caption,
            value: sw.value,
            enabled: sw.enabled,
            onChanged: sw.onChanged,
          ),
        for (final f in s.discovery) _field(context, f),
        NgRow(
          label: s.aiLabel,
          enabled: s.aiEnabled,
          end: NgRowEnd.value(s.aiOptions[s.aiCurrent]),
          onPressed: () async {
            final i = await showNgChoiceDialog<int>(
              context,
              title: s.aiLabel,
              options: [for (final (i, o) in s.aiOptions.indexed) (i, o)],
              current: s.aiCurrent,
            );
            if (i != null) s.onAiChanged(i);
          },
        ),
        for (final n in s.aiNotices)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: Text(n, style: NgKit.text(12, 16, tokens.textSecondary, weight: FontWeight.w500)),
          ),
        for (final f in s.aiFields) _field(context, f),
        const SizedBox(height: 8),
        for (final a in s.actions) NgRow(label: a.label, small: true, enabled: a.enabled, onPressed: a.onTap),
        if (s.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text(s.error!, style: NgKit.text(13, 18, NgKit.error, weight: FontWeight.w600)),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Align(
            alignment: Alignment.centerLeft,
            child: NgPill(label: s.saveLabel, enabled: s.canSave, onPressed: s.onSave),
          ),
        ),
      ],
    );
  }
}

// --- the transcript of one extra (det-11) -----------------------------------------------------------------

Widget? ngExtrasTranscript(BuildContext context, TvExtrasTranscript tr) => _NgTranscript(transcript: tr);

class _NgTranscript extends StatelessWidget {
  const _NgTranscript({required this.transcript});

  final TvExtrasTranscript transcript;

  Future<void> _search(BuildContext context) async {
    final text = await showNgInputDialog(
      context,
      title: t.bonusExtras.search,
      initial: transcript.query,
      placeholder: t.bonusExtras.search,
      required: false,
    );
    if (text != null) transcript.onSearch(text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final tr = transcript;
    return _Page(
      name: 'extras-transcript',
      footer: NgKeyHints([
        (t.ng.s3.kit.keyOk, t.ng.s3c.extras.okJumps),
        (t.ng.s3.kit.keyBack, t.ng.s3c.extras.backReturns),
      ]),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr.heading,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NgKit.text(
                        34,
                        38,
                        tokens.textPrimary,
                        weight: FontWeight.w700,
                      ).copyWith(letterSpacing: -0.34),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(tr.title, style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500)),
                        if (tr.busy) ...[const SizedBox(width: 10), const NgSpinnerMark(size: 14)],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              NgPill(
                label: tr.query.isEmpty ? t.bonusExtras.search : '“${tr.query}”',
                icon: 'search',
                small: true,
                autofocus: true,
                onPressed: () => unawaited(_search(context)),
              ),
              const SizedBox(width: 10),
              NgPill(label: tr.importLabel, small: true, onPressed: tr.onImport),
            ],
          ),
          if (tr.notice != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(tr.notice!, style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500)),
            ),
          const SizedBox(height: 14),
        ],
      ),
      children: [
        if (tr.emptyText != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Text(tr.emptyText!, style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500)),
          ),
        for (final p in tr.passages) _PassageRow(passage: p),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
          child: Text(tr.hint, style: NgKit.text(12, 16, tokens.textSecondary, weight: FontWeight.w500)),
        ),
      ],
    );
  }
}

/// One passage: the time in a column, the text wrapped beside it; OK starts playback there.
class _PassageRow extends StatelessWidget {
  const _PassageRow({required this.passage});

  final TvExtrasPassage passage;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: NgPressable(
        onPressed: passage.onTap,
        semanticLabel: passage.text,
        builder: (context, state) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: ShapeDecoration(
            color: state.focused ? Color.alphaBlend(tokens.focus.fill, tokens.restFill) : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: state.focused ? BorderSide(color: tokens.accent, width: 2.5) : BorderSide.none,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 56,
                child: Text(
                  passage.time,
                  style: NgKit.text(
                    13,
                    22,
                    state.focused ? tokens.accent : tokens.textSecondary,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  passage.text,
                  style: NgKit.text(
                    16,
                    22,
                    state.focused ? tokens.textPrimary : tokens.textBody,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
