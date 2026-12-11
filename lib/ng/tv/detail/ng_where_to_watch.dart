import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../theme/ng_tokens.dart';

/// His `ExternalAccessScreen` as an NG page: the title, a search row, the country, then the streaming sources found for
/// it and the official sites, each opening the provider. The row menu key favourites a provider or sets its plan.
Widget? ngExternalAccess(BuildContext context, TvExternalAccessRequest r) => NgWhereToWatch(request: r);

class NgWhereToWatch extends StatelessWidget {
  const NgWhereToWatch({super.key, required this.request});

  final TvExternalAccessRequest request;

  Future<void> _menu(BuildContext context, TvAccessRow row) async {
    final choice = await showNgChoiceDialog<int>(
      context,
      title: row.name,
      options: [(0, row.preferred ? t.games.unfavorite : t.games.favorite), (1, t.services.setPlanLabel)],
    );
    if (choice == 0) row.onTogglePreferred?.call();
    if (choice == 1) row.onEditPlan?.call();
  }

  @override
  Widget build(BuildContext context) {
    final r = request;
    final empty = r.groups.every((g) => g.rows.isEmpty) && !r.loading;
    final tokens = NgTokens.of(context);
    final title = r.title.trim().isEmpty ? t.explore.detail.links : r.title;
    final children = [
      if (r.creator.trim().isNotEmpty) _Label(r.creator),
      NgRow(
        key: const ValueKey('ng-access-search'),
        label: r.query.isEmpty ? t.common.search : r.query,
        icon: 'search',
        onPressed: () async {
          final text = await showNgInputDialog(context, title: t.common.search, initial: r.query, required: false);
          if (text != null) r.onQuery(text.trim());
        },
      ),
      NgRow(
        key: const ValueKey('ng-access-country'),
        label: t.explore.detail.country,
        end: r.savingCountry ? NgRowEnd.spinner() : NgRowEnd.value(r.country),
        onPressed: r.savingCountry
            ? null
            : () async {
                final picked = await showNgChoiceDialog<String>(
                  context,
                  title: t.explore.detail.country,
                  options: [for (final c in r.countries) (c, c)],
                  current: r.country,
                );
                if (picked != null) r.onCountry(picked);
              },
      ),
      if (r.loading) NgRow(label: t.common.loading, end: NgRowEnd.spinner(), onPressed: null),
      for (final group in r.groups)
        if (group.rows.isNotEmpty) ...[
          _Label(group.label),
          for (final row in group.rows)
            NgRow(
              key: ValueKey('ng-access-${group.label}-${row.id}'),
              label: row.name,
              caption: row.caption,
              icon: row.preferred ? 'star' : 'play',
              end: row.onOpen == null ? null : NgRowEnd.chevron(),
              onPressed: row.onOpen,
              onMenu: row.onTogglePreferred == null ? null : () => _menu(context, row),
            ),
          if (group.note != null) _Label(group.note!),
        ],
      if (empty) _Label(t.messages.noResultsFound),
    ];
    return Scaffold(
      backgroundColor: tokens.base,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(96, 56, 96, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: NgKit.text(34, 42, const Color(0xFFF6EFE7), weight: FontWeight.w700)),
            const SizedBox(height: 16),
            Expanded(child: NgSheetList(children: children)),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 2), child: NgGroupLabel(text));
}
