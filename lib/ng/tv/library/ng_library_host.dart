import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';
import '../../../mixins/refreshable.dart';
import '../../../mixins/tab_visibility_aware.dart';
import '../../../providers/hidden_libraries_provider.dart';
import '../../../providers/libraries_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../screens/libraries/libraries_screen.dart';
import '../../../services/settings_service.dart';
import '../../core/library/ng_browse_model.dart';
import '../../core/library/ng_library_data.dart';
import '../../core/library/ng_library_prefs.dart';
import '../../core/titles/library_roles.dart';
import '../shell/ng_menu_panel.dart';
import '../debug/ng_legacy_detector.dart';
import '../theme/ng_tokens.dart';
import 'ng_library_actions.dart';
import 'ng_library_screen.dart';

/// The Libraries tab of the NG shell. Movie and show libraries, and merged groups of copies, open the NG library
/// page; everything else (music, photos, file sources) and "Classic view" open Keith's [LibrariesScreen], kept
/// alive offstage so its own state survives. It plays the library tab's part for the shell: load a library by key,
/// focus, refresh.
class NgLibraryHost extends StatefulWidget {
  const NgLibraryHost({
    super.key,
    this.onLibraryOrderChanged,
    this.onLibrarySelected,
    this.onSearchEverywhere,
    this.selectLibrary,
    this.data,
    this.actions = const AppLibraryActions(),
  });

  final VoidCallback? onLibraryOrderChanged;

  /// Keith's screen picked a library by itself (its saved last library).
  final ValueChanged<String>? onLibrarySelected;
  final ValueChanged<String>? onSearchEverywhere;

  /// Opens another library or group through the shell (so the rail marks it): "Movies4k only", "all copies".
  final ValueChanged<String>? selectLibrary;

  /// Overrides the server access (tests).
  final NgLibraryData? data;
  final NgLibraryActions actions;

  /// Whether [library] opens in the NG page (movies and shows).
  static bool opensInNg(MediaLibrary library) => library.kind == MediaKind.movie || library.kind == MediaKind.show;

  @override
  State<NgLibraryHost> createState() => NgLibraryHostState();
}

