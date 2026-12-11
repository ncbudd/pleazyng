import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/main_screen_scope.dart';
import '../../../navigation/tv_screen_hooks.dart';

import '../../../widgets/dialog_action_button.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../onboarding/ng_onb_page.dart' show NgClock;
import '../player/ng_track_dialogs.dart' show ngInkTheme;
import '../theme/ng_tokens.dart';

/// The Requests tab (`hb-04`) over Keith's RequestsScreen: his Discover and category filters, his search, refresh and
/// load more, and one row per request with its status words on the right. OK opens his request dialog
/// ([NgRequestDetail]). His screen holds the data and the methods; this only draws them. He does not expose approve
/// or decline (the screen "never exposes administrative actions"), so the board's Right-menu is not built.
class NgRequestsPage extends StatefulWidget {
  const NgRequestsPage({super.key, required this.request, this.showClock = true});

  final TvRequestsRequest request;
  final bool showClock;

  @override
  State<NgRequestsPage> createState() => _NgRequestsPageState();
}

class _NgRequestsPageState extends State<NgRequestsPage> {
  Future<void> _search() async {
    final r = widget.request;
    final text = await showNgInputDialog(context, title: t.common.search, initial: r.query, required: false);
    if (!mounted || text == null) return;
    r.onSearch(text.trim());
  }

  KeyEventResult _leftToRail(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      MainScreenFocusScope.of(context, listen: false)?.focusSidebar();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _chipsKey(FocusNode node, KeyEvent event) {
    // Left from the first chip leaves for the rail; between chips it moves as usual.
    if (widget.request.entryFocus.hasFocus) return _leftToRail(node, event);
    return KeyEventResult.ignored;
  }

  Widget _chips() {
    final r = widget.request;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _chipsKey,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          children: [
            NgChip(
              key: const ValueKey('ng-requests-discover'),
              label: r.discoverLabel,
              chosen: r.discover,
              focusNode: r.entryFocus,
              onPressed: () => r.onDiscover(!r.discover),
            ),
            for (final (id, label) in r.categories) ...[
              const SizedBox(width: 8),
              NgChip(
                key: ValueKey('ng-requests-cat-$id'),
                label: label,
                chosen: r.selectedCategory == id,
                onPressed: () => r.onCategory(id),
              ),
            ],
            const SizedBox(width: 18),
            NgChip(
              key: const ValueKey('ng-requests-search'),
              label: r.query.isEmpty ? t.common.search : r.query,
              icon: 'search',
              onPressed: () => unawaited(_search()),
            ),
            const SizedBox(width: 8),
            NgChip(
              key: const ValueKey('ng-requests-refresh'),
              label: t.common.refresh,
              icon: 'refresh',
              enabled: !r.loading,
              onPressed: r.onRefresh,
            ),
          ],
        ),
      ),
    );
  }

  Widget _message(String text) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.only(top: 24),
      child: NgStateBlock(icon: 'inbox', title: text, body: ''),
    ),
  );

  Widget _body() {
    final r = widget.request;
    if (r.revoked) return _message(t.seerr.permissionRevoked);
    if (r.failed && r.rows.isEmpty) return _message(t.seerr.requestsLoadFailed);
    if (r.rows.isEmpty) {
      return r.loading ? const SizedBox.shrink() : _message(t.messages.noResultsFound);
    }
    final more = r.hasMore && !r.loading;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _leftToRail,
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 6, bottom: 24),
        clipBehavior: Clip.none,
        itemExtent: 52,
        itemCount: r.rows.length + (more ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= r.rows.length) {
            return NgRow(
              key: const ValueKey('ng-requests-more'),
              label: t.fileSources.loadMore,
              onPressed: r.onLoadMore,
            );
          }
          final row = r.rows[index];
          return NgRow(
            key: ValueKey('ng-request-${row.id}'),
            label: row.is4k ? '${row.title} · 4K' : row.title,
            onPressed: () => r.onOpen(row.id),
            end: NgRowEnd.value(row.status, chevron: false),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final r = widget.request;
    final left = tokens.contentLeft - tokens.railRestWidth;
    final d = t.ng.s3c.requests;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: left,
          top: 20,
          right: tokens.contentRightInset + (widget.showClock ? 78 : 0),
          child: NgPageTitle(r.title, count: r.rows.isEmpty ? null : d.count(n: r.rows.length)),
        ),
        Positioned(left: left, top: 68, right: tokens.contentRightInset, child: _chips()),
        Positioned(left: left, top: 112, right: tokens.contentRightInset, bottom: 52, child: _body()),
        if (widget.showClock) Positioned(top: 27, right: tokens.contentRightInset, child: const NgClock()),
        if (r.rows.isNotEmpty)
          Positioned(
            left: left,
            bottom: 22,
            child: IgnorePointer(child: NgKeyHints([('OK', d.hintOk)])),
          ),
        if (r.loading && r.rows.isEmpty) Positioned(left: left, top: 120, child: const NgSpinnerMark(size: 22)),
      ],
    );
  }
}

