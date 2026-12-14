import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../focus/back_press.dart';
import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../navigation/main_screen_scope.dart';
import '../../../navigation/ui_hooks.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../screens/profile/add_local_profile_screen.dart';
import '../../../screens/profile/borrow_connection_screen.dart';
import '../../../screens/profile/profile_detail_screen.dart';
import '../../../screens/profile/profile_switch_screen.dart';
import '../../../screens/settings/settings_screen.dart';
import '../../../i18n/app_locale_utils.dart';
import '../../../i18n/presentation_formats.dart';
import '../../../models/transcode_quality_preset.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/trackers_provider.dart';
import '../../../screens/settings/tracker_service_info.dart';
import '../../core/prefs/ng_prefs.dart';
import '../../../services/settings_service.dart';
import '../../../utils/quality_preset_labels.dart';
import '../../../utils/platform_detector.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/setting_tile.dart';
import '../../../widgets/settings_section.dart';
import '../focus/ng_back_ladder.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_capsule.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_pressable.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../onboarding/ng_onb_hooks.dart' show ngPinForSettings;
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_obsidian.dart';
import '../theme/ng_tokens.dart';
import '../../../screens/settings/parental_controls_screen.dart';
import '../../../screens/settings/services_settings_screen.dart';
import 'ng_settings_about.dart';
import 'ng_settings_rows.dart' show NgPageRow;
import 'pages/ng_set_appearance.dart';
import 'pages/ng_set_audio.dart';
import 'pages/ng_set_downloads.dart';
import 'pages/ng_set_help.dart';
import 'pages/ng_set_home.dart';
import 'pages/ng_set_language.dart';
import 'pages/ng_set_livetv.dart';
import 'pages/ng_set_notifications.dart';
import 'pages/ng_set_parental.dart';
import 'pages/ng_set_playback.dart';
import 'pages/ng_set_remote.dart';
import 'pages/ng_set_services.dart';
import 'pages/ng_set_system.dart';
import 'ng_settings_organizer.dart';
import 'pages/ng_set_edit_connection.dart';
import 'pages/ng_set_cloud_files.dart';
import 'pages/ng_set_form.dart';
import 'pages/ng_set_iptv_channels.dart';
import 'pages/ng_set_logs.dart';
import 'pages/ng_set_theme_editor.dart';
import 'pages/ng_set_report.dart';

/// Settings on TV is Keith's SettingsScreen, drawn by [ngTvSettings]; elsewhere the screen stays as it is.
Widget? buildNgSettings(BuildContext context, {Key? key}) => PlatformDetector.isTV() ? SettingsScreen(key: key) : null;

/// S3 settings (boards set-01 to set-41): the screen's parts and pages become the two-pane settings page.
const TvSettingsHooks ngTvSettings = TvSettingsHooks(
  root: _root,
  locked: _locked,
  page: _page,
  group: _group,
  row: _row,
  segmented: _segmented,
  helpHint: _helpHint,
  slider: _slider,
  organizer: ngOrganizer,
  editConnection: ngEditConnection,
  logs: ngLogs,
  iptvChannels: ngIptvChannels,
  issueReport: ngIssueReport,
  form: ngForm,
  cloudFiles: ngCloudFiles,
  themeEditor: ngThemeEditor,
);

Widget? _root(BuildContext context, TvSettingsRootRequest request) =>
    PlatformDetector.isTV() ? NgSettings(request: request) : null;

Widget? _locked(BuildContext context, TvSettingsLockedRequest request) =>
    PlatformDetector.isTV() ? NgSettingsLocked(request: request) : null;

/// The 16 categories of set-01, in order.
enum NgSettingsCategory {
  profiles('users'),
  servers('server'),
  playback('play'),
  audio('sub'),
  home('grid'),
  appearance('pic'),
  remote('remote'),
  liveTv('live'),
  downloads('download'),
  services('link'),
  parental('lock'),
  language('globe'),
  notifications('bell'),
  system('wrench'),
  help('help'),
  about('info');

  const NgSettingsCategory(this.glyph);

  final String glyph;

  String get label {
    final c = t.ng.s3.set.cat;
    return switch (this) {
      profiles => c.profiles,
      servers => c.servers,
      playback => c.playback,
      audio => c.audio,
      home => c.home,
      appearance => c.appearance,
      remote => c.remote,
      liveTv => c.liveTv,
      downloads => c.downloads,
      services => c.services,
      parental => c.parental,
      language => c.language,
      notifications => c.notifications,
      system => c.system,
      help => c.help,
      about => c.about,
    };
  }
}

/// What a category's pane holds: Keith parts (rows and groups of the settings screen), a Keith settings screen, or
/// rows of its own around them.
typedef _PaneEntry = Widget Function(BuildContext context);

List<_PaneEntry>? _entries(NgSettingsCategory category, Map<TvSettingsPart, WidgetBuilder> parts) {
  List<_PaneEntry> pick(List<TvSettingsPart> wanted) => [for (final p in wanted) ?parts[p]];
  return switch (category) {
    NgSettingsCategory.profiles => [
      (_) => const _SwitchProfileRow(),
      (_) => const _EditProfileRow(),
      (_) => const _AddProfileRow(),
      ...pick([TvSettingsPart.household]),
      (_) => const _BorrowRow(),
      (_) => const _PickerAtStartRow(),
    ],
    NgSettingsCategory.servers => pick([TvSettingsPart.addConnection, TvSettingsPart.manageLibraries]),
    NgSettingsCategory.remote => pick([TvSettingsPart.controls]),
    NgSettingsCategory.downloads => pick([TvSettingsPart.downloads, TvSettingsPart.screenshots]),
    NgSettingsCategory.notifications => pick([TvSettingsPart.newEpisodes]),
    NgSettingsCategory.system => pick([
      TvSettingsPart.general,
      TvSettingsPart.mediaSessions,
      TvSettingsPart.supporter,
      TvSettingsPart.updates,
      TvSettingsPart.backup,
    ]),
    NgSettingsCategory.help => pick([TvSettingsPart.advanced]),
    _ => null,
  };
}

/// A Keith settings screen that fills a category's pane by itself.
Widget? _hosted(BuildContext context, NgSettingsCategory category) => switch (category) {
  NgSettingsCategory.playback => const NgSetPlayback(),
  NgSettingsCategory.home => const NgSetHome(),
  NgSettingsCategory.appearance => const NgSetAppearance(),
  NgSettingsCategory.liveTv => const NgSetLivetv(),
  NgSettingsCategory.remote => const NgSetRemote(),
  NgSettingsCategory.downloads => const NgSetDownloads(),
  NgSettingsCategory.notifications => const NgSetNotifications(),
  NgSettingsCategory.system => const NgSetSystem(),
  NgSettingsCategory.help => const NgSetHelp(),
  NgSettingsCategory.services => const NgSetServices(),
  NgSettingsCategory.parental => const NgSetParental(),
  NgSettingsCategory.language => const NgSetLanguage(),
  NgSettingsCategory.about => const NgSettingsAbout(),
  _ => null,
};

