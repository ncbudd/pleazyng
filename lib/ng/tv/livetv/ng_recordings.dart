import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../utils/media_image_helper.dart' show ImageType;
import '../../core/livetv/ng_recordings_model.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../parts/ng_art.dart';
import '../theme/ng_tokens.dart';

/// The Recordings tab of `liv-03`: Recorded, Coming up, Series and Problems chips with their counts, and a list of
/// rows (thumb, title, a line of facts, size or a red "Recording" badge). OK does the row's main thing (play,
/// extend, cancel with Keith's confirm) or opens a group of one show's recordings; Hold OK (or Right) lists every
/// action Keith's Recordings tab had for that row. The source does the work and keeps Keith's confirms and
/// snackbars.
class NgRecordings extends StatefulWidget {
  const NgRecordings({
    super.key,
    required this.source,
    required this.onUp,
    this.hostNode,
    this.refreshEvery = const Duration(seconds: 30),
  });

  final NgRecordingsSource source;

  /// Up from the chips: back to the page's tabs.
  final VoidCallback onUp;

  /// Holds focus while any of the page's rows or chips does, so the page's Back step can tell.
  final FocusNode? hostNode;

  /// Keith refreshed the tab every 30 s while it showed; tests pass a long one.
  final Duration refreshEvery;

  @override
  State<NgRecordings> createState() => NgRecordingsState();
}

