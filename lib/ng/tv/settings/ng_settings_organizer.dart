import 'package:flutter/material.dart';

import '../../../navigation/tv_screen_hooks.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';
import 'ng_settings.dart';

/// The row organizer (board set-08): handle, name and the row's own buttons; OK picks a row up (its end shows the
/// up and down marks), Up/Down move it, OK drops it, Back puts it back; Right reaches the row's buttons. Keith's
/// screen keeps the cursor and the keys; this paints its state.
Widget? ngOrganizer(BuildContext context, TvSettingsOrganizerRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  final tokens = NgTokens.of(context);
  return NgSettingsPage(
    title: r.title,
    children: [
      if (r.entries.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
          child: Text(r.emptyText, style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500)),
        ),
      NgDrawsOwnFocus(
        child: r.keys(
          Column(
            children: [
              for (var i = 0; i < r.entries.length; i++) ...[
                if (i > 0) const _Divider(),
                _OrganizerRow(request: r, index: i),
              ],
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Text(r.hint, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
      ),
    ],
  );
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: ngRowGap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Align(
        child: ColoredBox(
          color: NgTokens.of(context).innerLine,
          child: const SizedBox(height: 1, width: double.infinity),
        ),
      ),
    ),
  );
}

class _OrganizerRow extends StatelessWidget {
  const _OrganizerRow({required this.request, required this.index});

  final TvSettingsOrganizerRequest request;
  final int index;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final entry = request.entries[index];
    final moving = request.moving == index;
    final onRow = request.row == index && request.column == 0 && request.moving == null;
    final canMove = entry.movable && request.canReorder;
    return KeyedSubtree(
      key: request.rowKey(entry.key),
      child: NgRowView(
        label: entry.title,
        caption: entry.subtitle,
        state: onRow ? NgPartState.focus : NgPartState.rest,
        adjusting: moving,
        leading: NgGlyph(
          'drag',
          size: 16,
          color: moving ? tokens.accent : (canMove ? tokens.textSecondary : tokens.textTertiary.withValues(alpha: .4)),
        ),
        end: NgRowEnd.custom(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (moving) ...[
                NgGlyph('up', size: 14, color: tokens.textPrimary),
                const SizedBox(width: 8),
                NgGlyph('down', size: 14, color: tokens.textPrimary),
              ] else
                for (var c = 0; c < entry.actions.length; c++) ...[
                  if (c > 0) const SizedBox(width: 6),
                  _ActionChip(
                    action: entry.actions[c],
                    focused: request.row == index && request.column == c + 1 && request.moving == null,
                    onPressed: () => request.onTapAction(index, c + 1),
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({required this.action, required this.focused, required this.onPressed});

  final TvSettingsOrganizerAction action;
  final bool focused;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final on = action.value == true;
    final armed = action.armedLabel != null;
    final Color fg;
    Color? fill;
    if (!action.enabled) {
      fg = NgKit.disabledText;
    } else if (armed) {
      fg = tokens.textPrimary;
      fill = NgKit.error.withValues(alpha: .55);
    } else if (on) {
      fg = tokens.textPrimary;
      fill = tokens.accent.withValues(alpha: .28);
    } else {
      fg = action.destructive ? NgKit.error : tokens.textSecondary;
    }
    final label = armed ? action.armedLabel! : action.label;
    return GestureDetector(
      onTap: action.enabled ? onPressed : null,
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: focused ? tokens.accent : tokens.innerLine, width: focused ? 2 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (on) ...[NgGlyph('check', size: 12, color: fg, strokeWidth: 2.2), const SizedBox(width: 4)],
            Text(label, style: NgKit.text(12, 16, fg, weight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