/// Whether a category has anything to show on this TV (no downloads on Apple TV, no notifications without a
/// profile and so on).
bool _shown(NgSettingsCategory category, Map<TvSettingsPart, WidgetBuilder> parts) => switch (category) {
  NgSettingsCategory.downloads => parts.containsKey(TvSettingsPart.downloads),
  NgSettingsCategory.notifications => parts.containsKey(TvSettingsPart.newEpisodes),
  _ => true,
};

String? _categoryValue(BuildContext context, NgSettingsCategory category) {
  switch (category) {
    case NgSettingsCategory.playback:
      final preset = SettingsService.instance.read(SettingsService.defaultQualityPreset);
      return preset == TranscodeQualityPreset.original ? t.ng.s3.set.playbackValue : qualityPresetLabel(preset);
    case NgSettingsCategory.language:
      return LocaleSettings.currentLocale.nativeName;
    case NgSettingsCategory.home:
      return ngSetHomeValue();
    case NgSettingsCategory.parental:
      return ngSetParentalValue();
    case NgSettingsCategory.notifications:
      return ngSetNotificationsValue();
    case NgSettingsCategory.appearance:
      return NgPrefs.titleLogos ? t.ng.s3.set.appearance.logosOn : t.ng.s3.set.appearance.logosOff;
    case NgSettingsCategory.audio:
      return SettingsService.instance.read(SettingsService.subtitleLanguageOrder).firstOrNull;
    case NgSettingsCategory.downloads:
      final downloads = context.watch<DownloadProvider?>();
      if (downloads == null) return null;
      final count = downloads.downloadedMovies.length + downloads.downloadedEpisodes.length;
      return count == 0 ? null : t.ng.s3.set.downloadsValue(n: formatDecimal(count, maximumDecimals: 0));
    case NgSettingsCategory.services:
      if (context.watch<TrackersProvider?>() == null) return null;
      final names = [
        for (final info in TrackerServiceInfo.all)
          if (info.isConnected(context)) info.displayName,
      ];
      return names.isEmpty ? null : names.join(', ');
    case NgSettingsCategory.profiles:
      break;
    default:
      return null;
  }
  final profiles = context.watch<ActiveProfileProvider?>();
  final active = profiles?.active;
  if (profiles == null || active == null) return null;
  final others = profiles.profiles.length - 1;
  return others > 0 ? t.ng.s3.set.profilesValue(name: active.displayName, count: others) : active.displayName;
}

// ---------------------------------------------------------------------------------------------------------------
// Scope

/// The settings page around its pane and the pages opened from it. Keith's settings widgets look for this to draw
/// themselves as S3 rows; outside it they stay as they are.
class NgSettingsScope extends InheritedWidget {
  const NgSettingsScope({super.key, required this.state, required this.category, required super.child});

  final NgSettingsState state;
  final NgSettingsCategory category;

  static NgSettingsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NgSettingsScope>();

  @override
  bool updateShouldNotify(NgSettingsScope oldWidget) => category != oldWidget.category || state != oldWidget.state;
}

/// The pages on the settings navigator, bottom first.
class _Routes extends NavigatorObserver {
  final List<Route<dynamic>> stack = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => stack.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => stack.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => stack.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : stack.indexOf(oldRoute);
    if (i >= 0 && newRoute != null) {
      stack[i] = newRoute;
    } else if (newRoute != null) {
      stack.add(newRoute);
    }
  }
}

/// Marks the category's own page inside the pane (as against a page opened from it).
class _PaneRoot extends InheritedWidget {
  const _PaneRoot({required this.title, required super.child});

  final String title;

  static _PaneRoot? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<_PaneRoot>();

  @override
  bool updateShouldNotify(_PaneRoot oldWidget) => title != oldWidget.title;
}

/// The title a page shows, for the pane titles of the pages it opens ("Parent › Page").
class _PageTitle extends InheritedWidget {
  const _PageTitle({required this.title, required super.child});

  final String title;

  static String? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<_PageTitle>()?.title;

  @override
  bool updateShouldNotify(_PageTitle oldWidget) => title != oldWidget.title;
}

// ---------------------------------------------------------------------------------------------------------------
// The page

/// Two panes (S3 §6): the category list x 92 to 392 and the pane x 404 to 924 (right-anchored), y 70 to 526
/// (bottom-anchored). Pages opened from the pane go on a navigator of their own, drawn in the same frame.
class NgSettings extends StatefulWidget {
  const NgSettings({super.key, required this.request, this.initialCategory});

  final TvSettingsRootRequest request;

  /// For goldens: the category open at first.
  final NgSettingsCategory? initialCategory;

  @override
  State<NgSettings> createState() => NgSettingsState();
}

class NgSettingsState extends State<NgSettings> {
  static NgSettingsCategory _lastCategory = NgSettingsCategory.profiles;

  late NgSettingsCategory _category = widget.initialCategory ?? _lastCategory;
  final GlobalKey<NavigatorState> _nav = GlobalKey();
  final FocusNode _shellFocus = FocusNode(debugLabel: 'ng settings', skipTraversal: true);
  final FocusNode _searchNode = FocusNode(debugLabel: 'settings search');
  final Map<NgSettingsCategory, FocusNode> _catNodes = {
    for (final c in NgSettingsCategory.values) c: FocusNode(debugLabel: 'settings ${c.name}'),
  };
  FocusScopeNode _pane = FocusScopeNode(debugLabel: 'settings pane');
  final List<VoidCallback> _removeSteps = [];
  Timer? _follow;
  bool _stepsAdded = false;
  final _Routes _routes = _Routes();
  final Map<Route<dynamic>, String> _titles = {};

  /// The pane title of the page under [route]: the category's name for a page opened from the category.
  String parentTitle(Route<dynamic>? route) {
    final i = route == null ? -1 : _routes.stack.indexOf(route);
    if (i <= 1) return _category.label;
    return _titles[_routes.stack[i - 1]] ?? _category.label;
  }

  void setTitle(Route<dynamic>? route, String title) {
    if (route != null) _titles[route] = title;
  }

  NgSettingsCategory get category => _category;

  Map<TvSettingsPart, WidgetBuilder> get parts => widget.request.parts;

  List<NgSettingsCategory> get categories => [
    for (final c in NgSettingsCategory.values)
      if (_shown(c, parts)) c,
  ];