class NgRecordingsState extends State<NgRecordings> {
  Timer? _timer;
  NgRecChip _chip = NgRecChip.recorded;
  NgRecItem? _group;
  final FocusNode _groupFirst = FocusNode(debugLabel: 'ltv-rec-group-first');
  final Map<NgRecChip, FocusNode> _chipNodes = {
    for (final c in NgRecChip.values) c: FocusNode(debugLabel: 'ltv-rec-chip-$c'),
  };

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
    unawaited(widget.source.reload());
    _timer = Timer.periodic(widget.refreshEvery, (_) {
      if (mounted && TickerMode.valuesOf(context).enabled) unawaited(widget.source.reload());
    });
  }

  @override
  void didUpdateWidget(NgRecordings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      oldWidget.source.removeListener(_changed);
      widget.source.addListener(_changed);
      unawaited(widget.source.reload());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.source.removeListener(_changed);
    for (final n in _chipNodes.values) {
      n.dispose();
    }
    _groupFirst.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // A group whose recordings are gone (deleted from inside it) closes.
    final group = _group;
    if (group != null && !widget.source.items(NgRecChip.recorded).any((i) => i.id == group.id)) {
      _group = null;
    } else if (group != null) {
      _group = widget.source.items(NgRecChip.recorded).firstWhere((i) => i.id == group.id);
    }
    setState(() {});
  }

  String _chipLabel(NgRecChip chip) {
    final d = t.ng.s3c.recordings;
    final label = switch (chip) {
      NgRecChip.recorded => d.chipRecorded,
      NgRecChip.comingUp => d.chipComingUp,
      NgRecChip.series => d.chipSeries,
      NgRecChip.problems => d.chipProblems,
    };
    final n = widget.source.count(chip);
    return n == 0 ? label : '$label $n';
  }

  Future<void> _menu(NgRecItem item) async {
    if (item.actions.isEmpty) return;
    final action = await showNgChoiceDialog<NgRecAction>(
      context,
      title: item.title,
      options: [for (final a in item.actions) (a, widget.source.label(item, a))],
    );
    if (!mounted || action == null) return;
    await widget.source.run(context, item, action);
  }

  Future<void> _open(NgRecItem item) async {
    if (item.kind == NgRecKind.group) {
      setState(() => _group = item);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _groupFirst.context != null) _groupFirst.requestFocus();
      });
      return;
    }
    final primary = item.primary;
    if (primary != null) {
      await widget.source.run(context, item, primary);
    } else {
      await _menu(item);
    }
  }

  KeyEventResult _onChipKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
      widget.onUp();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_group != null && event.logicalKey.isBackKey) {
      if (event is KeyDownEvent) {
        final group = _group;
        setState(() => _group = null);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && group != null) _chipNodes[_chip]!.requestFocus();
        });
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final source = widget.source;
    return Focus(
      focusNode: widget.hostNode,
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: _body(tokens, source),
    );
  }

  Widget _body(NgTokens tokens, NgRecordingsSource source) {
    if (source.loading) return const SizedBox.shrink();
    final message = source.message;
    if (message != null) {
      return Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 40),
          child: NgStateBlock(icon: 'live', title: message),
        ),
      );
    }
    final total = [for (final c in NgRecChip.values) source.count(c)].fold<int>(0, (a, b) => a + b);
    if (total == 0) {
      return Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 40),
          child: NgStateBlock(icon: 'live', title: source.notice ?? t.liveTv.noScheduledRecordings),
        ),
      );
    }
    final group = _group;
    final shown = group?.children ?? source.items(_chip);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (group == null)
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onChipKey,
            child: Row(
              children: [
                for (final chip in NgRecChip.values) ...[
                  NgChip(
                    key: ValueKey('ng-rec-chip-${chip.name}'),
                    label: _chipLabel(chip),
                    chosen: chip == _chip,
                    focusNode: _chipNodes[chip],
                    onPressed: () => setState(() => _chip = chip),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          )
        else
          Row(
            children: [
              NgGlyph('left', size: 14, color: tokens.textTertiary),
              const SizedBox(width: 8),
              Text(group.title, style: NgKit.text(14, 20, tokens.textPrimary, weight: FontWeight.w700)),
              const SizedBox(width: 10),
              Text(group.meta, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
            ],
          ),
        const SizedBox(height: 12),
        if (source.notice case final notice?)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(notice, style: NgKit.text(12, 16, NgKit.error, weight: FontWeight.w500)),
          ),
        Expanded(
          child: shown.isEmpty
              ? Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Text(
                    t.ng.s3c.recordings.nothing,
                    style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                  ),
                )
              : NgSheetList(
                  key: ValueKey('ng-rec-list-${group?.id ?? _chip.name}'),
                  fadeColor: tokens.base,
                  gap: 6,
                  children: [
                    for (var i = 0; i < shown.length; i++)
                      _row(tokens, shown[i], node: group != null && i == 0 ? _groupFirst : null),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _row(NgTokens tokens, NgRecItem item, {FocusNode? node}) {
    final badge = item.recordingNow;
    final Widget? end = badge
        ? NgRowEnd.custom(
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: const BoxDecoration(color: NgKit.error, shape: BoxShape.circle),
                  child: const SizedBox(width: 10, height: 10),
                ),
                const SizedBox(width: 8),
                Text(t.iptv.recordingInProgressLocal, style: NgKit.text(14, 20, NgKit.error, weight: FontWeight.w700)),
              ],
            ),
          )
        : item.kind == NgRecKind.group
        ? NgRowEnd.value(item.size ?? '')
        : item.size != null
        ? NgRowEnd.value(item.size!, chevron: false)
        : null;
    return NgRow(
      key: ValueKey('ng-rec-${item.id}'),
      label: item.title,
      caption: item.problem ? null : item.meta,
      error: item.problem ? item.meta : null,
      height: 60,
      focusNode: node,
      leading: _thumb(tokens, item),
      end: end,
      onPressed: () => unawaited(_open(item)),
      onMenu: item.actions.isEmpty || item.kind == NgRecKind.group ? null : () => unawaited(_menu(item)),
    );
  }

  Widget _thumb(NgTokens tokens, NgRecItem item) {
    const w = 80.0;
    const h = 45.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: w,
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: tokens.restFill),
            if (item.artPath != null)
              NgArt(path: item.artPath, serverId: item.artServerId, width: w, height: h, type: ImageType.art)
            else
              Center(child: NgGlyph(item.glyph, size: 18, color: tokens.textTertiary)),
          ],
        ),
      ),
    );
  }
}
