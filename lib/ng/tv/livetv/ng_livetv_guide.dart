import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/dpad_select_long_press_controller.dart';
import '../../../i18n/locale_preferences.dart';
import '../../../i18n/strings.g.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_program.dart';
import '../../core/livetv/ng_livetv_model.dart';
import '../home/ng_captions.dart';
import '../kit/ng_buttons.dart' show NgPillView, NgStatusBadge;
import '../kit/ng_capsule.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../theme/ng_tokens.dart';

/// What OK and Hold OK do on the guide; the page wires them to Keith's tuning and programme sheet.
class NgGuideCallbacks {
  const NgGuideCallbacks({
    required this.onTune,
    required this.onProgram,
    required this.onUp,
    required this.onLeft,
    this.onFocusChanged,
  });

  final void Function(LiveTvChannel channel) onTune;
  final void Function(LiveTvChannel channel, LiveTvProgram program) onProgram;

  /// Up from the first row: the page's tab strip takes focus.
  final VoidCallback onUp;

  /// Left from the channel column: the rail.
  final VoidCallback onLeft;

  /// Tells the page what the cursor is on (the key hints depend on it).
  final void Function(bool onChannel)? onFocusChanged;
}

/// The Guide of `liv-01`: the focused programme's strip, a time ruler, and one row per channel (number, name and
/// that channel's programmes laid out in time). The data and the rules (windows, favourites, recording badges)
/// are Keith's; this only draws them and moves a cursor over them.
///
/// The whole grid is one focus holder (like Keith's guide) because a six-hour timeline of 80 channels is far too
/// many focus nodes; the cursor is a row and a column (the channel cell, or a programme).
class NgGuide extends StatefulWidget {
  const NgGuide({super.key, required this.source, required this.callbacks, this.focusNode, this.stripTop = 0});

  final NgLiveTvSource source;
  final NgGuideCallbacks callbacks;
  final FocusNode? focusNode;
  final double stripTop;

  @override
  State<NgGuide> createState() => NgGuideState();
}

class NgGuideState extends State<NgGuide> {
  static const double channelWidth = 156;
  static const double rowHeight = 42;
  static const double rowGap = 5;
  static const double headerRow = 30;
  static const double rulerHeight = 24;
  static const double stripHeight = 132;
  static const double buttonsHeight = 34;
  static const double minutesVisible = 120;

  FocusNode? _ownNode;
  FocusNode get _node => widget.focusNode ?? (_ownNode ??= FocusNode(debugLabel: 'ltv-guide'));
  final ScrollController _vertical = ScrollController();
  final ValueNotifier<double> _hOffset = ValueNotifier(0);
  final DpadSelectLongPressController _select = DpadSelectLongPressController();
  Timer? _clock;

  int _row = 0; // index into source.rows (always a channel row)
  int _col = 0; // 0 channel, 1 programme
  int? _btn; // the header button the cursor is on (0 Watch, 1 Record, 2 More), null = in the grid
  LiveTvProgram? _program;
  int? _anchorEpoch;
  int? _pendingEpoch; // keep this moment under the cursor after a window reload
  double _viewWidth = 800;
  bool _positioned = false;
  DateTime _lastStart = DateTime.fromMillisecondsSinceEpoch(0);

  NgLiveTvSource get _src => widget.source;

  @override
  void initState() {
    super.initState();
    _src.addListener(_sourceChanged);
    _node.addListener(_focusChanged);
    _lastStart = _src.windowStart;
    if (!_src.programsLoading && _src.rows.isNotEmpty) _initialPosition();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(NgGuide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      oldWidget.source.removeListener(_sourceChanged);
      widget.source.addListener(_sourceChanged);
    }
  }

  @override
  void dispose() {
    _src.removeListener(_sourceChanged);
    _node.removeListener(_focusChanged);
    _clock?.cancel();
    _vertical.dispose();
    _hOffset.dispose();
    _ownNode?.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (mounted) setState(() {});
    widget.callbacks.onFocusChanged?.call(_col == 0);
  }

