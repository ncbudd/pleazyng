import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../utils/snackbar_helper.dart';
import '../../core/library/ng_browse_model.dart';
import '../../core/library/ng_library_data.dart';
import '../../core/search/library_search.dart';
import '../focus/ng_focus_controller.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_region.dart';
import '../focus/ng_focus_scope.dart';
import '../home/ng_home_cards.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_frost.dart';
import '../widgets/ng_surfaces.dart';
import 'ng_library_actions.dart';
import 'ng_library_grid.dart';

/// Focus keys of the scoped search.
abstract final class NgSearchKeys {
  static final NgFocusKey root = NgFocusKey('library-search');
  static final NgFocusKey keyboard = root.child('keyboard');
  static final NgFocusKey voice = keyboard.child('voice');
  static final NgFocusKey space = keyboard.child('space');
  static final NgFocusKey delete = keyboard.child('delete');
  static final NgFocusKey clear = keyboard.child('clear');
  static NgFocusKey key(int index) => keyboard.child('k$index');
  static NgFocusKey recent(int index) => keyboard.child('recent$index');

  static final NgFocusKey tabs = root.child('tabs');
  static final NgFocusKey inLibrary = tabs.child('in-library');
  static final NgFocusKey everywhere = tabs.child('everywhere');

  static final NgFocusKey results = root.child('results');
  static NgFocusKey result(int index) => results.child('i$index');
  static final NgFocusKey searchEverything = results.child('everything');
}

/// The scoped search (S2 search-scoped.png): an opaque panel on the left with the title, the typed text, Voice,
/// the a-z 1-0 keyboard, Space / Delete / Clear and recent searches; results on the right under the scope tabs
/// ("In Movies", "Everywhere") as a five-column poster grid ending with a "Search everything" tile.
///
/// It opens on the keyboard. Right from the keyboard's last column reaches the first result, Up from the results
/// the scope tabs. Back: results to the keyboard, then closes ([onClose]) back to where it was opened.
class NgLibrarySearchPanel extends StatefulWidget {
  const NgLibrarySearchPanel({
    super.key,
    required this.subject,
    required this.data,
    required this.actions,
    required this.onClose,
    this.shareWatched = true,
    this.onSearchEverywhere,
    this.debounce = const Duration(milliseconds: 500),
  });

  final NgLibrarySubject subject;
  final NgLibraryData data;
  final NgLibraryActions actions;
  final VoidCallback onClose;
  final bool shareWatched;
  final ValueChanged<String>? onSearchEverywhere;
  final Duration debounce;

  @override
  State<NgLibrarySearchPanel> createState() => NgLibrarySearchPanelState();
}

/// Recent searches per library for this run of the app (kept in memory until Settings has a search history).
final Map<String, List<String>> _recents = {};

class NgLibrarySearchPanelState extends State<NgLibrarySearchPanel> {
  static const String keys = 'abcdefghijklmnopqrstuvwxyz1234567890';
  static const int keyColumns = 6;
  static const int resultColumns = 5;
  static const int maxRecents = 3;

  late final NgLibrarySearch _search = NgLibrarySearch(
    data: widget.data,
    subject: widget.subject,
    debounce: widget.debounce,
  )..addListener(_onSearch);
  final ScrollController _results = ScrollController();
  String _text = '';
  NgFocusKey _lastKeyboardKey = NgSearchKeys.key(0);