/// One request's dialog (`dlg-12`) over Keith's `_RequestDetail`: the status words, the overview, an error line and his
/// buttons, Close first (it takes focus).
class NgRequestDetail extends StatelessWidget {
  const NgRequestDetail({super.key, required this.request});

  final TvRequestDetailRequest request;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return NgCentered(
      child: NgDialogCard(
        title: request.title,
        width: 520,
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(request.status, style: NgKit.text(14, 20, tokens.textPrimary, weight: FontWeight.w600)),
              if (request.overview.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(request.overview, style: NgKit.text(13, 19, tokens.textSecondary, weight: FontWeight.w500)),
              ],
              if (request.error != null) ...[
                const SizedBox(height: 10),
                Text(request.error!, style: NgKit.text(13, 19, NgKit.error, weight: FontWeight.w500)),
              ],
            ],
          ),
        ),
        actions: [
          for (var i = 0; i < request.actions.length; i++)
            NgPill(
              key: ValueKey('ng-request-action-$i'),
              label: request.actions[i].label,
              autofocus: i == 0,
              enabled: request.actions[i].onPressed != null,
              onPressed: request.actions[i].onPressed ?? () {},
            ),
        ],
      ),
    );
  }
}

/// His yes/no question as the S3 confirm (`dlg-02`).
Future<bool?> ngConfirm(BuildContext context, TvConfirmRequest r) => showNgConfirm(
  context,
  title: r.title,
  body: r.body,
  confirmLabel: r.confirmLabel,
  keepLabel: r.cancelLabel,
  destructive: r.destructive,
);

/// His AlertDialog or SimpleDialog as the NG dialog card: the title and body carry over, his buttons become pills
/// (a button whose label is not plain text stays as it is). Anything else is left to him.
Widget? ngDialogShell(BuildContext context, Widget dialog) {
  String? textOf(Widget? w) => w is Text ? w.data : null;
  Widget pill(Widget a, bool first) {
    if (a is DialogActionButton) {
      return NgPill(
        label: a.label,
        autofocus: a.autofocus,
        destructive: false,
        enabled: a.onPressed != null,
        onPressed: a.onPressed ?? () {},
      );
    }
    final label = switch (a) {
      TextButton(child: final c) => textOf(c),
      FilledButton(child: final c) => textOf(c),
      ElevatedButton(child: final c) => textOf(c),
      OutlinedButton(child: final c) => textOf(c),
      _ => null,
    };
    final press = switch (a) {
      TextButton(onPressed: final p) => p,
      FilledButton(onPressed: final p) => p,
      ElevatedButton(onPressed: final p) => p,
      OutlinedButton(onPressed: final p) => p,
      _ => null,
    };
    if (label == null) return a;
    return NgPill(label: label, enabled: press != null, onPressed: press ?? () {});
  }

  Widget body(Widget? w) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
      child: Material(
        type: MaterialType.transparency,
        child: ngInkTheme(context, SingleChildScrollView(child: w)),
      ),
    ),
  );
  if (dialog is AlertDialog) {
    final title = textOf(dialog.title);
    if (title == null) return null;
    final content = dialog.content;
    final plain = content is Text ? content.data : null;
    final actions = dialog.actions ?? const <Widget>[];
    return NgCentered(
      child: NgDialogCard(
        title: title,
        body: plain,
        width: plain == null ? 560 : 420,
        content: plain == null && content != null ? body(content) : null,
        actions: [for (var i = 0; i < actions.length; i++) pill(actions[i], i == 0)],
      ),
    );
  }
  if (dialog is SimpleDialog) {
    final title = textOf(dialog.title);
    if (title == null) return null;
    return NgCentered(
      child: NgDialogCard(
        title: title,
        content: body(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final c in dialog.children ?? const <Widget>[])
                if (c is SimpleDialogOption && textOf(c.child) != null)
                  NgRow(label: textOf(c.child)!, enabled: c.onPressed != null, onPressed: c.onPressed ?? () {})
                else
                  c,
            ],
          ),
        ),
      ),
    );
  }
  return null;
}

