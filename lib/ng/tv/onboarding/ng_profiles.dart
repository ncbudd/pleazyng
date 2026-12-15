import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_identity.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_pressable.dart';
import '../kit/ng_progress.dart';
import '../kit/ng_text_input.dart';
import '../theme/ng_tokens.dart';
import 'ng_onb_page.dart';

/// One profile on the picker.
@immutable
class NgProfileEntry {
  const NgProfileEntry({required this.id, required this.name, this.subtitle, this.locked = false, this.image});

  final String id;
  final String name;

  /// "Admin", "Kids profile".
  final String? subtitle;

  /// Has a PIN (lock badge).
  final bool locked;
  final ImageProvider? image;
}

/// The frosted backdrop of the profiles page: the server's art blurred under a .86 tone (plain vignette without).
class NgFrostedBackdrop extends StatelessWidget {
  const NgFrostedBackdrop({super.key, this.image, this.tone = .86});

  final ImageProvider? image;
  final double tone;

  @override
  Widget build(BuildContext context) {
    if (image == null) return const SizedBox.shrink();
    return Stack(
      fit: StackFit.expand,
      children: [
        // Static picture, own layer: blurred once, not on every repaint of the page above.
        RepaintBoundary(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Image(image: image!, fit: BoxFit.cover, alignment: Alignment.topRight),
          ),
        ),
        ColoredBox(color: Color.fromRGBO(18, 17, 16, tone)),
      ],
    );
  }
}

/// onb-10: who's watching. Tiles 112 wide in six columns at a 148 pitch from x 48, rows 162 apart from y 110,
/// clipped at y 76 with a fade from y 430; the grid scrolls by rows with the focused row second from the top.
/// "Manage profiles" (small pill, right) is Up from the first row. Add profile is the last tile. Hold OK opens
/// [onMenu] for a profile. Focus starts on [initialId] (the profile used last on this TV).
class NgProfilePicker extends StatefulWidget {
  const NgProfilePicker({
    super.key,
    required this.profiles,
    required this.onPick,
    this.serverName,
    this.initialId,
    this.onManage,
    this.onAdd,
    this.onMenu,
    this.backdrop,
    this.loadingId,
    this.debugFocused,
  });

  final List<NgProfileEntry> profiles;
  final ValueChanged<NgProfileEntry> onPick;
  final String? serverName;
  final String? initialId;
  final VoidCallback? onManage;
  final VoidCallback? onAdd;
  final ValueChanged<NgProfileEntry>? onMenu;
  final ImageProvider? backdrop;

  /// The profile being switched to: a spinner on it, the others dim.
  final String? loadingId;

  /// Goldens: the tile drawn focused without real focus (the add tile is profiles.length).
  final int? debugFocused;

  static const double pitchX = 148, pitchY = 162, gridTop = 110, clipTop = 76;

  @override
  State<NgProfilePicker> createState() => _NgProfilePickerState();
}

class _NgProfilePickerState extends State<NgProfilePicker> {
  final ScrollController _scroll = ScrollController();
  late int _focused = widget.debugFocused ?? _initialIndex;

  int get _initialIndex {
    final i = widget.profiles.indexWhere((p) => p.id == widget.initialId);
    return i < 0 ? 0 : i;
  }

  // Six columns and two rows on the 960 x 540 board; a bigger canvas fits more of both.
  int _cols = 6;
  int _visible = 2;

  // The grid top: the board's 110, or lower when everything fits so the avatar row (and the Manage pill under it)
  // sits in the vertical middle of the page.
  double _gridTop = NgProfilePicker.gridTop;
  static const double _tileHeight = 140, _manageGap = 28, _manageHeight = 28;
  bool _manageBelow = false;

  int get _count => widget.profiles.length + (widget.onAdd != null ? 1 : 0);
  int get _rows => (_count + _cols - 1) ~/ _cols;

