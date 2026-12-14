import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../focus/back_press.dart';
import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_library.dart';
import '../../../media/ids.dart';
import '../../../screens/libraries/library_browse_grouping.dart';
import '../../../services/settings_service.dart';
import '../../../services/storage_service.dart';
import '../../../utils/provider_extensions.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// His library view choices: how a library is grouped (his Group by), grid or list, and the card size. They are
/// the same stored settings his library screen reads, so both screens agree.
abstract interface class NgLibraryViewOptions {
  /// The groupings this library offers (ids as in his `library_browse_grouping.dart`).
  List<String> get groupings;
  String get grouping;
  String get defaultGrouping;
  ViewMode get viewMode;
  int get density;
  Future<void> setGrouping(String grouping);
  void setViewMode(ViewMode mode);
  void setDensity(int density);
}

String ngGroupingLabel(String id) => switch (id) {
  browseGroupingMovies => t.libraries.groupings.movies,
  browseGroupingShows => t.libraries.groupings.shows,
  browseGroupingSeasons => t.libraries.groupings.seasons,
  browseGroupingEpisodes => t.libraries.groupings.episodes,
  browseGroupingArtists => t.libraries.groupings.artists,
  browseGroupingAlbums => t.libraries.groupings.albums,
  browseGroupingTracks => t.libraries.groupings.tracks,
  browseGroupingFolders => t.libraries.groupings.folders,
  _ => t.libraries.groupings.all,
};

String ngDensityLabel(int density) => switch (density) {
  1 => t.ng.b11.library.sizeXs,
  2 => t.ng.b11.library.sizeS,
  4 => t.ng.b11.library.sizeL,
  5 => t.ng.b11.library.sizeXl,
  _ => t.ng.b11.library.sizeM,
};

/// [NgLibraryViewOptions] on his stored settings for one library.
class AppLibraryViewOptions implements NgLibraryViewOptions {
  AppLibraryViewOptions._(this._library, this._folders, this._storage, this._settings);

  static Future<AppLibraryViewOptions?> of(BuildContext context, MediaLibrary library) async {
    final storage = await StorageService.getInstance();
    if (!context.mounted) return null;
    var folders = false;
    if (!library.isShared) {
      final serverId = serverIdOrNull(library.serverId);
      if (serverId != null) {
        try {
          folders = context.tryGetMediaClientForServer(serverId)?.capabilities.folderGrouping ?? false;
        } catch (_) {
          folders = false;
        }
      }
    }
    return AppLibraryViewOptions._(library, folders, storage, SettingsService.instanceOrNull);
  }

  final MediaLibrary _library;
  final bool _folders;
  final StorageService _storage;
  final SettingsService? _settings;

  @override
  List<String> get groupings => libraryBrowseGroupingOptions(_library, canGroupByFolders: _folders);

  @override
  String get defaultGrouping => defaultLibraryBrowseGrouping(_library, canGroupByFolders: _folders);

  @override
  String get grouping => normalizeLibraryBrowseGrouping(
    _library,
    _storage.getLibraryGrouping(_library.globalKey),
    canGroupByFolders: _folders,
  );

  @override
  ViewMode get viewMode => _settings?.read(SettingsService.viewMode) ?? ViewMode.grid;

  @override
  int get density => _settings?.read(SettingsService.libraryDensity) ?? LibraryDensity.defaultValue;

  @override
  Future<void> setGrouping(String grouping) => _storage.saveLibraryGrouping(_library.globalKey, grouping);

  @override
  void setViewMode(ViewMode mode) => _settings?.write(SettingsService.viewMode, mode);

  @override
  void setDensity(int density) => _settings?.write(SettingsService.libraryDensity, density);
}

/// The grid scale of a card size step (his Library density 1 to 5): 3 is the board's size.
double ngScaleOfDensity(int density) => switch (density.clamp(LibraryDensity.min, LibraryDensity.max)) {
  1 => 0.82,
  2 => 0.91,
  4 => 1.1,
  5 => 1.2,
  _ => 1.0,
};

/// The View panel: Group by, View mode, Card size, all drawn by the NG grid itself ([onChanged] runs after each
/// choice, with the choice already stored in his settings).
Future<void> showNgLibraryViewPanel(
  BuildContext context, {
  required NgLibraryViewOptions options,
  required VoidCallback onChanged,
  bool allowFolders = true,
}) => showNgOverlay<void>(
  context,
  name: 'ng-library-view',
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  builder: (_) => NgLibraryViewPanel(options: options, onChanged: onChanged, allowFolders: allowFolders),
);

