import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../focus/back_press.dart';
import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// His Find Next Filters sheet as the NG side panel: one row per filter with its value, each opening a page of
/// choices inside the panel (Back returns to the rows), the extra actions below, and Apply.
Future<TvFilterResult?>? ngFilterSheet(BuildContext context, TvFilterRequest request) => showNgOverlay<TvFilterResult>(
  context,
  name: 'ng-filter-sheet',
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  builder: (_) => NgFilterSheet(request: request),
);

class NgFilterSheet extends StatefulWidget {
  const NgFilterSheet({super.key, required this.request});

  final TvFilterRequest request;

  @override
  State<NgFilterSheet> createState() => _NgFilterSheetState();
}

class _NgFilterSheetState extends State<NgFilterSheet> {
  late final Map<String, String?> _values = {for (final s in widget.request.sections) s.id: s.current};
  String? _page; // the section whose choices are open
  String? _from; // the section row focus returns to
  final BackPressGate _backGate = BackPressGate();

  TvFilterRequest get _r => widget.request;

  void _go(String? page) => setState(() {
    if (page != null) _from = page;
    _page = page;
  });

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!event.logicalKey.isBackKey || _page == null) return KeyEventResult.ignored;
    return _backGate.handle(event, () => _go(null));
  }

  void _systemBack() {
    if (_page == null) {
      unawaited(Navigator.maybePop(context));
    } else {
      _go(null);
    }
  }

  void _finish([String? action]) => Navigator.of(context).pop(TvFilterResult(values: Map.of(_values), action: action));

  String _labelOf(TvFilterSection section) {
    final value = _values[section.id];
    for (final (v, label) in section.options) {
      if (v == value) return label;
    }
    return section.options.isEmpty ? '' : section.options.first.$2;
  }

  List<Widget> _rows() {
    final first = _r.sections.isEmpty ? null : _r.sections.first.id;
    return [
      for (final section in _r.sections)
        NgRow(
          key: ValueKey('ng-filter-${section.id}'),
          label: section.title,
          icon: 'filter',
          autofocus: _from == null ? section.id == first : _from == section.id,
          end: NgRowEnd.value(_labelOf(section)),
          onPressed: () => _go(section.id),
        ),
      for (final (id, label, glyph) in _r.actions)
        NgRow(key: ValueKey('ng-filter-action-$id'), label: label, icon: glyph, onPressed: () => _finish(id)),
      NgRow(
        key: const ValueKey('ng-filter-apply'),
        label: _r.applyLabel,
        icon: 'check',
        autofocus: _r.sections.isEmpty,
        onPressed: _finish,
      ),
    ];
  }

  List<Widget> _choices(TvFilterSection section) => [
    for (final (value, label) in section.options)
      NgChoiceRow(
        key: ValueKey('ng-filter-choice-${section.id}-$label'),
        label: label,
        small: true,
        chosen: value == _values[section.id],
        autofocus: value == _values[section.id],
        onPressed: () {
          _values[section.id] = value;
          _go(null);
        },
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final page = _page;
    final section = page == null ? null : _r.sections.firstWhere((s) => s.id == page);
    return SystemBackHandler(
      onBack: _systemBack,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        child: NgSheetFrame(
          key: ValueKey('ng-filter-page-${page ?? 'rows'}'),
          title: section?.title ?? _r.title,
          hints: section == null ? ngBackCloses() : [(t.ng.s3.kit.keyBack, _r.title)],
          child: NgSheetList(children: section == null ? _rows() : _choices(section)),
        ),
      ),
    );
  }
}