  String get text => _text;
  NgLibrarySearch get search => _search;
  List<String> get _recentList => _recents[widget.subject.key] ?? const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus?.focus(NgSearchKeys.key(0));
    });
  }

  @override
  void dispose() {
    _search
      ..removeListener(_onSearch)
      ..dispose();
    _results.dispose();
    super.dispose();
  }

  void _onSearch() {
    if (mounted) setState(() {});
  }

  NgFocusController? get _focus => NgFocusScope.maybeOf(context);

  bool _focusIn(NgFocusKey region) => _focus?.focusedKey?.isWithin(region) ?? false;

  /// Back: from the results or tabs to the keyboard, else close.
  void back() {
    if (_focusIn(NgSearchKeys.results) || _focusIn(NgSearchKeys.tabs)) {
      _focus?.focus(_lastKeyboardKey);
      return;
    }
    _remember();
    widget.onClose();
  }

  // ---- Text ----

  void _setText(String value, {bool immediate = false}) {
    setState(() => _text = value);
    _search.setQuery(value, immediate: immediate);
    if (_results.hasClients) _results.jumpTo(0);
  }

  void _type(String character) => _setText(_text + character);

  void _delete() {
    if (_text.isEmpty) return;
    _setText(_text.substring(0, _text.length - 1));
  }

  void _remember() {
    final query = _text.trim();
    if (query.length < _search.minChars) return;
    final list = [query, ..._recentList.where((q) => q.toLowerCase() != query.toLowerCase())];
    _recents[widget.subject.key] = list.take(maxRecents).toList();
  }

  void _searchEverywhere() {
    _remember();
    widget.onSearchEverywhere?.call(_text.trim());
  }

  /// Typing on a hardware keyboard or a remote with letters.
  KeyEventResult _onRawKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _delete();
      return KeyEventResult.handled;
    }
    final character = event.character;
    if (character != null && character.length == 1 && RegExp(r'[\p{L}\p{N} ]', unicode: true).hasMatch(character)) {
      _type(character.toLowerCase());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---- Keyboard focus ----

  void _focusKeyboard(NgFocusKey key) {
    _lastKeyboardKey = key;
    _focus?.focus(key);
  }

  void _focusResultsStart() {
    final results = _search.results;
    if (results.isNotEmpty) {
      _focusResult(0);
    } else if (_search.hasQuery && widget.onSearchEverywhere != null) {
      _focus?.focus(NgSearchKeys.searchEverything);
    }
  }

  bool _onLetterKey(int index, NgCardKey key) {
    final row = index ~/ keyColumns;
    final column = index % keyColumns;
    final lastRow = (keys.length - 1) ~/ keyColumns;
    switch (key) {
      case NgCardKey.left:
        if (column > 0) _focusKeyboard(NgSearchKeys.key(index - 1));
        return true;
      case NgCardKey.right:
        if (column < keyColumns - 1) {
          _focusKeyboard(NgSearchKeys.key(index + 1));
        } else {
          _focusResultsStart();
        }
        return true;
      case NgCardKey.up:
        if (row == 0) {
          _focusKeyboard(NgSearchKeys.voice);
        } else {
          _focusKeyboard(NgSearchKeys.key(index - keyColumns));
        }
        return true;
      case NgCardKey.down:
        if (row < lastRow) {
          _focusKeyboard(NgSearchKeys.key(index + keyColumns));
        } else {
          _focusKeyboard(column < 2 ? NgSearchKeys.space : (column < 4 ? NgSearchKeys.delete : NgSearchKeys.clear));
        }
        return true;
      case NgCardKey.select:
        _type(keys[index]);
        return true;
      case NgCardKey.play:
      case NgCardKey.menu:
        return true;
    }
  }

  static final List<NgFocusKey> _actionKeys = [NgSearchKeys.space, NgSearchKeys.delete, NgSearchKeys.clear];

  bool _onActionKey(int index, NgCardKey key) {
    final lastRowStart = ((keys.length - 1) ~/ keyColumns) * keyColumns;
    switch (key) {
      case NgCardKey.left:
        if (index > 0) _focusKeyboard(_actionKeys[index - 1]);
        return true;
      case NgCardKey.right:
        if (index < _actionKeys.length - 1) {
          _focusKeyboard(_actionKeys[index + 1]);
        } else {
          _focusResultsStart();
        }
        return true;
      case NgCardKey.up:
        _focusKeyboard(NgSearchKeys.key(lastRowStart + index * 2));
        return true;
      case NgCardKey.down:
        if (_recentList.isNotEmpty) _focusKeyboard(NgSearchKeys.recent(0));
        return true;
      case NgCardKey.select:
        switch (index) {
          case 0:
            _type(' ');
          case 1:
            _delete();
          default:
            _setText('');
        }
        return true;
      case NgCardKey.play:
      case NgCardKey.menu:
        return true;
    }
  }

  bool _onVoiceKey(NgCardKey key) {
    switch (key) {
      case NgCardKey.down:
        _focusKeyboard(NgSearchKeys.key(keyColumns - 2));
        return true;
      case NgCardKey.right:
        _focusResultsStart();
        return true;
      case NgCardKey.select:
        // Voice search arrives with the voice work; say so instead of doing nothing.
        showAppSnackBar(context, t.ng.voiceLater);
        return true;
      case NgCardKey.left:
      case NgCardKey.up:
      case NgCardKey.play:
      case NgCardKey.menu:
        return true;
    }
  }

  bool _onRecentKey(int index, NgCardKey key) {
    final recents = _recentList;
    switch (key) {
      case NgCardKey.up:
        _focusKeyboard(index == 0 ? NgSearchKeys.space : NgSearchKeys.recent(index - 1));
        return true;
      case NgCardKey.down:
        if (index + 1 < recents.length) _focusKeyboard(NgSearchKeys.recent(index + 1));
        return true;
      case NgCardKey.right:
        _focusResultsStart();
        return true;
      case NgCardKey.select:
        _setText(recents[index], immediate: true);
        return true;
      case NgCardKey.left:
      case NgCardKey.play:
      case NgCardKey.menu:
        return true;
    }
  }

  // ---- Tabs ----

  bool _onTabKey(int index, NgCardKey key) {
    switch (key) {
      case NgCardKey.left:
        if (index == 0) {
          _focus?.focus(_lastKeyboardKey);
        } else {
          _focus?.focus(NgSearchKeys.inLibrary);
        }
        return true;
      case NgCardKey.right:
        if (index == 0 && widget.onSearchEverywhere != null) _focus?.focus(NgSearchKeys.everywhere);
        return true;
      case NgCardKey.down:
        _focusResultsStart();
        return true;
      case NgCardKey.select:
        if (index == 1) _searchEverywhere();
        return true;
      case NgCardKey.up:
      case NgCardKey.play:
      case NgCardKey.menu:
        return true;
    }
  }

  // ---- Results ----

  bool get _hasEverythingTile => _search.hasQuery && widget.onSearchEverywhere != null;

  int get _everythingIndex => NgTitleGrid.trailingIndexOf(_search.results.length, resultColumns);

  void _focusResult(int index) {
    final tokens = NgTokens.of(context);
    if (_results.hasClients) {
      final row = index ~/ resultColumns;
      final target = ((row - 1).clamp(0, 1 << 30) * tokens.gridRowPitch).toDouble().clamp(
        0.0,
        _results.position.maxScrollExtent,
      );
      unawaited(_results.animateTo(target, duration: tokens.rowScroll, curve: Curves.easeOutCubic));
    }
    _focus?.focus(
      index == _everythingIndex && _hasEverythingTile ? NgSearchKeys.searchEverything : NgSearchKeys.result(index),
    );
  }

  bool _onResultKey(int index, NgCardKey key) {
    final count = _search.results.length;
    final column = index % resultColumns;
    final title = index < count ? _search.results[index] : null;
    final lastSlot = _hasEverythingTile ? _everythingIndex : count - 1;
    switch (key) {
      case NgCardKey.left:
        if (column == 0) {
          _focus?.focus(_lastKeyboardKey);
        } else {
          _focusResult(index - 1);
        }
        return true;
      case NgCardKey.right:
        if (index < count - 1) {
          _focusResult(index + 1);
        } else if (_hasEverythingTile && index < _everythingIndex) {
          _focusResult(_everythingIndex);
        }
        return true;
      case NgCardKey.up:
        if (index < resultColumns) {
          _focus?.focus(NgSearchKeys.inLibrary);
        } else {
          _focusResult(index - resultColumns);
        }
        return true;
      case NgCardKey.down:
        final next = index + resultColumns;
        if (next < count) {
          _focusResult(next);
        } else if (lastSlot ~/ resultColumns > index ~/ resultColumns) {
          _focusResult(lastSlot);
        }
        return true;
      case NgCardKey.select:
        if (index == _everythingIndex && _hasEverythingTile && title == null) {
          _searchEverywhere();
        } else if (title != null) {
          _remember();
          widget.actions.open(context, title.watchItem(shared: widget.shareWatched));
        }
        return true;
      case NgCardKey.play:
        if (title != null) widget.actions.play(context, title.watchItem(shared: widget.shareWatched));
        return true;
      case NgCardKey.menu:
        if (title == null) return true;
        final focusContext = FocusManager.instance.primaryFocus?.context;
        if (focusContext != null) widget.actions.showMenu(focusContext);
        return true;
    }
  }

  bool _onEverythingKey(NgCardKey key) {
    final index = _everythingIndex;
    final count = _search.results.length;
    switch (key) {
      case NgCardKey.left:
        if (index % resultColumns == 0 || count == 0) {
          _focus?.focus(_lastKeyboardKey);
        } else {
          _focusResult(count - 1);
        }
        return true;
      case NgCardKey.up:
        if (index < resultColumns) {
          _focus?.focus(NgSearchKeys.inLibrary);
        } else {
          _focusResult((index - resultColumns).clamp(0, count - 1));
        }
        return true;
      case NgCardKey.select:
        _searchEverywhere();
        return true;
      case NgCardKey.right:
      case NgCardKey.down:
      case NgCardKey.play:
      case NgCardKey.menu:
        return true;
    }
  }

  // ---- Build ----

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final rail = tokens.railRestWidth;
    final title = t.ng.searchIn(title: widget.subject.title);
    return Focus(
      onKeyEvent: _onRawKey,
      skipTraversal: true,
      canRequestFocus: false,
      child: NgFocusRegion(
        regionKey: NgSearchKeys.root,
        initial: NgSearchKeys.key(0),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const Positioned.fill(child: NgWarmVignette()),
            // S3: the panel clears the rail (x 92 to 410, 14 from the top and bottom), so its keys start on the content
            // edge (x 104) and five result columns from x 422 end on x 910.
            Positioned(
              left: tokens.contentLeft - 12 - rail,
              top: 14,
              width: 318,
              height: 512,
              child: _panel(tokens, title),
            ),
            Positioned(left: 422 - rail, top: 58, child: _tabs(tokens)),
            Positioned.fill(left: 422 - rail, top: 102 - 6, child: _resultsBody(tokens)),
          ],
        ),
      ),
    );
  }

  Widget _panel(NgTokens tokens, String title) {
    final keyPitch = const Offset(50, 39);
    return DecoratedBox(
      key: const ValueKey('ng-search-panel'),
      decoration: BoxDecoration(
        color: tokens.keyboardSurface,
        borderRadius: BorderRadius.circular(tokens.panelRadius),
        border: Border.all(color: tokens.innerLine),
      ),
      child: NgFocusRegion(
        regionKey: NgSearchKeys.keyboard,
        initial: NgSearchKeys.key(0),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 12,
              top: 16,
              right: 12,
              child: Text(title, style: tokens.panelTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Positioned(left: 12, top: 64, child: _field(tokens, title)),
            Positioned(
              left: 216,
              top: 64,
              child: NgFocusableBuilder(
                focusKey: NgSearchKeys.voice,
                onKey: _onVoiceKey,
                builder: (context, focused) =>
                    NgPillButton(label: t.ng.voice, focused: focused, icon: Symbols.mic_rounded),
              ),
            ),
            for (var i = 0; i < keys.length; i++)
              Positioned(
                left: 12 + (i % keyColumns) * keyPitch.dx,
                top: 114 + (i ~/ keyColumns) * keyPitch.dy,
                child: NgFocusableBuilder(
                  focusKey: NgSearchKeys.key(i),
                  onKey: (key) => _onLetterKey(i, key),
                  onFocused: () => _lastKeyboardKey = NgSearchKeys.key(i),
                  builder: (context, focused) => NgKey(focused: focused, child: Text(keys[i])),
                ),
              ),
            for (var i = 0; i < 3; i++)
              Positioned(
                left: 12 + i * 100,
                top: 348,
                child: NgFocusableBuilder(
                  focusKey: _actionKeys[i],
                  onKey: (key) => _onActionKey(i, key),
                  onFocused: () => _lastKeyboardKey = _actionKeys[i],
                  builder: (context, focused) => NgKey(
                    focused: focused,
                    size: const Size(94, 33),
                    child: Text(switch (i) {
                      0 => t.ng.space,
                      1 => t.ng.deleteKey,
                      _ => t.ng.clear,
                    }),
                  ),
                ),
              ),
            if (_recentList.isNotEmpty) ...[
              Positioned(left: 12, top: 396, child: Text(t.ng.recentSearches, style: tokens.caption)),
              for (var i = 0; i < _recentList.length; i++)
                Positioned(
                  left: 12,
                  top: 416 + i * 30,
                  width: 294,
                  child: NgFocusableBuilder(
                    focusKey: NgSearchKeys.recent(i),
                    onKey: (key) => _onRecentKey(i, key),
                    onFocused: () => _lastKeyboardKey = NgSearchKeys.recent(i),
                    builder: (context, focused) =>
                        NgListRow(focused: focused, label: _recentList[i], icon: Symbols.history_rounded, height: 28),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _field(NgTokens tokens, String placeholder) {
    final empty = _text.isEmpty;
    return Container(
      key: const ValueKey('ng-search-field'),
      width: 196,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: tokens.restFill,
        borderRadius: BorderRadius.circular(tokens.keyRadius),
        border: Border.all(color: tokens.innerLine),
      ),
      child: Row(
        children: [
          Flexible(
            child: Text(
              empty ? placeholder : _text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: TextDirection.ltr,
              style: tokens.text(15, 20, empty ? tokens.textTertiary : tokens.textPrimary, weight: FontWeight.w500),
            ),
          ),
          if (!empty) Container(width: 1.5, height: 18, color: tokens.accent),
        ],
      ),
    );
  }

  Widget _tabs(NgTokens tokens) => NgFocusRegion(
    regionKey: NgSearchKeys.tabs,
    initial: NgSearchKeys.inLibrary,
    child: Row(
      children: [
        NgFocusableBuilder(
          focusKey: NgSearchKeys.inLibrary,
          onKey: (key) => _onTabKey(0, key),
          builder: (context, focused) => NgTab(
            label: t.ng.inLibrary(title: widget.subject.title),
            focused: focused,
            chosen: true,
          ),
        ),
        if (widget.onSearchEverywhere != null) ...[
          const SizedBox(width: 16),
          NgFocusableBuilder(
            focusKey: NgSearchKeys.everywhere,
            onKey: (key) => _onTabKey(1, key),
            builder: (context, focused) => NgTab(label: t.ng.everywhere, focused: focused, chosen: false),
          ),
        ],
      ],
    ),
  );

  Widget _resultsBody(NgTokens tokens) {
    final results = _search.results;
    final message = !_search.hasQuery
        ? t.ng.typeToSearch
        : _search.failed
        ? t.ng.loadFailed
        : (results.isEmpty && !_search.isSearching ? t.ng.noResults : null);
    return NgFocusRegion(
      regionKey: NgSearchKeys.results,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (message != null && results.isEmpty) Positioned(left: 0, top: 6, child: Text(message, style: tokens.body)),
          if (results.isNotEmpty || _hasEverythingTile)
            Positioned.fill(
              top: message != null && results.isEmpty ? 34 : 0,
              child: NgTitleGrid(
                key: const ValueKey('ng-search-results'),
                count: results.length,
                columns: resultColumns,
                titleAt: (index) => results[index],
                keyFor: NgSearchKeys.result,
                onKey: _onResultKey,
                controller: _results,
                topPadding: 6,
                shareWatched: widget.shareWatched,
                artworkFor: widget.actions.artworkFor,
                trailing: _hasEverythingTile ? _everythingTile(tokens) : null,
              ),
            ),
        ],
      ),
    );
  }

  Widget _everythingTile(NgTokens tokens) {
    const size = Size(190, 135);
    final first = _search.results.isEmpty ? null : _search.results.first.display;
    return NgLabelTile(
      key: const ValueKey('ng-search-everything'),
      focusKey: NgSearchKeys.searchEverything,
      size: size,
      onKey: _onEverythingKey,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.collectionRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (first != null) NgTileFrost(item: first),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Symbols.travel_explore_rounded),
                  const SizedBox(height: 8),
                  Text(t.ng.searchEverything),
                  Text(
                    '"${_text.trim()}"',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.text(12, 16, tokens.textSecondary, weight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