  @override
  void initState() {
    super.initState();
    widget.request.attachFocus(focusList);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stepsAdded) return;
    _stepsAdded = true;
    final ladder = NgBackLadderScope.maybeOf(context);
    if (ladder == null) return;
    _removeSteps
      ..add(
        ladder.add(
          NgBackStep(
            rung: NgBackRung.popRoute,
            isActive: () => _shellFocus.hasFocus && (_nav.currentState?.canPop() ?? false),
            run: () => unawaited(_nav.currentState?.maybePop()),
            debugLabel: 'settings page up one level',
          ),
        ),
      )
      ..add(
        ladder.add(
          NgBackStep(
            rung: NgBackRung.returnToFirstRegion,
            isActive: () => _pane.hasFocus,
            run: focusList,
            debugLabel: 'settings pane to categories',
          ),
        ),
      )
      ..add(
        ladder.add(
          NgBackStep(
            rung: NgBackRung.focusRail,
            isActive: () => _searchNode.hasFocus || _catNodes.values.any((n) => n.hasFocus),
            run: () => MainScreenFocusScope.focusSidebarOf(context),
            debugLabel: 'settings categories to rail',
          ),
        ),
      );
  }

  @override
  void didUpdateWidget(NgSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.request, widget.request)) widget.request.attachFocus(focusList);
  }

  @override
  void dispose() {
    widget.request.attachFocus(null);
    for (final remove in _removeSteps) {
      remove();
    }
    _follow?.cancel();
    _shellFocus.dispose();
    _searchNode.dispose();
    for (final n in _catNodes.values) {
      n.dispose();
    }
    _pane.dispose();
    super.dispose();
  }

  /// Focus on the category list, on the category open (Back from the pane, Left from a page, the shell's focus).
  void focusList() {
    final nav = _nav.currentState;
    if (nav != null && nav.canPop()) {
      nav.popUntil((route) => route.isFirst);
    } else {
      _catNodes[_category]?.requestFocus();
    }
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) _catNodes[_category]?.requestFocus();
      })
      ..ensureVisualUpdate();
  }

  void _focusedCategory(NgSettingsCategory c) {
    _follow?.cancel();
    if (c == _category) return;
    _follow = Timer(const Duration(milliseconds: 150), () => _open(c));
  }

  void _open(NgSettingsCategory c) {
    if (!mounted || c == _category) return;
    _lastCategory = c;
    final old = _pane;
    setState(() {
      _category = c;
      _pane = FocusScopeNode(debugLabel: 'settings pane');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  /// Right or OK on a category: into the pane, on the row used last in this visit or else the first row.
  void enterPane(NgSettingsCategory c) {
    _follow?.cancel();
    if (c != _category) _open(c);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Entering a pane from the category list always lands on its first row (a remembered row once let a toggle be
      // flipped by accident).
      _focusFirstIn(_pane);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Left from the pane where nothing is to its left: back to the list.
  KeyEventResult paneKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.arrowLeft) return KeyEventResult.ignored;
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null && primary.focusInDirection(TraversalDirection.left)) return KeyEventResult.handled;
    if (event is KeyDownEvent) focusList();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return NgSettingsScope(
      state: this,
      category: _category,
      child: Focus(
        focusNode: _shellFocus,
        canRequestFocus: false,
        child: NgInsetHost(
          child: Navigator(
            key: _nav,
            // The category list's ring starts at x 92, 4 dp left of the content area.
            clipBehavior: Clip.none,
            observers: [_routes],
            onGenerateInitialRoutes: (_, _) => [
              PageRouteBuilder<void>(
                transitionDuration: Duration.zero,
                reverseTransitionDuration: Duration.zero,
                pageBuilder: (_, _, _) => const _SettingsHome(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The first page: the category list (focusable) and the open category's pane.
class _SettingsHome extends StatelessWidget {
  const _SettingsHome();

  @override
  Widget build(BuildContext context) {
    final scope = NgSettingsScope.maybeOf(context)!;
    final state = scope.state;
    final category = scope.category;
    final label = category.label;
    return _SettingsFrame(
      listFocusable: true,
      paneTitle: NgPanelTitle(label, size: 17.5, lineHeight: 22),
      pane: FocusScope(
        key: ObjectKey(state._pane),
        node: state._pane,
        onKeyEvent: state.paneKey,
        child: _PaneRoot(
          title: label,
          child: _PageTitle(
            title: label,
            child: _CategoryPane(key: ValueKey(category), category: category),
          ),
        ),
      ),
    );
  }
}

/// Title, clock, category list and pane. The content area starts right of the rail (x 96).
class _SettingsFrame extends StatelessWidget {
  const _SettingsFrame({required this.listFocusable, required this.paneTitle, required this.pane});

  final bool listFocusable;
  final Widget paneTitle;
  final Widget pane;

  static const double _left = 96;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Material(
      type: MaterialType.transparency,
      child: DefaultTextStyle(
        style: NgKit.text(14, 20, tokens.textPrimary),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // S5 (settings-1080): a quiet category column with a hairline on its right, the page on the plain
            // canvas (no rounded pane), rows as outlined cards.
            Positioned(left: 104 - _left, top: 21, child: NgPageTitle(t.ng.s3.set.title, size: 17.5, lineHeight: 22)),
            const Positioned(right: 48, top: 27, child: NgClock()),
            Positioned(
              left: 92 - _left,
              top: 66,
              width: 260,
              bottom: 14,
              child: listFocusable ? const _CategoryList() : const ExcludeFocus(child: _CategoryList(owner: false)),
            ),
            Positioned(
              left: 358 - _left,
              top: 0,
              bottom: 0,
              width: 1,
              child: const ColoredBox(color: Color(0x12FFFFFF)),
            ),
            Positioned(
              left: 382 - _left,
              top: 21,
              right: 36,
              bottom: 14,
              child: Stack(
                children: [
                  Positioned(left: 0, top: 0, right: 0, child: DefaultTextStyle.merge(child: paneTitle)),
                  Positioned(
                    left: 0,
                    top: 52,
                    right: 0,
                    bottom: 0,
                    child: NgRowBoost(
                      child: NgRowCards(
                        child: Theme(
                          data: _paneTheme(context),
                          child: DefaultTextStyle(style: NgKit.text(13, 18, tokens.textSecondary), child: pane),
                        ),
                      ),
                    ),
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

class _CategoryList extends StatelessWidget {
  const _CategoryList({this.owner = true});

  /// The home page's list owns the category focus nodes; a sub-page's copy behind it (no focus) must not take
  /// them, or they would leave with the sub-page.
  final bool owner;

  @override
  Widget build(BuildContext context) {
    final scope = NgSettingsScope.maybeOf(context)!;
    final state = scope.state;
    final cats = state.categories;
    return _FadedScroll(
      fade: NgTokens.of(context).base,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, event) {
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          final focused = cats.where((c) => state._catNodes[c]!.hasFocus).firstOrNull;
          if (focused == null) {
            if (!state._searchNode.hasFocus) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              if (event is KeyDownEvent) MainScreenFocusScope.focusSidebarOf(context);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
              if (event is KeyDownEvent) state.widget.request.onSearch?.call();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            if (event is KeyDownEvent) state.enterPane(focused);
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            if (event is KeyDownEvent) MainScreenFocusScope.focusSidebarOf(context);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (state.widget.request.onSearch case final onSearch?)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: NgRow(
                  label: t.common.search,
                  icon: 'search',
                  small: true,
                  width: 260,
                  height: 32,
                  focusNode: owner ? state._searchNode : null,
                  onFocusChange: (focused) {
                    if (focused) state._follow?.cancel();
                  },
                  onPressed: onSearch,
                ),
              ),
            for (final c in cats)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    SettingsService.instance.listenable(SettingsService.defaultQualityPreset),
                    SettingsService.instance.listenable(SettingsService.appLocale),
                  ]),
                  builder: (context, _) => NgRow(
                    label: c.label,
                    icon: c.glyph,
                    small: true,
                    height: 32,
                    width: 260,
                    current: c == scope.category,
                    currentBar: true,
                    focusNode: owner ? state._catNodes[c] : null,
                    end: switch (_categoryValue(context, c)) {
                      final v? => NgRowEnd.value(v, chevron: false),
                      null => null,
                    },
                    onFocusChange: (f) {
                      if (f) state._focusedCategory(c);
                    },
                    onPressed: () => state.enterPane(c),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A category's own page in the pane.
class _CategoryPane extends StatelessWidget {
  const _CategoryPane({super.key, required this.category});

  final NgSettingsCategory category;

  @override
  Widget build(BuildContext context) {
    final state = NgSettingsScope.maybeOf(context)!.state;
    final hosted = _hosted(context, category);
    if (hosted != null) {
      final advanced = _advancedFor(category, state.parts);
      return advanced == null ? hosted : _AdvancedScope(page: advanced, child: hosted);
    }
    if (category == NgSettingsCategory.audio) {
      return NgSetAudioSubs(accountRow: state.parts[TvSettingsPart.accountPreferences]);
    }
    final entries = _entries(category, state.parts) ?? const [];
    final built = [for (final e in entries) e(context)];
    if (built.isEmpty) {
      return Center(child: Text(t.ng.s3.set.nothingHere, style: NgKit.text(14, 20, NgTokens.of(context).textTertiary)));
    }
    return _PaneScroll(slivers: [SliverList(delegate: SliverChildListDelegate(_grouped(built)))]);
  }
}

/// Loose rows next to each other go in one group; groups stay as they are.
List<Widget> _grouped(List<Widget> widgets) {
  final out = <Widget>[];
  var loose = <Widget>[];
  void flush() {
    if (loose.isEmpty) return;
    out.add(SettingsGroup(children: loose));
    loose = [];
  }

  for (final w in widgets) {
    if (w is SettingsGroup) {
      flush();
      out.add(w);
    } else {
      loose.add(w);
    }
  }
  flush();
  return out;
}

/// A page opened from the pane: the same frame, the list drawn but not focusable, "Parent › Page" over the pane.
class _SubPage extends StatefulWidget {
  const _SubPage({required this.request, this.help = true, this.footer});

  final Widget? footer;

  final TvSettingsPageRequest request;

  /// Keith's page: the rows' explanations go to the hint line.
  final bool help;

  @override
  State<_SubPage> createState() => _SubPageState();
}

class _SubPageState extends State<_SubPage> {
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'settings page');
  final BackPressGate _gate = BackPressGate();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_scope.hasFocus) _focusFirstIn(_scope);
    });
  }

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  KeyEventResult _key(NgSettingsState state, FocusNode node, KeyEvent event) {
    final onBack = widget.request.onBackPressed;
    if (onBack != null && event.logicalKey.isBackKey) return _gate.handle(event, onBack);
    if (event.logicalKey != LogicalKeyboardKey.arrowLeft || event is KeyUpEvent) return KeyEventResult.ignored;
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null && primary.focusInDirection(TraversalDirection.left)) return KeyEventResult.handled;
    if (event is KeyDownEvent) state.focusList();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final state = NgSettingsScope.maybeOf(context)!.state;
    final title = ngSentenceCase(_plain(widget.request.title) ?? '');
    final route = ModalRoute.of(context);
    state.setTitle(route, title);
    final parent = state.parentTitle(route);
    return _SettingsFrame(
      listFocusable: false,
      paneTitle: _Crumb(parent: parent, title: title),
      pane: FocusScope(
        node: _scope,
        onKeyEvent: (node, event) => _key(state, node, event),
        child: _PageTitle(
          title: title,
          child: widget.help
              ? _HelpHost(child: _PaneScroll(slivers: widget.request.slivers))
              : _withFooter(_PaneScroll(slivers: widget.request.slivers), widget.footer),
        ),
      ),
    );
  }
}

/// "Parent › Page": the parent in t3.
class _Crumb extends StatelessWidget {
  const _Crumb({required this.parent, required this.title});

  final String parent;
  final String title;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Row(
      children: [
        Flexible(
          child: Text(
            parent,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NgKit.text(20, 26, tokens.textTertiary, weight: FontWeight.w600),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: NgGlyph('chev', size: 16, color: tokens.textTertiary),
        ),
        Flexible(flex: 2, child: NgPanelTitle(title)),
      ],
    );
  }
}

/// The pane's scrolling rows, with a 40 fade at an edge that has more beyond it.
class _PaneScroll extends StatelessWidget {
  const _PaneScroll({required this.slivers});

  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) => _FadedScroll(
    fade: identical(NgTokens.of(context), NgTokens.tv) ? NgKit.settingsPaneInk : NgTokens.of(context).panelSurface,
    readable: true,
    slivers: [
      ...slivers,
      // Clear of the bottom fade and the hint line, so the last row is never cut.
      const SliverToBoxAdapter(child: SizedBox(height: _FadedScrollState.clearance + 4)),
    ],
  );
}

class _FadedScroll extends StatefulWidget {
  const _FadedScroll({required this.fade, this.child, this.slivers, this.readable = false});

  final Color fade;

  /// A page with nothing to focus (privacy, licences, what's new) is a reading page (set-35): the block itself takes
  /// focus with the ring, and Up/Down scroll it by 80% of its height.
  final bool readable;
  final Widget? child;
  final List<Widget>? slivers;

  @override
  State<_FadedScroll> createState() => _FadedScrollState();
}

class _FadedScrollState extends State<_FadedScroll> {
  bool _above = false;
  bool _below = false;
  final ScrollController _controller = ScrollController();
  final FocusNode _read = _ReadingNode();

  /// The focused row keeps this far from the bottom edge (past the 40 dp fade) and 36 dp from the top (past its 30).
  static const double clearance = 52;
  static const double topClearance = 36;

  bool _waitingForScroll = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusMoved);
    if (widget.readable) FocusManager.instance.addListener(_focusChanged);
  }

  /// Flutter's own scroll-into-view stops with the row's edge on the viewport's edge, which is under the fade: once
  /// it has settled, move the row clear of it.
  void _focusMoved() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepClear());
  }

  void _keepClear() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    if (position.isScrollingNotifier.value) {
      if (_waitingForScroll) return;
      _waitingForScroll = true;
      void settled() {
        if (position.isScrollingNotifier.value) return;
        position.isScrollingNotifier.removeListener(settled);
        _waitingForScroll = false;
        _keepClear();
      }

      position.isScrollingNotifier.addListener(settled);
      return;
    }
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus == null || focus.findAncestorStateOfType<_FadedScrollState>() != this) return;
    final row = focus.findRenderObject();
    final view = context.findRenderObject();
    if (row is! RenderBox || view is! RenderBox || !row.attached || !view.attached || !row.hasSize) return;
    final top = row.localToGlobal(Offset.zero, ancestor: view).dy;
    final bottom = top + row.size.height;
    var by = 0.0;
    if (bottom > view.size.height - clearance) {
      by = bottom - (view.size.height - clearance);
    } else if (position.pixels > position.minScrollExtent && top < topClearance) {
      by = top - topClearance;
    }
    final to = (position.pixels + by).clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((to - position.pixels).abs() < 1) return;
    if (NgKit.debugFreezeMotion) {
      _controller.jumpTo(to);
    } else {
      unawaited(_controller.animateTo(to, duration: const Duration(milliseconds: 120), curve: Curves.easeOutCubic));
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusMoved);
    if (widget.readable) FocusManager.instance.removeListener(_focusChanged);
    _read.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _focusChanged() {
    final ringed = _ringed;
    if (ringed != _wasRinged && mounted) setState(() => _wasRinged = ringed);
  }

  bool _wasRinged = false;

  /// The block is ringed when it has focus itself, or when what has focus inside it draws no focus of its own
  /// (Keith's reading pages focus the text).
  bool get _ringed {
    if (_read.hasPrimaryFocus) return true;
    if (!_read.hasFocus) return false;
    final context = FocusManager.instance.primaryFocus?.context;
    return context != null &&
        context.findAncestorWidgetOfExactType<NgPressable>() == null &&
        context.findAncestorWidgetOfExactType<NgDrawsOwnFocus>() == null;
  }

  KeyEventResult _readKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final down = key == LogicalKeyboardKey.arrowDown;
    if (!_read.hasPrimaryFocus || (!down && key != LogicalKeyboardKey.arrowUp)) return KeyEventResult.ignored;
    if (event is KeyUpEvent || !_controller.hasClients) return KeyEventResult.handled;
    final p = _controller.position;
    final to = (p.pixels + (down ? 1 : -1) * p.viewportDimension * 0.8).clamp(p.minScrollExtent, p.maxScrollExtent);
    if (NgKit.debugFreezeMotion) {
      _controller.jumpTo(to);
    } else {
      unawaited(_controller.animateTo(to, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic));
    }
    return KeyEventResult.handled;
  }

  bool _metrics(ScrollMetricsNotification n) {
    _update(n.metrics);
    return false;
  }

  bool _scrolled(ScrollUpdateNotification n) {
    _update(n.metrics);
    return false;
  }

  void _update(ScrollMetrics m) {
    if (m.axis != Axis.vertical) return;
    final above = m.extentBefore > 1;
    final below = m.extentAfter > 1;
    if (above == _above && below == _below) return;
    setState(() {
      _above = above;
      _below = below;
    });
  }

  @override
  Widget build(BuildContext context) {
    final slivers = widget.slivers;
    final scroll = slivers != null
        ? CustomScrollView(controller: _controller, slivers: slivers)
        : SingleChildScrollView(controller: _controller, child: widget.child);
    final faded = NotificationListener<ScrollMetricsNotification>(
      onNotification: _metrics,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: _scrolled,
        child: Stack(
          children: [
            Positioned.fill(child: ClipRect(child: scroll)),
            if (_above)
              Positioned(left: 0, right: 0, top: 0, height: 30, child: NgEdgeFade(color: widget.fade, up: true)),
            if (_below) Positioned(left: 0, right: 0, bottom: 0, height: 40, child: NgEdgeFade(color: widget.fade)),
          ],
        ),
      ),
    );
    if (!widget.readable) return faded;
    final tokens = NgTokens.of(context);
    return Focus(
      focusNode: _read,
      onKeyEvent: _readKey,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: _ringed ? BorderSide(color: tokens.accent, width: 2.5) : BorderSide.none,
          ),
        ),
        child: faded,
      ),
    );
  }
}

/// The focus of a reading page's text block.
class _ReadingNode extends FocusNode {
  _ReadingNode() : super(skipTraversal: true);
}

/// Focus the first focusable row of [scope] (top, then left); a page with no rows takes focus as a whole.
void _focusFirstIn(FocusScopeNode scope) {
  final nodes = [
    for (final n in scope.traversalDescendants)
      if (n.canRequestFocus && !n.skipTraversal && n.context != null && n is! FocusScopeNode) n,
  ];
  if (nodes.isEmpty) {
    final reading = scope.descendants.where((n) => n is _ReadingNode && n.context != null).firstOrNull;
    (reading ?? scope).requestFocus();
    return;
  }
  nodes.sort((a, b) {
    final c = a.rect.top.compareTo(b.rect.top);
    return c != 0 ? c : a.rect.left.compareTo(b.rect.left);
  });
  nodes.first.requestFocus();
}

// ---------------------------------------------------------------------------------------------------------------
// Profiles and household: rows of its own around Keith's screens.

class _SwitchProfileRow extends StatelessWidget {
  const _SwitchProfileRow();

  @override
  Widget build(BuildContext context) {
    final active = context.select<ActiveProfileProvider?, String?>((p) => p?.active?.displayName);
    return NgRow(
      label: t.ng.s3.set.switchProfile,
      end: active == null ? NgRowEnd.chevron() : NgRowEnd.value(active),
      onPressed: () => Navigator.of(
        context,
        rootNavigator: true,
      ).push(MaterialPageRoute<void>(builder: (_) => const ProfileSwitchScreen())),
    );
  }
}

class _EditProfileRow extends StatelessWidget {
  const _EditProfileRow();

  @override
  Widget build(BuildContext context) {
    final active = context.select<ActiveProfileProvider?, Object?>((p) => p?.active);
    if (active == null) return const SizedBox.shrink();
    final s = t.ng.s3.set;
    return NgRow(
      label: s.editProfile,
      caption: s.editProfileCaption,
      end: NgRowEnd.chevron(),
      onPressed: () {
        final profile = context.read<ActiveProfileProvider>().active;
        if (profile == null) return;
        unawaited(
          Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ProfileDetailScreen(profile: profile))),
        );
      },
    );
  }
}

