import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../theme/ng_tokens.dart';

/// Native S5 Obsidian Cinema right-side panel for Manage Libraries (replaces
/// the stock full-width modal dialog on TV).
Future<void>? ngManageLibraries(BuildContext context, TvManageLibrariesRequest request) => showNgOverlay<void>(
  context,
  name: 'ng-manage-libraries',
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  builder: (_) => _NgManageLibrariesPanel(request: request),
);

class _NgManageLibrariesPanel extends StatefulWidget {
  const _NgManageLibrariesPanel({required this.request});

  final TvManageLibrariesRequest request;

  @override
  State<_NgManageLibrariesPanel> createState() => _NgManageLibrariesPanelState();
}

class _NgManageLibrariesPanelState extends State<_NgManageLibrariesPanel> {
  late List<MediaLibrary> _libraries;
  late Set<String> _hidden;
  int _focusedIndex = 0;
  int? _reorderingIndex;
  late List<FocusNode> _rowNodes;

  @override
  void initState() {
    super.initState();
    _libraries = List<MediaLibrary>.from(widget.request.libraries);
    _hidden = Set<String>.from(widget.request.hiddenKeys);
    _rowNodes = List.generate(_libraries.length, (i) => FocusNode(debugLabel: 'ng_lib_row_$i'));
  }

  @override
  void dispose() {
    for (final n in _rowNodes) {
      n.dispose();
    }
    super.dispose();
  }

  String _glyphFor(MediaLibrary lib) {
    return switch (lib.kind) {
      MediaKind.movie => 'film',
      MediaKind.show => 'tv',
      MediaKind.artist || MediaKind.album || MediaKind.track => 'music',
      MediaKind.photo || MediaKind.photoAlbum => 'pic',
      _ => 'folder',
    };
  }