  void _sourceChanged() {
    if (!mounted) return;
    final rows = _src.rows;
    if (_row >= rows.length || rows.isEmpty || rows[_row].isHeader) _row = _firstChannelRow(rows);
    // A reload orphans the focused programme (identity); find it again by time.
    if (_col == 1 && _program != null && !_programs(_row).any((p) => identical(p, _program))) {
      final epoch = _pendingEpoch ?? _anchorEpoch ?? _program!.beginsAt;
      _pendingEpoch = null;
      _program = epoch == null ? null : _near(_row, epoch);
      if (_program == null) _col = 0;
    }
    if (!_positioned && !_src.programsLoading && rows.isNotEmpty) _initialPosition();
    if (_lastStart != _src.windowStart) {
      _lastStart = _src.windowStart;
      _scrollTimeline(animate: false, toNow: _program == null);
    }
    setState(() {});
  }

  int _firstChannelRow(List<NgLtvRow> rows) {
    final i = rows.indexWhere((r) => !r.isHeader);
    return i < 0 ? 0 : i;
  }

  // ---- Public ----

  /// Hand focus to the guide, landing on what airs now on the first row when nothing was focused yet.
  void focusContent() {
    _node.requestFocus();
    if (_col == 1 && _program == null) _initialPosition();
  }

  /// Moves the cursor to [channel] (a guide search result), and to [program] when it is given.
  Future<void> jumpTo(LiveTvChannel channel, {LiveTvProgram? program}) async {
    final begin = program?.startTime;
    if (begin != null) {
      final end = program!.endTime ?? begin;
      if (!(begin.isBefore(_src.windowEnd) && end.isAfter(_src.windowStart))) {
        await _src.setWindow(begin.subtract(const Duration(minutes: 30)));
        if (!mounted) return;
      }
    }
    final rows = _src.rows;
    final key = liveTvChannelScopeKey(channel);
    final index = rows.indexWhere((r) => !r.isHeader && liveTvChannelScopeKey(r.channel!) == key);
    if (index < 0) return;
    final target = program == null ? null : _programs(index).where((p) => p.beginsAt == program.beginsAt).firstOrNull;
    setState(() {
      _row = index;
      _col = target != null ? 1 : 0;
      _program = target;
      _anchorEpoch = target?.beginsAt;
    });
    _node.requestFocus();
    _scrollRow(animate: false);
    if (target != null) _scrollToProgram(target, animate: false);
  }

  /// Back to now: re-anchors the window and puts the cursor on what airs now.
  Future<void> goNow() async {
    await _src.jumpToNow();
    if (!mounted) return;
    setState(() {
      _col = 1;
      _program = _current(_row);
      _anchorEpoch = _program?.beginsAt;
    });
    _scrollTimeline(animate: true, toNow: true);
  }

  // ---- Data helpers ----

  List<LiveTvProgram> _programs(int row) {
    final rows = _src.rows;
    if (row < 0 || row >= rows.length || rows[row].isHeader) return const [];
    return _src.programsFor(rows[row].channel!);
  }

  LiveTvProgram? _current(int row) {
    final now = ngLtvClock().millisecondsSinceEpoch ~/ 1000;
    final list = _programs(row);
    for (final p in list) {
      if ((p.beginsAt ?? 0) <= now && (p.endsAt ?? 0) > now) return p;
    }
    for (final p in list) {
      if ((p.endsAt ?? 0) > now) return p;
    }
    return list.firstOrNull;
  }

  LiveTvProgram? _near(int row, int epoch) {
    LiveTvProgram? nearest;
    var best = 0;
    for (final p in _programs(row)) {
      final begin = p.beginsAt ?? 0;
      final end = p.endsAt ?? begin;
      if (begin <= epoch && end > epoch) return p;
      final d = begin > epoch ? begin - epoch : epoch - end;
      if (nearest == null || d < best) {
        nearest = p;
        best = d;
      }
    }
    return nearest;
  }

  int _anchorOf(LiveTvProgram p) {
    // The later of the programme's start and the left edge of what is on screen, so moving up or down stays in view.
    final viewLeft = _src.windowStart.millisecondsSinceEpoch ~/ 1000 + (_hOffset.value / _ppm * 60).round();
    final start = viewLeft;
    final begin = p.beginsAt ?? start;
    return begin < start ? start : begin;
  }