class _AddProfileRow extends StatelessWidget {
  const _AddProfileRow();

  @override
  Widget build(BuildContext context) => NgRow(
    label: t.ng.s3.set.addProfile,
    end: NgRowEnd.chevron(),
    onPressed: () =>
        unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AddLocalProfileScreen()))),
  );
}

class _BorrowRow extends StatelessWidget {
  const _BorrowRow();

  @override
  Widget build(BuildContext context) {
    final count = context.select<ActiveProfileProvider?, int>((p) => p?.profiles.length ?? 0);
    if (count < 2) return const SizedBox.shrink();
    final s = t.ng.s3.set;
    return NgRow(
      label: s.borrow,
      caption: s.borrowCaption,
      end: NgRowEnd.chevron(),
      onPressed: () {
        final profile = context.read<ActiveProfileProvider>().active;
        if (profile == null) return;
        unawaited(
          Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => BorrowConnectionScreen(targetProfile: profile, popOnSuccess: true)),
          ),
        );
      },
    );
  }
}

class _PickerAtStartRow extends StatelessWidget {
  const _PickerAtStartRow();

  @override
  Widget build(BuildContext context) {
    final count = context.select<ActiveProfileProvider?, int>((p) => p?.profiles.length ?? 0);
    if (count < 2) return const SizedBox.shrink();
    return SettingSwitchTile(
      pref: SettingsService.requireProfileSelectionOnOpen,
      icon: Symbols.person_rounded,
      title: t.settings.requireProfileSelectionOnOpen,
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Settings PIN

/// Settings while the profile's PIN is still to be typed: the page with a lock state in the pane.
class NgSettingsLocked extends StatefulWidget {
  const NgSettingsLocked({super.key, required this.request});

  final TvSettingsLockedRequest request;

  @override
  State<NgSettingsLocked> createState() => _NgSettingsLockedState();
}

class _NgSettingsLockedState extends State<NgSettingsLocked> {
  @override
  void initState() {
    super.initState();
    // The PIN question that opens over this page is the Settings PIN (set-26): lock mark and title.
    ngPinForSettings = true;
  }

  @override
  void dispose() {
    ngPinForSettings = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = t.ng.s3.set;
    final tokens = NgTokens.of(context);
    final request = widget.request;
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned(left: 104 - 96, top: 27, child: NgPageTitle(s.title)),
          const Positioned(right: 48, top: 27, child: NgClock()),
          // The page behind the PIN panel, dimmed: the category names and the empty pane.
          Positioned(
            left: 92 - 96,
            top: 72,
            width: 300,
            child: Opacity(
              opacity: 0.6,
              child: Column(
                children: [
                  for (final c in NgSettingsCategory.values)
                    SizedBox(
                      height: 32,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 36),
                          child: Text(
                            c.label,
                            style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 404 - 96,
            top: 70,
            right: 36,
            bottom: 14,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: identical(tokens, NgTokens.tv)
                    ? NgKit.settingsPane.withValues(alpha: 0.45)
                    : tokens.panelSurface,
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          if (!request.checking)
            Positioned.fill(
              child: Center(
                child: NgStateBlock(
                  icon: 'lock',
                  title: s.locked,
                  body: s.lockedBody,
                  actions: [NgPill(label: s.unlock, autofocus: true, onPressed: request.onUnlock)],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Keith's widgets inside the settings page

/// A settings page drawn from its set-* board: [children] are S3 rows ([ngRowGap] apart) and [NgSettingsLabel]s.
/// In the pane it is the category's page; pushed from a row it is a sub-page shown as "Parent › [title]".
class NgSettingsPage extends StatelessWidget {
  const NgSettingsPage({super.key, required this.title, required this.children, this.footer});

  /// A line at the foot of the pane (key hints), under the scrolling rows.
  final Widget? footer;

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final advanced = context.getInheritedWidgetOfExactType<_AdvancedScope>()?.page;
    final children = [...this.children, if (advanced != null) NgPageRow(label: t.ng.s3.set.advanced, page: advanced)];
    final list = SliverPadding(
      padding: EdgeInsets.zero,
      sliver: SliverList.list(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0 && children[i] is! NgSettingsLabel) _RowHairline(hidden: children[i - 1] is NgSettingsLabel),
            children[i],
          ],
        ],
      ),
    );
    return _page(
          context,
          TvSettingsPageRequest(title: Text(title), slivers: [list]),
          help: false,
          footer: footer,
        ) ??
        CustomScrollView(slivers: [list]);
  }
}

/// The hairline between two rows of a page (so a switch at the far edge still reads with its label); it keeps the
/// row gap's height. [hidden] under a group label.
class _RowHairline extends StatelessWidget {
  const _RowHairline({this.hidden = false});

  final bool hidden;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: NgRowCards.of(context) ? 5.0 : ngRowGap,
    child: hidden || NgRowCards.of(context)
        ? null
        : Padding(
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

/// A group label inside a settings page: 12/600 t3 in 30 of space (S3-SPEC §6).
class NgSettingsLabel extends StatelessWidget {
  const NgSettingsLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 2), child: NgGroupLabel(text));
}

/// [footer] sits at the foot of the pane under the scrolling rows.
Widget _withFooter(Widget scroll, Widget? footer) => footer == null
    ? scroll
    : Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: scroll),
          footer,
        ],
      );

Widget? _page(BuildContext context, TvSettingsPageRequest request, {bool help = true, Widget? footer}) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  if (_PaneRoot.maybeOf(context) != null) {
    final scroll = _PaneScroll(slivers: request.slivers);
    return help ? _HelpHost(child: scroll) : _withFooter(scroll, footer);
  }
  return _SubPage(request: request, help: help, footer: footer);
}

/// Keith's pages explain their rows in a line under each; on TV the focused row's explanation sits in the hint
/// line at the foot of the pane instead (S3-SPEC §6: hints at (428, 493)), and the rows stay one line.
class _HelpHost extends StatefulWidget {
  const _HelpHost({required this.child});

  final Widget child;

  @override
  State<_HelpHost> createState() => _HelpHostState();
}

class _HelpHostState extends State<_HelpHost> {
  final ValueNotifier<String?> _help = ValueNotifier(null);

  @override
  void dispose() {
    _help.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return _HelpScope(
      help: _help,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: widget.child),
          SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: ValueListenableBuilder<String?>(
                valueListenable: _help,
                builder: (context, help, _) => Text(
                  help ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HelpScope extends InheritedWidget {
  const _HelpScope({required this.help, required super.child});

  final ValueNotifier<String?> help;

  static ValueNotifier<String?>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_HelpScope>()?.help;

  @override
  bool updateShouldNotify(_HelpScope oldWidget) => help != oldWidget.help;
}

/// Puts [caption] in the page's hint line while [child] (a row) has focus.
Widget _withHelp(BuildContext context, String? caption, Widget child) {
  final help = _HelpScope.maybeOf(context);
  if (help == null || caption == null) return child;
  return Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) {
      if (focused) {
        help.value = caption;
      } else if (help.value == caption) {
        help.value = null;
      }
    },
    child: child,
  );
}

const Set<String> _properWords = {
  'Plex',
  'Jellyfin',
  'Emby',
  'Dolby',
  'Vision',
  'Atmos',
  'Trakt',
  'Seerr',
  'Overseerr',
  'Jellyseerr',
  'Simkl',
  'AniList',
  'MyAnimeList',
  'MDBList',
  'Hardcover',
  'Letterboxd',
  'Android',
  'Google',
  'Apple',
  'Windows',
  'Linux',
  'Bluetooth',
  'English',
  'Chromecast',
  'Kodi',
  'Nextcloud',
  'Discord',
  'Tautulli',
  'Shield',
  'Nvidia',
  'YouTube',
  'Spotify',
  'Sonarr',
  'Radarr',
  'Lidarr',
  'Tidal',
  'Deezer',
  'Qobuz',
  'Infuse',
  'PleazyNG',
  'Pleazyng',
  'Plezy',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
  'TorBox',
  'Stremio',
  'Hue',
};

/// Keith's Title Case labels in plain sentence case ("Hardware Decoding" → "Hardware decoding"); names of things
/// and words written in capitals (HDR, mpv, AV1) stay as they are.
String ngSentenceCase(String label) {
  final words = label.split(' ');
  var start = true;
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (w.isEmpty) continue;
    if (!start) {
      final core = w.replaceAll(RegExp(r'^[(\["“]+|[)\]"”:,.!?]+$'), '');
      if (RegExp(r'^[A-Z][a-z]+(-[A-Z]?[a-z]+)*$').hasMatch(core) && !_properWords.contains(core)) {
        words[i] = w.replaceFirst(core, core.toLowerCase());
      }
    }
    start = w.endsWith(':') || w.endsWith('.') || w.endsWith('?') || w.endsWith('!');
  }
  return words.join(' ');
}

Widget? _group(BuildContext context, TvSettingsGroupRequest request) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  final title = request.title;
  final pageTitle = _PageTitle.maybeOf(context);
  final showTitle = title != null && title.isNotEmpty && title.toLowerCase() != pageTitle?.toLowerCase();
  return Padding(
    padding: EdgeInsets.only(top: showTitle ? 0 : 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle) NgSettingsLabel(ngSentenceCase(title)),
        for (var i = 0; i < request.children.length; i++) ...[
          if (i > 0) const SizedBox(height: 2),
          request.children[i],
        ],
      ],
    ),
  );
}

Widget? _row(BuildContext context, TvSettingsRowRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  final label = ngSentenceCase(_plain(r.title) ?? '');
  var caption = _plain(r.subtitle);
  String? value;
  final hint = r.subtitle;
  if (hint is SettingsHelpHint && hint.value != null && hint.text.startsWith(hint.value!)) {
    // "Value · what it does": the value goes to the row's end, the rest is the second line.
    final words = hint.value!;
    final cut = words.indexOf(' · ');
    value = cut < 0 ? words : words.substring(0, cut);
    final rest = hint.text.substring(value.length);
    caption = rest.startsWith(' · ') ? rest.substring(3) : (rest.isEmpty ? null : rest);
  }
  if (caption != null && caption.isEmpty) caption = null;
  final switchValue = r.switchValue;
  if (switchValue != null) {
    if (r.checkbox) {
      return _withHelp(
        context,
        caption,
        NgCheckRow(
          label: label,
          value: switchValue,
          onChanged: r.onSwitch,
          enabled: r.enabled,
          focusNode: r.focusNode,
          autofocus: r.autofocus,
        ),
      );
    }
    return _withHelp(
      context,
      caption,
      NgSwitchRow(
        label: label,
        value: switchValue,
        onChanged: r.onSwitch,
        enabled: r.enabled,
        focusNode: r.focusNode,
        autofocus: r.autofocus,
      ),
    );
  }
  // A row whose second line is its own identity (a server's address, a profile's kind) keeps it only when there is
  // no hint line to carry it.
  final keep = _HelpScope.maybeOf(context) == null ? caption : null;
  return _withHelp(
    context,
    caption,
    NgRow(
      label: label,
      caption: keep,
      end: r.info ? null : _end(r.trailing, value),
      current: r.selected,
      enabled: r.enabled,
      focusNode: r.focusNode,
      autofocus: r.autofocus,
      onMenu: r.onLongPress,
      onPressed: r.onTap ?? () {},
    ),
  );
}

Widget? _segmented(BuildContext context, TvSettingsSegmentedRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  return _withHelp(
    context,
    r.description.isEmpty ? null : r.description,
    NgSegmentedRow(
      label: ngSentenceCase(r.title),
      options: r.labels,
      index: r.selected < 0 ? 0 : r.selected,
      onChanged: r.onSelect,
    ),
  );
}

Widget? _helpHint(BuildContext context, String text) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  return Text(text, style: NgKit.text(13, 18, NgTokens.of(context).textTertiary));
}

Widget? _slider(BuildContext context, TvSettingsSliderRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  final steps = (r.divisions ?? 20).clamp(1, 100);
  final span = r.max - r.min;
  double valueAt(int i) => r.min + span * i / steps;
  final index = span <= 0 ? 0 : (((r.value - r.min) / span) * steps).round().clamp(0, steps);
  return NgSliderRow(
    label: ngSentenceCase(r.label ?? ''),
    index: index,
    count: steps + 1,
    enabled: r.onChanged != null,
    valueLabel: (i) {
      final v = valueAt(i);
      return r.format?.call(v) ?? (v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1));
    },
    onChanged: (i) {
      final v = valueAt(i);
      r.onChanged?.call(v);
      r.onChangeEnd?.call(v);
    },
  );
}

/// Keith's own text and icons inside the pane (intro lines, labels beside a control): the S3 type and colours.
ThemeData _paneTheme(BuildContext context) {
  final tokens = NgTokens.of(context);
  final base = Theme.of(context);
  TextStyle s(double size, double height, Color color, [FontWeight weight = FontWeight.w500]) =>
      NgKit.text(size, height, color, weight: weight);
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      titleLarge: s(20, 26, tokens.textPrimary, FontWeight.w700),
      titleMedium: s(14, 20, tokens.textPrimary, FontWeight.w600),
      titleSmall: s(13, 18, tokens.textPrimary, FontWeight.w600),
      bodyLarge: s(14, 20, tokens.textPrimary, FontWeight.w400),
      bodyMedium: s(13, 18, tokens.textSecondary),
      bodySmall: s(12, 16, tokens.textTertiary),
      labelLarge: s(12, 16, tokens.textTertiary, FontWeight.w600),
      labelMedium: s(12, 16, tokens.textTertiary),
      labelSmall: s(11, 14, tokens.textTertiary),
    ),
    iconTheme: base.iconTheme.copyWith(color: tokens.textTertiary, size: 16),
    // A Material tile or switch left inside a settings page (one-off rows) at least takes the S3 type, colours
    // and focus fill.
    focusColor: tokens.focus.fill,
    hoverColor: Colors.transparent,
    highlightColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      titleTextStyle: s(14, 20, tokens.textPrimary, FontWeight.w600),
      subtitleTextStyle: s(12, 16, tokens.textTertiary),
      iconColor: tokens.textTertiary,
      tileColor: Colors.transparent,
      selectedTileColor: tokens.currentFill,
      selectedColor: tokens.textPrimary,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? tokens.accentInk : tokens.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? tokens.accent : tokens.restFill,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? tokens.accent : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(tokens.accentInk),
      side: BorderSide(color: tokens.textTertiary, width: 1.5),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: NgObsidian.platinum,
      selectionHandleColor: NgObsidian.platinum,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: NgObsidian.platinum,
        foregroundColor: NgCapsule.ink,
        iconColor: NgCapsule.ink,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: NgObsidian.platinum,
        foregroundColor: NgCapsule.ink,
        iconColor: NgCapsule.ink,
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: NgObsidian.platinum)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: NgObsidian.platinum,
        side: const BorderSide(color: Color(0x33F5F7FA)),
      ),
    ),
    colorScheme: base.colorScheme.copyWith(
      primary: NgObsidian.platinum,
      onPrimary: NgCapsule.ink,
      onSurface: tokens.textPrimary,
      onSurfaceVariant: tokens.textTertiary,
      surface: Colors.transparent,
    ),
  );
}