  void _move(int from, int delta) {
    final to = (from + delta).clamp(0, _libraries.length - 1);
    if (to == from) return;
    setState(() {
      final item = _libraries.removeAt(from);
      _libraries.insert(to, item);
      final node = _rowNodes.removeAt(from);
      _rowNodes.insert(to, node);
      _reorderingIndex = to;
      _focusedIndex = to;
    });
    widget.request.onReorder(List<MediaLibrary>.from(_libraries));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && to < _rowNodes.length) {
        _rowNodes[to].requestFocus();
      }
    });
  }

  Future<void> _toggleVisibility(MediaLibrary lib) async {
    final key = lib.globalKey;
    setState(() {
      if (_hidden.contains(key)) {
        _hidden.remove(key);
      } else {
        _hidden.add(key);
      }
    });
    await widget.request.onToggleVisibility(lib);
  }

  KeyEventResult _handleRowKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final lib = _libraries[index];

    if (_reorderingIndex != null) {
      if (key == LogicalKeyboardKey.arrowUp) {
        _move(_reorderingIndex!, -1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        _move(_reorderingIndex!, 1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.space ||
          key == LogicalKeyboardKey.escape ||
          key == LogicalKeyboardKey.goBack) {
        setState(() => _reorderingIndex = null);
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter) {
      setState(() => _reorderingIndex = index);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      unawaited(_toggleVisibility(lib));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final selectedLib = _libraries.isNotEmpty && _focusedIndex < _libraries.length ? _libraries[_focusedIndex] : null;
    final adminActions = selectedLib != null
        ? widget.request.getAdminActions(selectedLib)
        : const <TvLibraryAdminAction>[];

    final hintText = _reorderingIndex != null
        ? 'Up / Down: Move   ·   OK / Back: Done'
        : 'OK: Reorder   ·   Right: Show / Hide   ·   Back: Close';

    return PopScope(
      canPop: _reorderingIndex == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _reorderingIndex != null) {
          setState(() => _reorderingIndex = null);
        }
      },
      child: NgSheetFrame(
        width: 540,
        title: t.libraries.manageLibraries,
        subtitle: hintText,
        hints: ngBackCloses(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _libraries.isEmpty
                  ? Center(
                      child: Text(
                        t.libraries.noLibrariesFound,
                        style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: _libraries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final lib = _libraries[index];
                        final isHidden = _hidden.contains(lib.globalKey);
                        final isMoving = _reorderingIndex == index;
                        return _LibraryRow(
                          focusNode: _rowNodes[index],
                          autofocus: index == 0,
                          glyph: _glyphFor(lib),
                          title: lib.title,
                          serverName: lib.serverName,
                          isVisible: !isHidden,
                          isMoving: isMoving,
                          onFocusChange: (hasFocus) {
                            if (hasFocus && _focusedIndex != index) {
                              setState(() => _focusedIndex = index);
                            }
                          },
                          onKeyEvent: (event) => _handleRowKey(index, event),
                          onTap: () {
                            if (_reorderingIndex == index) {
                              setState(() => _reorderingIndex = null);
                            } else {
                              unawaited(_toggleVisibility(lib));
                            }
                          },
                        );
                      },
                    ),
            ),
            if (selectedLib != null && adminActions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Divider(height: 1, thickness: 1, color: tokens.hairline),
              const SizedBox(height: 12),
              Text(
                selectedLib.title.toUpperCase(),
                style: NgKit.text(11, 14, tokens.textTertiary, weight: FontWeight.w600).copyWith(letterSpacing: 0.9),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final act in adminActions)
                    _AdminActionChip(
                      label: act.label,
                      glyph: switch (act.value) {
                        'scan' || 'refresh' => 'refresh',
                        'empty_trash' => 'trash',
                        _ => 'wrench',
                      },
                      isDestructive: act.isDestructive,
                      onPressed: () => unawaited(widget.request.onAdminAction(act.value, selectedLib)),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LibraryRow extends StatefulWidget {
  const _LibraryRow({
    required this.focusNode,
    required this.autofocus,
    required this.glyph,
    required this.title,
    required this.serverName,
    required this.isVisible,
    required this.isMoving,
    required this.onFocusChange,
    required this.onKeyEvent,
    required this.onTap,
  });

  final FocusNode focusNode;
  final bool autofocus;
  final String glyph;
  final String title;
  final String? serverName;
  final bool isVisible;
  final bool isMoving;
  final ValueChanged<bool> onFocusChange;
  final KeyEventResult Function(KeyEvent event) onKeyEvent;
  final VoidCallback onTap;

  @override
  State<_LibraryRow> createState() => _LibraryRowState();
}

class _LibraryRowState extends State<_LibraryRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final active = _focused || widget.isMoving;
    final bg = active ? tokens.accent : tokens.restFill;
    final fg = active ? tokens.accentInk : (widget.isVisible ? tokens.textPrimary : tokens.textTertiary);
    final subFg = active ? tokens.accentInk.withValues(alpha: 0.72) : tokens.textTertiary;

    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
        widget.onFocusChange(f);
      },
      onKeyEvent: (_, event) => widget.onKeyEvent(event),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.isMoving ? tokens.accent : (active ? Colors.transparent : tokens.hairline),
              width: widget.isMoving ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              NgGlyph(widget.isMoving ? 'drag' : widget.glyph, size: 18, color: fg),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NgKit.text(14.5, 20, fg, weight: FontWeight.w600),
                    ),
                    if (widget.serverName != null && widget.serverName!.isNotEmpty)
                      Text(
                        widget.serverName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(11.5, 15, subFg, weight: FontWeight.w500),
                      ),
                  ],
                ),
              ),
              if (widget.isMoving) ...[
                NgGlyph('up', size: 15, color: fg),
                const SizedBox(width: 4),
                NgGlyph('down', size: 15, color: fg),
              ] else ...[
                _MiniToggle(on: widget.isVisible, inverted: active),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniToggle extends StatelessWidget {
  const _MiniToggle({required this.on, required this.inverted});

  final bool on;
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final trackColor = inverted
        ? (on ? tokens.accentInk : tokens.accentInk.withValues(alpha: 0.22))
        : (on ? tokens.accent : tokens.innerLine);
    final thumbColor = inverted
        ? (on ? tokens.accent : tokens.accentInk.withValues(alpha: 0.72))
        : (on ? tokens.accentInk : tokens.textSecondary);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      width: 34,
      height: 20,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: trackColor, borderRadius: BorderRadius.circular(10)),
      alignment: on ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(color: thumbColor, shape: BoxShape.circle),
      ),
    );
  }
}

class _AdminActionChip extends StatefulWidget {
  const _AdminActionChip({
    required this.label,
    required this.glyph,
    required this.isDestructive,
    required this.onPressed,
  });

  final String label;
  final String glyph;
  final bool isDestructive;
  final VoidCallback onPressed;

  @override
  State<_AdminActionChip> createState() => _AdminActionChipState();
}

class _AdminActionChipState extends State<_AdminActionChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bg = _focused ? tokens.accent : tokens.restFill;
    final fg = _focused ? tokens.accentInk : (widget.isDestructive ? NgKit.error : tokens.textSecondary);

    return Focus(
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select || event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _focused ? Colors.transparent : tokens.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NgGlyph(widget.glyph, size: 14, color: fg),
              const SizedBox(width: 6),
              Text(widget.label, style: NgKit.text(12.5, 16, fg, weight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