class NgLibraryViewPanel extends StatefulWidget {
  const NgLibraryViewPanel({super.key, required this.options, required this.onChanged, this.allowFolders = true});

  final NgLibraryViewOptions options;
  final VoidCallback onChanged;
  final bool allowFolders;

  @override
  State<NgLibraryViewPanel> createState() => _NgLibraryViewPanelState();
}

enum _ViewPage { menu, group, mode, size }

class _NgLibraryViewPanelState extends State<NgLibraryViewPanel> {
  NgLibraryViewOptions get _o => widget.options;
  _ViewPage _page = _ViewPage.menu;
  _ViewPage _from = _ViewPage.menu; // the row a page was opened from; focus returns to it
  final BackPressGate _backGate = BackPressGate();

  List<String> get _groupings => [
    for (final g in _o.groupings)
      if (g != 'folders' || widget.allowFolders) g,
  ];

  void _go(_ViewPage page) => setState(() {
    if (page != _ViewPage.menu) _from = page;
    _page = page;
  });

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!event.logicalKey.isBackKey || _page == _ViewPage.menu) return KeyEventResult.ignored;
    return _backGate.handle(event, () => _go(_ViewPage.menu));
  }

  /// The system's Back: a pick page returns to the View rows, the rows close the panel.
  void _systemBack() {
    if (_page == _ViewPage.menu) {
      unawaited(Navigator.maybePop(context));
    } else {
      _go(_ViewPage.menu);
    }
  }

  Future<void> _pickGroup(String id) async {
    await _o.setGrouping(id);
    if (!mounted) return;
    _go(_ViewPage.menu);
    widget.onChanged();
  }

  void _pickMode(ViewMode mode) {
    _o.setViewMode(mode);
    _go(_ViewPage.menu);
    widget.onChanged();
  }

  void _pickSize(int density) {
    _o.setDensity(density);
    _go(_ViewPage.menu);
    widget.onChanged();
  }

  List<Widget> _menu() => [
    if (_groupings.length > 1)
      NgRow(
        key: const ValueKey('ng-view-group'),
        label: t.ng.b11.library.groupBy,
        icon: 'grid',
        autofocus: _from == _ViewPage.menu || _from == _ViewPage.group,
        end: NgRowEnd.value(ngGroupingLabel(_o.grouping)),
        onPressed: () => _go(_ViewPage.group),
      ),
    NgRow(
      key: const ValueKey('ng-view-mode'),
      label: t.ng.b11.library.viewMode,
      icon: 'list',
      autofocus: _from == _ViewPage.mode || (_groupings.length <= 1 && _from == _ViewPage.menu),
      end: NgRowEnd.value(_o.viewMode == ViewMode.list ? t.settings.listView : t.settings.gridView),
      onPressed: () => _go(_ViewPage.mode),
    ),
    NgRow(
      key: const ValueKey('ng-view-size'),
      label: t.ng.b11.library.cardSize,
      icon: 'grid',
      autofocus: _from == _ViewPage.size,
      end: NgRowEnd.value(ngDensityLabel(_o.density)),
      onPressed: () => _go(_ViewPage.size),
    ),
  ];

  List<Widget> _choices<T>(List<(T, String)> options, T current, void Function(T) pick) => [
    for (final (value, label) in options)
      NgChoiceRow(
        key: ValueKey('ng-view-choice-$label'),
        label: label,
        small: true,
        chosen: value == current,
        autofocus: value == current,
        onPressed: () => pick(value),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final l = t.ng.b11.library;
    final (title, rows) = switch (_page) {
      _ViewPage.menu => (l.view, _menu()),
      _ViewPage.group => (
        l.groupBy,
        _choices<String>([for (final id in _groupings) (id, ngGroupingLabel(id))], _o.grouping, _pickGroup),
      ),
      _ViewPage.mode => (
        l.viewMode,
        _choices<ViewMode>(
          [(ViewMode.grid, t.settings.gridView), (ViewMode.list, t.settings.listView)],
          _o.viewMode,
          _pickMode,
        ),
      ),
      _ViewPage.size => (
        l.cardSize,
        _choices<int>(
          [for (var d = LibraryDensity.min; d <= LibraryDensity.max; d++) (d, ngDensityLabel(d))],
          _o.density,
          _pickSize,
        ),
      ),
    };
    return SystemBackHandler(
      onBack: _systemBack,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        child: NgSheetFrame(
          key: ValueKey('ng-view-$_page'),
          title: title,
          hints: _page == _ViewPage.menu ? ngBackCloses() : [(t.ng.s3.kit.keyBack, l.backToView)],
          child: NgSheetList(children: rows),
        ),
      ),
    );
  }
}