  void _fit(Size canvas) {
    _cols = math.max(1, ((canvas.width - 96 - 112) / NgProfilePicker.pitchX).floor() + 1);
    _visible = math.max(1, ((canvas.height - 26 - NgProfilePicker.gridTop) / NgProfilePicker.pitchY).floor());
    _gridTop = NgProfilePicker.gridTop;
    if (_rows <= _visible) {
      final group =
          (_rows - 1) * NgProfilePicker.pitchY +
          _tileHeight +
          (widget.onManage != null ? _manageGap + _manageHeight : 0);
      final avail = canvas.height - NgProfilePicker.clipTop - 56;
      _gridTop = math.max(NgProfilePicker.gridTop, NgProfilePicker.clipTop + (avail - group) / 2);
      // Below the row only when it clears the hint line; otherwise it stays top right (Up from the first row).
      _manageBelow = widget.onManage != null && _gridTop + group <= canvas.height - 56;
    } else {
      _manageBelow = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(_focused, animate: false));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollTo(int index, {bool animate = true}) {
    if (!_scroll.hasClients) return;
    final row = index ~/ _cols;
    final keep = _visible - 1;
    final target = (row <= keep ? 0.0 : (row - keep) * NgProfilePicker.pitchY).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if (animate) {
      unawaited(_scroll.animateTo(target, duration: const Duration(milliseconds: 250), curve: NgKit.ease));
    } else {
      _scroll.jumpTo(target);
    }
  }

  void _onFocus(int i) {
    if (_focused == i) return;
    setState(() => _focused = i);
    _scrollTo(i);
  }

  Widget _tile(int i) {
    final add = i >= widget.profiles.length;
    final p = add ? null : widget.profiles[i];
    final s = t.ng.s3.onb;
    NgProfileTileMode mode(bool focused) {
      if (widget.loadingId != null) {
        return p?.id == widget.loadingId ? NgProfileTileMode.loading : NgProfileTileMode.dimmed;
      }
      return focused ? NgProfileTileMode.focused : NgProfileTileMode.rest;
    }

    Widget view(bool focused) => NgProfileTileView(
      name: add ? s.addProfile : p!.name,
      subtitle: p?.subtitle,
      tone: p == null ? null : ngAvatarTone(p.id),
      image: p?.image,
      badge: p != null && p.locked ? 'lock' : null,
      add: add,
      mode: mode(focused),
    );
    if (widget.debugFocused != null) return view(i == widget.debugFocused);
    return NgPressable(
      autofocus: i == _initialIndex,
      enabled: widget.loadingId == null,
      onPressed: add ? widget.onAdd : () => widget.onPick(p!),
      onLongPress: add || widget.onMenu == null ? null : () => widget.onMenu!(p!),
      onFocusChange: (f) {
        if (f) _onFocus(i);
      },
      semanticLabel: add ? s.addProfile : p!.name,
      builder: (context, state) => view(state.focused),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final canvas = ngCanvasOf(constraints);
      _fit(canvas);
      return _page(canvas);
    },
  );

  Widget _page(Size canvas) {
    final s = t.ng.s3.onb;
    final row = (_focused ~/ _cols) + 1;
    final more = _rows > _visible;
    return NgOnbPage(
      name: 'onb-profiles',
      brand: false,
      background: NgFrostedBackdrop(image: widget.backdrop),
      hints: [(t.ng.s3.kit.keyOk, s.chooses), (s.holdOk, s.editsOrRemoves)],
      brightHints: true,
      trailing: more ? [s.rowOf(row: row, rows: _rows), if (widget.onAdd != null) s.addIsLast].join(' · ') : null,
      children: [
        Positioned(
          left: 48,
          top: 27,
          child: NgPageTitle(
            s.whoIsWatching,
            count: widget.serverName == null
                ? null
                : s.profilesOn(count: widget.profiles.length, server: widget.serverName!),
          ),
        ),
        if (widget.onManage != null)
          Positioned(
            left: _manageBelow ? 48 : null,
            right: _manageBelow ? null : 126,
            top: _manageBelow ? _gridTop + (_rows - 1) * NgProfilePicker.pitchY + _tileHeight + _manageGap : 27,
            child: widget.debugFocused != null
                ? NgPillView(label: s.manageProfiles, icon: 'edit', small: true)
                : NgPill(
                    label: s.manageProfiles,
                    icon: 'edit',
                    small: true,
                    growFromRight: !_manageBelow,
                    onPressed: widget.onManage!,
                  ),
          ),
        Positioned(
          left: 0,
          top: NgProfilePicker.clipTop,
          width: canvas.width,
          height: canvas.height - NgProfilePicker.clipTop,
          child: ClipRect(
            child: SingleChildScrollView(
              controller: _scroll,
              physics: const NeverScrollableScrollPhysics(),
              clipBehavior: Clip.none,
              child: SizedBox(
                height: _gridTop - NgProfilePicker.clipTop + _rows * NgProfilePicker.pitchY + 60,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var i = 0; i < _count; i++)
                      Positioned(
                        left: 48 + (i % _cols) * NgProfilePicker.pitchX,
                        top: _gridTop - NgProfilePicker.clipTop + (i ~/ _cols) * NgProfilePicker.pitchY,
                        child: _tile(i),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // A short fade where the grid runs under the hint line (dithered like every gradient in Flutter).
        if (more)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 110,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [NgKit.edgeInk.withAlpha(0), NgKit.edgeInk.withAlpha(0xF5)],
                    stops: [0, .55],
                  ),
                ),
              ),
            ),
          ),
        if (more)
          Positioned(
            right: 51,
            top: 110,
            child: NgScrollThumb(
              height: canvas.height - 210,
              start: (row <= _visible ? 0 : row - _visible) / _rows,
              fraction: ((_visible + .33) / _rows).clamp(.1, 1),
            ),
          ),
      ],
    );
  }
}