/// The row's end from Keith's trailing widget: a chevron, a value, a swatch, a spinner or a switch.
Widget? _end(Widget? trailing, String? value) {
  if (trailing == null) return value == null ? null : NgRowEnd.value(value, chevron: false);
  if (trailing is AppIcon || trailing is Icon) {
    final icon = trailing is AppIcon ? trailing.icon : (trailing as Icon).icon;
    if (icon == Symbols.open_in_new_rounded || icon == Symbols.open_in_new) {
      return NgRowEnd.custom(const NgGlyph('ext', size: 16));
    }
    return value == null ? NgRowEnd.chevron() : NgRowEnd.value(value);
  }
  final text = _plain(trailing);
  if (text != null) return NgRowEnd.value(text, chevron: false);
  if (trailing is Switch) return NgRowEnd.toggle(trailing.value);
  if (trailing is Checkbox) return NgRowEnd.checkbox(trailing.value ?? false);
  if (trailing is CircularProgressIndicator) return NgRowEnd.spinner();
  if (trailing is Container) {
    final decoration = trailing.decoration;
    final color = decoration is BoxDecoration ? decoration.color : null;
    if (color != null) {
      return NgRowEnd.custom(
        Container(
          width: 28,
          height: 18,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: NgKit.swatchLine),
          ),
        ),
      );
    }
  }
  return NgRowEnd.custom(trailing);
}