class NgLibraryHostState extends State<NgLibraryHost>
    with Refreshable, ManualRefreshable, FullRefreshable, FocusableTab, LibraryLoadable, TabVisibilityAware {
  final GlobalKey _legacyKey = GlobalKey();
  final GlobalKey<NgLibraryScreenState> _ngKey = GlobalKey();
  String? _key;
  final Set<String> _classic = {};
  bool _legacyMounted = false;
  bool _showingNg = false;
  NgLibraryData? _data;

  NgLibraryData get _libraryData => widget.data ?? (_data ??= AppLibraryData(context.read<MultiServerProvider>()));

  /// The library or group key shown.
  String? get selectedKey => _key;

  // ---- Subject ----

  List<MediaLibrary> _visible(List<MediaLibrary> all) {
    final hidden = context.watch<HiddenLibrariesProvider?>()?.hiddenLibraryKeys ?? const <String>{};
    return visibleMediaLibraries(
      all,
      hiddenKeys: hidden,
      hideEmpty: SettingsService.instanceOrNull?.read(SettingsService.hideEmptyLibraries) ?? false,
    );
  }

  NgLibrarySubject? _subjectFor(String? key, List<MediaLibrary> all, List<NgLibraryGroup> groups) {
    if (key == null || key.startsWith('source:')) return null;
    if (key.startsWith('ng-group:')) {
      final group = groups.firstWhereOrNull((g) => g.key == key);
      if (group != null && !_classic.contains(group.primary.globalKey)) return NgLibrarySubject.merged(group);
      // Merging was turned off (or this group excluded): its primary alone.
      final unmerged = buildLibraryGroups(_visible(all)).firstWhereOrNull((g) => g.key == key);
      if (unmerged == null || _classic.contains(unmerged.primary.globalKey)) return null;
      return NgLibrarySubject.single(unmerged.primary);
    }
    final library = all.firstWhereOrNull((lib) => lib.globalKey == key);
    if (library == null || !NgLibraryHost.opensInNg(library) || _classic.contains(key)) return null;
    return NgLibrarySubject.single(library);
  }

  /// The legacy screen's library key for [key] (a group opens its primary).
  String? _legacyKeyFor(String? key, List<MediaLibrary> all) {
    if (key == null || !key.startsWith('ng-group:')) return key;
    return buildLibraryGroups(_visible(all)).firstWhereOrNull((g) => g.key == key)?.primary.globalKey;
  }

  // ---- Shell capabilities ----

  @override
  void loadLibraryByKey(String libraryGlobalKey) {
    // Picking a library again (the rail) leaves Classic view: the rail always opens the NG page.
    setState(() {
      _key = libraryGlobalKey;
      _classic.remove(libraryGlobalKey);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_showingNg) {
        _ngKey.currentState?.openFromRail();
      } else {
        final legacyKey = _legacyKeyFor(_key, context.read<LibrariesProvider>().libraries);
        if (legacyKey != null) _legacy<LibraryLoadable>((s) => s.loadLibraryByKey(legacyKey));
      }
    });
  }

  void _legacy<T>(void Function(T state) fn) {
    if (_legacyKey.currentState case final T state) fn(state);
  }

  @override
  void focusActiveTabIfReady() {
    if (_showingNg) {
      final screen = _ngKey.currentState;
      if (screen != null) {
        screen.focusFirst();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _showingNg) _ngKey.currentState?.focusFirst();
        });
      }
      return;
    }
    _legacy<FocusableTab>((s) => s.focusActiveTabIfReady());
  }

  @override
  void refresh() {
    if (!_showingNg) _legacy<Refreshable>((s) => s.refresh());
  }

  @override
  void manualRefresh() {
    if (_showingNg) {
      unawaited(_ngKey.currentState?.refresh());
    } else {
      _legacy<ManualRefreshable>((s) => s.manualRefresh());
    }
  }

  @override
  void fullRefresh() {
    if (_showingNg) {
      unawaited(_ngKey.currentState?.refresh());
    } else {
      _legacy<FullRefreshable>((s) => s.fullRefresh());
    }
  }

  @override
  void onTabShown() => _legacy<TabVisibilityAware>((s) => s.onTabShown());

  @override
  void onTabHidden() => _legacy<TabVisibilityAware>((s) => s.onTabHidden());

  // ---- Classic view and the library choices ----

  void _openClassic(NgLibrarySubject subject) {
    final key = subject.primary.globalKey;
    setState(() {
      _classic.add(key);
      if (subject.isMerged) _classic.add(subject.key);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _legacy<LibraryLoadable>((s) => s.loadLibraryByKey(key));
      _legacy<FocusableTab>((s) => s.focusActiveTabIfReady());
    });
  }

  List<NgMenuItem> _libraryMenu(NgLibrarySubject subject, List<NgLibraryGroup> groups) {
    final prefs = context.read<NgLibraryPrefs?>();
    final select = widget.selectLibrary;
    final group = subject.group ?? groupContaining(groups, subject.primary.globalKey);
    return [
      if (select != null && subject.isMerged)
        for (final member in subject.members)
          NgMenuItem(
            id: 'only:${member.globalKey}',
            label: t.ng.onlyLibrary(title: member.title),
            icon: Symbols.video_library_rounded,
            onSelect: () => select(member.globalKey),
          ),
      if (select != null && !subject.isMerged && group != null)
        NgMenuItem(
          id: 'all-copies',
          label: t.ng.allCopies(title: group.title),
          icon: Symbols.video_library_rounded,
          onSelect: () => select(group.key),
        ),
      if (prefs != null) ...ngLibraryPrefsItems(prefs),
    ];
  }

  // ---- Build ----

  @override
  Widget build(BuildContext context) {
    final all = context.watch<LibrariesProvider>().libraries;
    final prefs = context.watch<NgLibraryPrefs?>();
    final visible = _visible(all);
    final groups = prefs?.groupsFor(visible) ?? buildLibraryGroups(visible);
    final subject = _subjectFor(_key, all, groups);
    final wasShowingNg = _showingNg;
    _showingNg = subject != null;
    // Keith's screen only for a real classic choice: not while no library is chosen yet or the list is still
    // loading (it used to mount then, take focus, and leave focus nowhere once the NG page replaced it).
    if (subject == null && _key != null && (all.isNotEmpty || _key!.startsWith('source:'))) _legacyMounted = true;
    if (_showingNg && !wasShowingNg) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_showingNg) return;
        final focused = FocusManager.instance.primaryFocus;
        // Focus lost (nothing, or a bare scope with no focused child): land on the NG page.
        if (focused == null || focused.context == null || focused is FocusScopeNode) _ngKey.currentState?.focusFirst();
      });
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_legacyMounted)
          Offstage(
            offstage: subject != null,
            child: ExcludeFocus(
              excluding: subject != null,
              child: TickerMode(
                enabled: subject == null,
                child: NgLegacy(
                  name: 'LibrariesScreen',
                  child: ColoredBox(
                    color: Colors.transparent,
                    child: LibrariesScreen(
                      key: _legacyKey,
                      onLibraryOrderChanged: widget.onLibraryOrderChanged,
                      onLibrarySelected: (key) {
                        // Keith's screen restores its own last library when it first loads; only follow it while
                        // it is the page shown.
                        if (!_showingNg) widget.onLibrarySelected?.call(key);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (subject != null)
          NgLibraryScreen(
            key: _ngKey,
            subject: subject,
            data: _libraryData,
            actions: widget.actions,
            shareWatched: prefs?.shareWatched ?? true,
            onSearchEverywhere: widget.onSearchEverywhere,
            onOpenClassic: () => _openClassic(subject),
            libraryMenu: () => _libraryMenu(subject, groups),
          ),
      ],
    );
  }
}

/// The Libraries choices (until Settings has its library page): copies as one title, shared watched state.
List<NgMenuItem> ngLibraryPrefsItems(NgLibraryPrefs prefs) => [
  NgMenuItem(
    id: 'merge-copies',
    label: t.ng.mergeCopies,
    icon: Symbols.layers_rounded,
    trailing: _NgOnOff(on: prefs.mergeCopies),
    onSelect: () => prefs.mergeCopies = !prefs.mergeCopies,
  ),
  NgMenuItem(
    id: 'share-watched',
    label: t.ng.shareWatched,
    icon: Symbols.done_all_rounded,
    trailing: _NgOnOff(on: prefs.shareWatched),
    onSelect: () => prefs.shareWatched = !prefs.shareWatched,
  ),
];

class _NgOnOff extends StatelessWidget {
  const _NgOnOff({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Text(
      on ? t.ng.on : t.ng.off,
      style: tokens.text(13, 16, on ? tokens.accent : tokens.textTertiary, weight: FontWeight.w600),
    );
  }
}