/// A dialog around his own form: the NG dialog card holds his widgets, then the cancel and confirm pills.
Future<bool?>? ngFormDialog(BuildContext context, TvFormDialogRequest r) => showNgOverlay<bool>(
  context,
  name: 'dlg-form',
  builder: (context) => NgCentered(
    child: NgDialogCard(
      title: r.title,
      body: r.description,
      width: 560,
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
          child: Material(
            type: MaterialType.transparency,
            child: ngInkTheme(context, SingleChildScrollView(child: r.body)),
          ),
        ),
      ),
      actions: [
        NgPill(label: r.cancelLabel, onPressed: () => Navigator.of(context).pop(false)),
        NgPill(label: r.confirmLabel, destructive: r.destructive, onPressed: () => Navigator.of(context).pop(true)),
      ],
    ),
  ),
);

/// His `showTextInputDialog` drawn as the NG input dialog (own on-screen keyboard).
Future<String?>? ngTextInput(BuildContext context, TvTextInputRequest r) => showNgInputDialog(
  context,
  title: r.title,
  initial: r.initial,
  placeholder: r.hint ?? r.label,
  saveLabel: r.confirmLabel,
  obscure: r.obscure,
  required: !r.allowEmpty,
);

/// His `showOptionPickerDialog` drawn as the NG choice dialog; the answer is the index.
Future<int?>? ngChoice(BuildContext context, TvChoiceRequest r) {
  // A short list of single lines is the kit dialog; a long list, option captions or a description take a side sheet.
  if (r.labels.length <= 7 && r.captions == null && r.description == null) {
    return showNgChoiceDialog<int>(
      context,
      title: r.title,
      options: [for (var i = 0; i < r.labels.length; i++) (i, r.labels[i])],
      current: r.current,
    );
  }
  final current = r.current ?? -1;
  return showNgOverlay<int>(
    context,
    name: 'ng-choice-sheet',
    dim: NgKit.sheetDim,
    motion: NgOverlayMotion.fromRight,
    builder: (sheet) => NgSheetFrame(
      title: r.title,
      subtitle: r.description,
      width: 460,
      child: NgSheetList(
        // Open with the chosen row a few rows down (rows are 32 tall, 40 with a caption).
        initialOffset: current < 4 ? 0 : (current - 3) * (r.captions == null ? 34.0 : 42.0),
        children: [
          for (var i = 0; i < r.labels.length; i++)
            NgChoiceRow(
              label: r.labels[i],
              caption: r.captions?[i],
              chosen: i == current,
              autofocus: i == (current < 0 ? 0 : current),
              onPressed: () => Navigator.of(sheet).pop(i),
            ),
        ],
      ),
    ),
  );
}