/// The words of a title or caption widget, or null when it is something else.
String? _plain(Widget? w) => switch (w) {
  null => null,
  Text(:final data?) => data,
  Text(:final textSpan?) => textSpan.toPlainText(),
  RichText(:final text) => text.toPlainText(),
  SettingsHelpHint(:final text) => text,
  Padding(:final child) => _plain(child),
  Align(:final child) => _plain(child),
  Flexible(:final child) => _plain(child),
  _ => null,
};

// ---------------------------------------------------------------------------------------------------------------
// Advanced

/// What a board category keeps of Keith's settings that the board has no row for: the last row of the page, "Advanced".
WidgetBuilder? _advancedFor(NgSettingsCategory category, Map<TvSettingsPart, WidgetBuilder> parts) {
  WidgetBuilder? partsPage(List<TvSettingsPart> wanted) {
    final built = [for (final p in wanted) ?parts[p]];
    if (built.isEmpty) return null;
    return (context) =>
        NgSettingsPage(title: t.ng.s3.set.advanced, children: _grouped([for (final b in built) b(context)]));
  }

  return switch (category) {
    NgSettingsCategory.remote => partsPage([TvSettingsPart.controls]),
    NgSettingsCategory.downloads => partsPage([TvSettingsPart.downloads, TvSettingsPart.screenshots]),
    NgSettingsCategory.system => partsPage([
      TvSettingsPart.general,
      TvSettingsPart.mediaSessions,
      TvSettingsPart.supporter,
      TvSettingsPart.updates,
      TvSettingsPart.backup,
    ]),
    NgSettingsCategory.help => partsPage([TvSettingsPart.advanced]),
    NgSettingsCategory.services => (_) => const ServicesSettingsScreen(),
    NgSettingsCategory.parental => (_) => const ParentalControlsScreen(),
    _ => null,
  };
}

/// Hands the category's "Advanced" page to its [NgSettingsPage], which draws the row last.
class _AdvancedScope extends InheritedWidget {
  const _AdvancedScope({required this.page, required super.child});

  final WidgetBuilder page;

  @override
  bool updateShouldNotify(_AdvancedScope oldWidget) => false;
}

/// Marks a subtree whose page paints its own focus (a virtual cursor), so the pane does not ring it as a reading
/// page.
class NgDrawsOwnFocus extends StatelessWidget {
  const NgDrawsOwnFocus({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
