import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../navigation/tv_screen_hooks.dart';
import '../../kit/ng_buttons.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_glyph.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_rows.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';

/// IPTV channels (set-18): filter pills (All, Shown, group, More), a search row, then one row per channel with its
/// number, name, group and a checkbox for "shown in the guide". OK shows or hides the channel; Right opens Keith's
/// edit dialog (name, group, guide id, locks). The lineup actions (new group, order, show or hide all matches,
/// export) sit behind More. Keith's screen keeps the lineup and runs every change.
Widget? ngIptvChannels(BuildContext context, TvSettingsIptvChannelsRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  return _Channels(request: r);
}

/// The most rows drawn at once (the search and the group filter narrow the rest).
const int ngChannelsShown = 300;

class _Channels extends StatefulWidget {
  const _Channels({required this.request});

  final TvSettingsIptvChannelsRequest request;

  @override
  State<_Channels> createState() => _ChannelsState();
}

class _ChannelsState extends State<_Channels> {
  bool _onlyShown = false;

  TvSettingsIptvChannelsRequest get request => widget.request;

  Future<void> _pickGroup() async {
    final s = t.ng.s3.set.channels;
    final picked = await showNgChoiceDialog<String>(
      context,
      title: s.group,
      options: [for (final (value, label) in request.groupOptions) (value, label)],
      current: request.groupValue,
    );
    if (picked != null) request.onGroup(picked);
  }

  Future<void> _more() async {
    final actions = request.actions;
    if (actions == null) return;
    final picked = await showNgChoiceDialog<String>(
      context,
      title: t.ng.s3.set.channels.more,
      options: [for (final (id, label) in actions) (id, label)],
    );
    if (picked != null) request.onAction(picked);
  }

  Future<void> _search() async {
    final text = await showNgInputDialog(
      context,
      title: t.ng.s3.set.channels.search,
      initial: request.search,
      required: false,
    );
    if (text != null) request.onSearch(text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final s = t.ng.s3.set.channels;
    final tokens = NgTokens.of(context);
    final shown = [
      for (final c in request.channels)
        if (!_onlyShown || !c.hidden) c,
    ];
    final groupLabel = [
      for (final (value, label) in request.groupOptions)
        if (value == request.groupValue) label,
    ].firstOrNull;
    final custom = request.groupValue != 'all';
    return NgSettingsPage(
      title: s.title,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Wrap(
            spacing: ngPillGap,
            runSpacing: 8,
            children: [
              NgPill(
                label: s.all(n: request.totalCount),
                chosen: !_onlyShown,
                icon: !_onlyShown ? 'check' : null,
                onPressed: () => setState(() => _onlyShown = false),
              ),
              NgPill(
                label: s.shown(n: request.shownCount),
                chosen: _onlyShown,
                icon: _onlyShown ? 'check' : null,
                onPressed: () => setState(() => _onlyShown = true),
              ),
              NgPill(
                label: custom && groupLabel != null ? groupLabel : s.group,
                chosen: custom,
                onPressed: () => unawaited(_pickGroup()),
              ),
              NgPill(label: s.more, onPressed: request.actions == null ? null : () => unawaited(_more())),
              NgPill(label: s.refresh, onPressed: request.busy || request.loading ? null : request.onRefresh),
            ],
          ),
        ),
        NgRow(
          label: s.search,
          icon: 'search',
          end: NgRowEnd.value(request.search.isEmpty ? s.searchAny : request.search),
          onPressed: () => unawaited(_search()),
        ),
        if (request.hasLowBandwidth)
          NgSwitchRow(
            label: s.hideLowBandwidth,
            value: request.hideLowBandwidth,
            onChanged: request.onHideLowBandwidth,
          ),
        if (request.loading)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 24, 12, 8),
            child: Center(child: NgSpinnerMark(size: 22)),
          )
        else if (request.totalCount == 0)
          _note(tokens, s.none)
        else if (shown.isEmpty)
          _note(tokens, s.noMatch),
        for (final c in shown.take(ngChannelsShown))
          NgRow(
            label: c.title,
            leading: SizedBox(
              width: 48,
              child: Text(
                c.number ?? '',
                maxLines: 1,
                style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w600, tabular: true),
              ),
            ),
            end: NgRowEnd.custom(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (c.locked) ...[NgGlyph('lock', size: 14, color: tokens.textTertiary), const SizedBox(width: 8)],
                  if (c.group != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Text(
                        c.group!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500),
                      ),
                    ),
                  const SizedBox(width: 10),
                  NgCheckboxView(on: !c.hidden),
                ],
              ),
            ),
            onPressed: request.busy ? null : () => request.onToggle(c.id),
            onMenu: request.busy ? null : () => request.onEdit(c.id),
          ),
        if (shown.length > ngChannelsShown) _note(tokens, s.firstOnly(n: ngChannelsShown)),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Center(child: request.credit),
        ),
        _note(tokens, s.hint),
      ],
    );
  }

  Widget _note(NgTokens tokens, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
    child: Text(text, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
  );
}