/// What a PIN check says.
@immutable
class NgPinResult {
  const NgPinResult.ok() : ok = true, note = null;
  const NgPinResult.wrong(this.note) : ok = false;

  final bool ok;

  /// "2 tries left, then a 1 minute wait".
  final String? note;
}

// ignore: unused-code
/// onb-11 and onb-12: the PIN panel over the profiles page (.62 dim). Glass panel x 250 to 710, y 122 to 418:
/// avatar 72, "Enter Sam's PIN", four dots, a note, the hint; the pad at (500, 184). Focus starts on 5; the
/// fourth digit checks by itself; after a wrong PIN the dots outline in coral and the ring goes back to 1.
/// Returns true when the PIN was right.
Future<bool> showNgPinPanel(
  BuildContext context, {
  required NgProfileEntry profile,
  required Future<NgPinResult> Function(String pin) check,
}) async {
  final ok = await showNgOverlay<bool>(
    context,
    name: 'onb-pin',
    dim: NgKit.panelDim,
    builder: (context) => NgPinPanel(profile: profile, check: check, onDone: (ok) => Navigator.of(context).pop(ok)),
  );
  return ok ?? false;
}

class NgPinPanel extends StatefulWidget {
  const NgPinPanel({
    super.key,
    required this.profile,
    required this.check,
    required this.onDone,
    this.debugFilled,
    this.debugWrong,
    this.title,
    this.error,
    this.debugKey,
    this.lock = false,
  });

  final NgProfileEntry profile;
  final Future<NgPinResult> Function(String pin) check;
  final ValueChanged<bool> onDone;
  final int? debugFilled;
  final String? debugWrong;

  /// Replaces "Enter Sam's PIN" (the parental controls PIN).
  final String? title;

  /// Opens in the wrong state with this line in place of "That PIN isn't right" (the caller's message after a
  /// wrong PIN); the ring starts on 1.
  final String? error;
  final String? debugKey;

  /// A lock mark in place of the avatar (set-26, the Settings PIN).
  final bool lock;

  @override
  State<NgPinPanel> createState() => _NgPinPanelState();
}

class _NgPinPanelState extends State<NgPinPanel> {
  final GlobalKey<NgPinPadState> _pad = GlobalKey();
  String _pin = '';
  late String? _wrong = widget.debugWrong ?? (widget.error == null ? null : '');
  late String? _wrongLine = widget.error;
  bool _checking = false;