  void _initialPosition() {
    final rows = _src.rows;
    if (rows.isEmpty) return;
    _positioned = true;
    _row = _firstChannelRow(rows);
    _program = _current(_row);
    _col = _program == null ? 0 : 1;
    _anchorEpoch = _program == null ? null : _anchorOf(_program!);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollTimeline(animate: false, toNow: true);
    });
  }

  // ---- Geometry ----

  double get _ppm => math.max(2, (_viewWidth - channelWidth - 8) / minutesVisible);
  double get _timelineWidth => _src.windowEnd.difference(_src.windowStart).inMinutes * _ppm;
  double get _laneWidth => _viewWidth - channelWidth - 8;

  double _xOfEpoch(int epoch) => (epoch - _src.windowStart.millisecondsSinceEpoch ~/ 1000) / 60 * _ppm;

  void _scrollTimeline({required bool animate, bool toNow = false}) {
    final max = math.max(0.0, _timelineWidth - _laneWidth);
    double target;
    if (toNow) {
      final now = ngLtvClock().millisecondsSinceEpoch ~/ 1000;
      target = _xOfEpoch(now) - _ppm * 20; // twenty minutes of context before the line
    } else {
      target = _hOffset.value;
    }
    _hOffset.value = target.clamp(0.0, max);
  }

  void _scrollToProgram(LiveTvProgram p, {bool animate = true}) {
    final startEpoch = _src.windowStart.millisecondsSinceEpoch ~/ 1000;
    final endEpoch = _src.windowEnd.millisecondsSinceEpoch ~/ 1000;
    final left = _xOfEpoch(math.max(p.beginsAt ?? startEpoch, startEpoch));
    final right = _xOfEpoch(math.min(p.endsAt ?? endEpoch, endEpoch));
    var target = _hOffset.value;
    if (left < target) {
      target = left - 8;
    } else if (right > target + _laneWidth) {
      target = math.min(left, right - _laneWidth) - 0;
    }
    final max = math.max(0.0, _timelineWidth - _laneWidth);
    target = target.clamp(0.0, max);
    if (target != _hOffset.value) _hOffset.value = target;
  }

  double _rowTop(int row) {
    final rows = _src.rows;
    var y = 0.0;
    for (var i = 0; i < row && i < rows.length; i++) {
      y += rows[i].isHeader ? headerRow : rowHeight + rowGap;
    }
    return y;
  }

  void _scrollRow({bool animate = true}) {
    if (!_vertical.hasClients) return;
    final top = _rowTop(_row);
    final bottom = top + rowHeight;
    final view = _vertical.position.viewportDimension;
    var target = _vertical.offset;
    // Keep one row of context above (the header too) when moving up, and the focused row in view going down.
    final above = _row > 0 && _src.rows[_row - 1].isHeader ? headerRow : 0.0;
    if (top - above < target) {
      target = top - above;
    } else if (bottom > target + view) {
      target = bottom - view + rowGap;
    }
    target = target.clamp(0.0, _vertical.position.maxScrollExtent);
    if (target == _vertical.offset) return;
    if (animate) {
      unawaited(_vertical.animateTo(target, duration: const Duration(milliseconds: 140), curve: NgKit.ease));
    } else {
      _vertical.jumpTo(target);
    }
  }

  // ---- Keys ----

  LiveTvChannel? get _channel {
    final rows = _src.rows;
    return _row >= 0 && _row < rows.length ? rows[_row].channel : null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final channel = _channel;
    if (SelectKeyUpSuppressor.consumeIfSuppressed(event)) return KeyEventResult.handled;
    if (_btn != null) return _buttonKeys(event, channel);

    if (key.isSelectKey && channel != null) {
      final program = _col == 1 ? _program : null;
      final row = _row;
      return _select.handleKeyEvent(
        event,
        isOwnerActive: () => mounted && _row == row && _channel != null,
        onShortPress: () {
          // OK on a programme that is airing now tunes straight in; the info sheet is Hold OK or Menu.
          final now = ngLtvClock().millisecondsSinceEpoch ~/ 1000;
          final airing =
              program != null &&
              program.beginsAt != null &&
              program.endsAt != null &&
              now >= program.beginsAt! &&
              now < program.endsAt!;
          if (program != null && !airing) {
            widget.callbacks.onProgram(channel, program);
          } else {
            widget.callbacks.onTune(channel);
          }
        },
        onLongPress: () {
          _select.reset();
          if (program != null) {
            widget.callbacks.onProgram(channel, program);
          } else {
            _src.toggleFavorite(channel);
          }
        },
      );
    }
    if (key.isContextMenuKey && event is KeyDownEvent && channel != null) {
      if (_col == 1 && _program != null) {
        widget.callbacks.onProgram(channel, _program!);
      } else {
        _src.toggleFavorite(channel);
      }
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      if (event is KeyDownEvent) unawaited(goNow());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward || key == LogicalKeyboardKey.mediaRewind) {
      if (event is KeyDownEvent) {
        unawaited(_shift(key == LogicalKeyboardKey.mediaFastForward ? 2 : -2));
      }
      return KeyEventResult.handled;
    }
    if (key.isDownKey) return _vertical1(1);
    if (key.isUpKey) return _vertical1(-1);
    if (key.isRightKey) return _right();
    if (key.isLeftKey) return _left();
    return KeyEventResult.ignored;
  }

  /// The programme the header describes (the cursor's, else the channel's current one).
  LiveTvProgram? get _shown => _col == 1 ? _program : (_channel == null ? null : _current(_row));

  int get _buttonCount => _shown == null ? 1 : 3;

  KeyEventResult _buttonKeys(KeyEvent event, LiveTvChannel? channel) {
    final key = event.logicalKey;
    if (key.isSelectKey) {
      if (event is KeyDownEvent) return KeyEventResult.handled;
      if (event is KeyUpEvent && channel != null) _pressButton(channel);
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (key.isRightKey) {
      setState(() => _btn = math.min(_buttonCount - 1, _btn! + 1));
    } else if (key.isLeftKey) {
      if (_btn! > 0) {
        setState(() => _btn = _btn! - 1);
      } else {
        widget.callbacks.onLeft();
      }
    } else if (key.isDownKey) {
      setState(() => _btn = null);
    } else if (key.isUpKey) {
      setState(() => _btn = null);
      widget.callbacks.onUp();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Watch tunes the channel; Record and More open Keith's programme sheet (his Record / Manage / series choices).
  void _pressButton(LiveTvChannel channel) {
    final program = _shown;
    switch (_btn) {
      case 0:
        widget.callbacks.onTune(channel);
      case 1 || 2:
        if (program != null) widget.callbacks.onProgram(channel, program);
    }
  }

  Future<void> _shift(int hours) async {
    final epoch = _program?.beginsAt ?? _anchorEpoch;
    _pendingEpoch = epoch == null ? null : epoch + hours * 3600;
    await _src.setWindow(_src.windowStart.add(Duration(hours: hours)));
    if (!mounted) return;
    setState(() {
      _anchorEpoch = _pendingEpoch;
      if (_col == 1) {
        _program = _pendingEpoch == null ? null : _near(_row, _pendingEpoch!);
        if (_program == null) _col = 0;
      }
      _pendingEpoch = null;
    });
    if (_program != null) _scrollToProgram(_program!, animate: false);
  }

  KeyEventResult _vertical1(int delta) {
    final rows = _src.rows;
    var i = _row + delta;
    while (i >= 0 && i < rows.length && rows[i].isHeader) {
      i += delta;
    }
    if (i < 0 || i >= rows.length) {
      if (delta < 0) {
        if (_channel != null) {
          setState(() => _btn = 0);
        } else {
          widget.callbacks.onUp();
        }
      }
      return KeyEventResult.handled;
    }
    setState(() {
      _row = i;
      if (_col == 1) {
        final anchor = _program == null ? null : _anchorOf(_program!);
        _anchorEpoch = anchor ?? _anchorEpoch;
        _program = anchor == null ? _current(_row) : _near(_row, anchor);
        if (_program == null) _col = 0;
      }
    });
    _scrollRow();
    if (_col == 1 && _program != null) _scrollToProgram(_program!);
    return KeyEventResult.handled;
  }

  KeyEventResult _right() {
    if (_col == 0) {
      final p = _current(_row);
      if (p != null) {
        setState(() {
          _col = 1;
          _program = p;
          _anchorEpoch = _anchorOf(p);
        });
        _scrollToProgram(p);
      }
      return KeyEventResult.handled;
    }
    final list = _programs(_row);
    final i = list.indexWhere((p) => identical(p, _program));
    if (i >= 0 && i + 1 < list.length) {
      final next = list[i + 1];
      setState(() {
        _program = next;
        _anchorEpoch = _anchorOf(next);
      });
      _scrollToProgram(next);
    } else if (i >= 0 && _src.windowEnd.isBefore(ngLtvClock().add(const Duration(days: 7)))) {
      // The end of the window: slide it forward three hours and carry on from the last programme's end.
      _pendingEpoch = _program?.endsAt;
      unawaited(_shiftForward());
    }
    return KeyEventResult.handled;
  }

  Future<void> _shiftForward() async {
    final epoch = _pendingEpoch;
    await _src.setWindow(_src.windowStart.add(const Duration(hours: 3)));
    if (!mounted) return;
    setState(() {
      _pendingEpoch = null;
      if (epoch != null) {
        _program = _near(_row, epoch) ?? _program;
        _anchorEpoch = epoch;
      }
    });
    if (_program != null) _scrollToProgram(_program!, animate: false);
  }

  KeyEventResult _left() {
    if (_col == 1) {
      final list = _programs(_row);
      final i = list.indexWhere((p) => identical(p, _program));
      if (i > 0) {
        final prev = list[i - 1];
        setState(() {
          _program = prev;
          _anchorEpoch = _anchorOf(prev);
        });
        _scrollToProgram(prev);
      } else {
        setState(() {
          _col = 0;
          _program = null;
        });
        _hOffset.value = _hOffset.value; // keep
      }
    } else {
      widget.callbacks.onLeft();
    }
    return KeyEventResult.handled;
  }

  // ---- Drawing ----

  String _clockText(DateTime t0) => DateFormat.jm(LocalePreferences.formattingLocaleName).format(t0);

  String _range(LiveTvProgram p) {
    final a = p.startTime;
    final b = p.endTime;
    if (a == null || b == null) return '';
    return t.ng.b7.livetv.timeRange(from: _clockText(a), to: _clockText(b));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final rows = _src.rows;
    final focused = _node.hasFocus && _btn == null;
    final channel = _channel;
    final shown = _col == 1 ? _program : (channel == null ? null : _current(_row));
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewWidth = constraints.maxWidth;
        return Focus(
          focusNode: _node,
          onKeyEvent: _onKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: stripHeight, child: _strip(tokens, channel, shown)),
              const SizedBox(height: 8),
              SizedBox(height: rulerHeight, child: _ruler(tokens)),
              Expanded(
                child: rows.isEmpty
                    ? const SizedBox.shrink()
                    : Stack(
                        children: [
                          ListView.builder(
                            controller: _vertical,
                            padding: const EdgeInsets.only(bottom: 8),
                            itemCount: rows.length,
                            itemExtentBuilder: (i, _) => rows[i].isHeader ? headerRow : rowHeight + rowGap,
                            itemBuilder: (context, i) => _rowWidget(tokens, rows[i], i, focused),
                          ),
                          Positioned(
                            left: channelWidth + 8,
                            right: 0,
                            top: 0,
                            bottom: 0,
                            child: IgnorePointer(child: _nowLine(tokens)),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// The header block of livetv-1080: the program in 20/700 with the LIVE tag, then the channel, number and air
  /// time on one line, then two lines of synopsis. No poster; the guide below carries the weight.
  Widget _strip(NgTokens tokens, LiveTvChannel? channel, LiveTvProgram? p) {
    if (channel == null) return const SizedBox.shrink();
    final d = t.ng.b7.livetv;
    final meta = <String>[
      channel.displayName,
      if (channel.number != null && channel.number!.isNotEmpty) t.liveTv.channelNumber(number: channel.number!),
      if (p != null && _range(p).isNotEmpty) _range(p),
      if (p?.premiere == true) d.newTag,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                p == null ? channel.displayName : p.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700),
              ),
            ),
            if (p != null && p.isCurrentlyAiring) ...[
              const SizedBox(width: 10),
              NgStatusBadge(t.liveTv.live, dot: true),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          p == null ? d.noProgramData : meta.join(NgCaptions.separator),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        if (p?.summary != null)
          Text(
            p!.summary!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: NgKit.text(13, 19, tokens.textBody, weight: FontWeight.w500),
          ),
        const Spacer(),
        _headerButtons(p),
      ],
    );
  }

  Widget _headerButtons(LiveTvProgram? p) {
    final d = t.ng.b7.livetv;
    final on = _node.hasFocus ? _btn : null;
    NgPartState st(int i) => on == i ? NgPartState.focus : NgPartState.rest;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NgPillView(label: d.watch, icon: 'play', state: st(0), height: buttonsHeight),
        if (p != null) ...[
          const SizedBox(width: 8),
          NgPillView(
            label: t.liveTv.record,
            icon: 'rec',
            iconColor: on == 1 ? null : NgKit.error,
            state: st(1),
            height: buttonsHeight,
          ),
          const SizedBox(width: 8),
          NgPillView(label: d.more, icon: 'more', state: st(2), height: buttonsHeight),
        ],
      ],
    );
  }

  Widget _ruler(NgTokens tokens) {
    final start = _src.windowStart;
    final slots = _src.windowEnd.difference(start).inMinutes ~/ 30;
    final style = NgKit.text(12, 16, tokens.textSecondary, weight: FontWeight.w600, tabular: true);
    return Stack(
      children: [
        Positioned(
          left: 4,
          top: 5,
          child: Text(
            _dayLabel(start).toUpperCase(),
            style: NgKit.text(10, 14, tokens.textTertiary, weight: FontWeight.w700).copyWith(letterSpacing: 1.2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: channelWidth + 8),
          child: ClipRect(
            child: ValueListenableBuilder<double>(
              valueListenable: _hOffset,
              builder: (context, h, child) => Transform.translate(offset: Offset(-h, 0), child: child),
              child: SizedBox(
                width: _timelineWidth,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var i = 0; i < slots; i++)
                      Positioned(
                        left: i * 30 * _ppm + 6,
                        top: 3,
                        child: Text(_clockText(start.add(Duration(minutes: 30 * i))), style: style),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// "Tonight" for an evening window today, else Today, Tomorrow or the weekday.
  String _dayLabel(DateTime start) {
    final now = ngLtvClock();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(start.year, start.month, start.day);
    final diff = day.difference(today).inDays;
    if (diff == 0) return start.hour >= 17 || now.hour >= 17 ? t.ng.b7.livetv.tonight : t.liveTv.today;
    if (diff == 1) return t.liveTv.tomorrow;
    return DateFormat.EEEE(LocalePreferences.formattingLocaleName).format(start);
  }

  Widget _nowLine(NgTokens tokens) {
    final now = ngLtvClock();
    if (now.isBefore(_src.windowStart) || !now.isBefore(_src.windowEnd)) return const SizedBox.shrink();
    final x = _xOfEpoch(now.millisecondsSinceEpoch ~/ 1000);
    return ClipRect(
      child: ValueListenableBuilder<double>(
        valueListenable: _hOffset,
        builder: (context, h, _) {
          final left = x - h;
          if (left < -2 || left > _laneWidth) return const SizedBox.shrink();
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: left - 1,
                top: 0,
                bottom: 0,
                child: Container(width: 2, color: tokens.accent.withValues(alpha: .85)),
              ),
              Positioned(
                left: left - 3,
                top: 0,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: tokens.textPrimary),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _rowWidget(NgTokens tokens, NgLtvRow row, int index, bool focused) {
    if (row.isHeader) {
      return Padding(
        padding: const EdgeInsets.only(top: 8, left: 4),
        child: Text(
          row.label!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w700),
        ),
      );
    }
    final channel = row.channel!;
    final isCursor = index == _row;
    final onChannel = isCursor && focused && _col == 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: rowGap),
      child: Row(
        children: [
          SizedBox(
            width: channelWidth,
            height: rowHeight,
            child: _channelCell(tokens, channel, onChannel, isCursor && _col == 0),
          ),
          const SizedBox(width: 8),
          Expanded(child: _lane(tokens, channel, index, isCursor, focused)),
        ],
      ),
    );
  }

  Widget _channelCell(NgTokens tokens, LiveTvChannel channel, bool hot, bool marked) {
    final fav = _src.isFavorite(channel);
    return DecoratedBox(
      // S5: focus alone turns the cell white with ink text (no ring).
      decoration: ShapeDecoration(
        color: hot ? NgCapsule.focusFill : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(NgCapsule.restRadius)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: Text(
                channel.number ?? '',
                maxLines: 1,
                style: NgKit.text(
                  13,
                  18,
                  hot ? const Color(0xFF4B5563) : tokens.textTertiary,
                  weight: FontWeight.w600,
                  tabular: true,
                ),
              ),
            ),
            Expanded(
              child: Text(
                channel.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(
                  14,
                  20,
                  hot
                      ? NgCapsule.ink
                      : marked
                      ? tokens.textPrimary
                      : tokens.textBody,
                  weight: hot ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
            if (channel.iptvParentalLocked) NgGlyph('lock', size: 12, color: tokens.textTertiary),
            if (fav) ...[const SizedBox(width: 4), NgGlyph('star', size: 12, color: tokens.accent)],
          ],
        ),
      ),
    );
  }

  Widget _lane(NgTokens tokens, LiveTvChannel channel, int index, bool isCursor, bool focused) {
    final programs = _src.programsFor(channel);
    final startEpoch = _src.windowStart.millisecondsSinceEpoch ~/ 1000;
    final endEpoch = _src.windowEnd.millisecondsSinceEpoch ~/ 1000;
    final cells = <Widget>[];
    for (final p in programs) {
      final begin = p.beginsAt;
      final end = p.endsAt;
      if (begin == null || end == null || end <= startEpoch || begin >= endEpoch) continue;
      final left = _xOfEpoch(math.max(begin, startEpoch));
      final right = _xOfEpoch(math.min(end, endEpoch));
      final width = math.max(18.0, right - left - 4);
      final hot = isCursor && focused && _col == 1 && identical(p, _program);
      cells.add(
        Positioned(
          left: left,
          top: 0,
          width: width,
          height: rowHeight,
          child: _programCell(tokens, p, hot, isCursor && _col == 1 && identical(p, _program), left, width),
        ),
      );
    }
    if (cells.isEmpty) {
      cells.add(
        Positioned(
          left: 0,
          top: 0,
          width: _laneWidth,
          height: rowHeight,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                _src.programsLoading ? t.ng.b7.livetv.loadingGuide : t.ng.b7.livetv.noProgramData,
                style: NgKit.text(13, 18, tokens.textTertiary, weight: FontWeight.w500),
              ),
            ),
          ),
        ),
      );
    }
    return ClipRect(
      child: ValueListenableBuilder<double>(
        valueListenable: _hOffset,
        builder: (context, h, child) => OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: _timelineWidth,
          maxWidth: _timelineWidth,
          child: Transform.translate(offset: Offset(-h, 0), child: child),
        ),
        child: SizedBox(
          width: _timelineWidth,
          height: rowHeight,
          child: Stack(children: cells),
        ),
      ),
    );
  }

  Widget _programCell(NgTokens tokens, LiveTvProgram p, bool hot, bool marked, double left, double width) {
    final scheduled = _src.isRecordingScheduled(p);
    final now = ngLtvClock().millisecondsSinceEpoch ~/ 1000;
    final past = (p.endsAt ?? 0) <= now;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: hot ? NgCapsule.focusFill : (marked ? tokens.currentFill : NgCapsule.restFill),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NgCapsule.restRadius),
          side: hot ? BorderSide.none : const BorderSide(color: NgCapsule.restBorder),
        ),
        shadows: hot ? NgKit.lift : const [],
      ),
      child: ValueListenableBuilder<double>(
        valueListenable: _hOffset,
        // A programme that began left of the screen keeps its title at the left edge, like every guide.
        builder: (context, h, child) => Padding(
          padding: EdgeInsets.only(left: 12 + math.max(0.0, math.min(h - left, width - 120)), right: 12),
          child: child,
        ),
        child: Row(
          children: [
            if (scheduled) ...[
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(color: NgKit.error, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
            ],
            Expanded(
              child: Text(
                p.title,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(
                  14,
                  20,
                  hot ? NgCapsule.ink : (past ? tokens.textTertiary : tokens.textBody),
                  weight: hot ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
            if (p.premiere == true && !hot) ...[
              const SizedBox(width: 6),
              Text(t.ng.b7.livetv.newTag, style: NgKit.text(11, 14, tokens.accent, weight: FontWeight.w700)),
            ],
          ],
        ),
      ),
    );
  }
}