  Future<void> _digit(String d) async {
    if (_checking || _pin.length >= 4) return;
    setState(() {
      _pin += d;
      _wrong = null;
    });
    if (_pin.length < 4) return;
    setState(() => _checking = true);
    final result = await widget.check(_pin);
    if (!mounted) return;
    if (result.ok) {
      widget.onDone(true);
      return;
    }
    setState(() {
      _checking = false;
      _pin = '';
      _wrong = result.note ?? '';
      _wrongLine = null;
    });
    _pad.currentState?.ringTo('1');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.onb;
    final debug = widget.debugFilled != null || widget.debugWrong != null;
    final filled = widget.debugFilled ?? _pin.length;
    final wrong = _wrong != null;
    return Stack(
      children: [
        // Centred on the canvas ((250, 122) on the 960 x 540 board).
        Positioned.fill(
          child: Center(
            child: NgSurfaceBox(
              width: 460,
              height: 296,
              child: Stack(
                children: [
                  Positioned(
                    left: 28,
                    top: 30,
                    child: widget.lock
                        ? Container(
                            width: 50,
                            height: 50,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: tokens.restFill),
                            child: Center(child: NgGlyph('lock', size: 26, color: tokens.textSecondary)),
                          )
                        : NgAvatar(
                            name: widget.profile.name,
                            size: 72,
                            tone: ngAvatarTone(widget.profile.id),
                            image: widget.profile.image,
                            badge: 'lock',
                          ),
                  ),
                  Positioned(
                    left: 28,
                    top: widget.lock ? 106 : 118,
                    width: 210,
                    child: Text(
                      widget.title ?? s.enterPin(name: widget.profile.name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700),
                    ),
                  ),
                  Positioned(
                    left: 28,
                    top: widget.lock ? 170 : 160,
                    child: NgPinDots(filled: wrong ? 0 : filled, wrong: wrong),
                  ),
                  if (wrong) ...[
                    Positioned(
                      left: 28,
                      top: 192,
                      child: Row(
                        children: [
                          const NgGlyph('alert', size: 14, color: NgKit.error),
                          const SizedBox(width: 6),
                          Text(
                            _wrongLine ?? s.pinWrong,
                            style: NgKit.text(13, 18, NgKit.error, weight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    if (_wrong!.isNotEmpty)
                      Positioned(
                        left: 28,
                        top: 212,
                        width: 210,
                        child: Text(_wrong!, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
                      ),
                  ] else
                    Positioned(
                      left: 28,
                      top: widget.lock ? 138 : 192,
                      child: _checking
                          ? const NgSpinner(size: 16)
                          : widget.lock
                          ? const SizedBox.shrink()
                          : Text(
                              s.pinOpensAfter,
                              style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500),
                            ),
                    ),
                  if (widget.lock && !wrong)
                    Positioned(
                      left: 28,
                      top: 138,
                      width: 210,
                      child: Text(
                        t.ng.s3.set.pinLockedLine,
                        style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500),
                      ),
                    ),
                  Positioned(
                    left: 28,
                    top: 256,
                    child: NgKeyHints([(t.ng.s3.kit.keyBack, widget.lock ? t.ng.s3.set.leavesSettings : s.closesThis)]),
                  ),
                  Positioned(
                    left: 250,
                    top: 62,
                    child: debug
                        ? NgPinPadView(focusedKey: widget.debugKey ?? '5')
                        : NgPinPad(
                            key: _pad,
                            initialKey: widget.error != null ? '1' : '5',
                            onDigit: (d) => unawaited(_digit(d)),
                            onDelete: () {
                              if (_pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
                            },
                            onBack: () => widget.onDone(false),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// srv-05: switching profile. Frosted art, the avatar 96 at (48, 210), "Switching to Sam" 26/32 and a spinner line.
/// Nothing is focusable; Back is ignored for 3 s, then [onStay] is offered as one focused pill.
class NgSwitchingProfile extends StatefulWidget {
  const NgSwitchingProfile({super.key, required this.profile, this.fromName, this.onStay, this.backdrop});

  final NgProfileEntry profile;
  final String? fromName;
  final VoidCallback? onStay;
  final ImageProvider? backdrop;

  @override
  State<NgSwitchingProfile> createState() => _NgSwitchingProfileState();
}

class _NgSwitchingProfileState extends State<NgSwitchingProfile> {
  bool _offerStay = false;
  late final Timer _armed = Timer(const Duration(seconds: 3), () {});

  @override
  void dispose() {
    _armed.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.onb;
    final name = widget.profile.name;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_armed.isActive && widget.onStay != null) setState(() => _offerStay = true);
      },
      // Vertically centred: the board's y 210 and 330 on a 540 canvas.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final dy = (ngCanvasOf(constraints).height - 540) / 2;
          return NgOnbPage(
            name: 'srv-switching',
            brand: false,
            clock: false,
            background: NgFrostedBackdrop(image: widget.backdrop, tone: .9),
            children: [
              Positioned(
                left: 48,
                top: 210 + dy,
                child: Row(
                  children: [
                    NgAvatar(name: name, size: 96, tone: ngAvatarTone(widget.profile.id), image: widget.profile.image),
                    const SizedBox(width: 20),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.switchingTo(name: name),
                          style: NgKit.text(26, 32, tokens.textPrimary, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        NgBusyLine(
                          text: s.gettingHomeReady(name: name),
                          size: 16,
                          gap: 8,
                          style: NgKit.text(14, 20, tokens.textSecondary),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_offerStay && widget.fromName != null)
                Positioned(
                  left: 51,
                  top: 330 + dy,
                  child: NgPill(
                    label: s.stayAs(name: widget.fromName!),
                    autofocus: true,
                    onPressed: widget.onStay!,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The PIN prompt for the app's PIN seam: the PIN panel for [name]; resolves to the four digits, or null on Back.
/// The caller checks the PIN and asks again with [error] after a wrong one.
Future<String?> showNgPinEntry(BuildContext context, String name, {String? error, String? title, bool lock = false}) {
  String? entered;
  return showNgOverlay<String>(
    context,
    name: 'onb-pin',
    useRootNavigator: true,
    barrierDismissible: false,
    dim: NgKit.panelDim,
    builder: (context) => NgPinPanel(
      profile: NgProfileEntry(id: name, name: name, locked: true),
      title: title,
      lock: lock,
      error: error,
      check: (pin) async {
        entered = pin;
        return const NgPinResult.ok();
      },
      onDone: (ok) => Navigator.of(context).pop(ok ? entered : null),
    ),
  );
}
