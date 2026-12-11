import 'package:flutter/widgets.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_library.dart';
import '../../../media/ids.dart';
import '../../../screens/libraries/library_browse_grouping.dart';
import '../../../services/settings_service.dart';
import '../../../services/storage_service.dart';
import '../../../utils/provider_extensions.dart';
import '../kit/ng_dialogs.dart';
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

class _NgLibraryViewPanelState extends State<NgLibraryViewPanel> {
  NgLibraryViewOptions get _o => widget.options;

  List<String> get _groupings => [
    for (final g in _o.groupings)
      if (g != 'folders' || widget.allowFolders) g,
  ];

  Future<void> _group() async {
    final chosen = await showNgChoiceDialog<String>(
      context,
      title: t.ng.b11.library.groupBy,
      options: [for (final id in _groupings) (id, ngGroupingLabel(id))],
      current: _o.grouping,
    );
    if (chosen == null || !mounted) return;
    await _o.setGrouping(chosen);
    if (!mounted) return;
    setState(() {});
    widget.onChanged();
  }

  Future<void> _mode() async {
    final chosen = await showNgChoiceDialog<ViewMode>(
      context,
      title: t.ng.b11.library.viewMode,
      options: [(ViewMode.grid, t.settings.gridView), (ViewMode.list, t.settings.listView)],
      current: _o.viewMode,
    );
    if (chosen == null || !mounted) return;
    _o.setViewMode(chosen);
    setState(() {});
    widget.onChanged();
  }

  Future<void> _size() async {
    final chosen = await showNgChoiceDialog<int>(
      context,
      title: t.ng.b11.library.cardSize,
      options: [for (var d = LibraryDensity.min; d <= LibraryDensity.max; d++) (d, ngDensityLabel(d))],
      current: _o.density,
    );
    if (chosen == null || !mounted) return;
    _o.setDensity(chosen);
    setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return NgSheetFrame(
      title: t.ng.b11.library.view,
      hints: ngBackCloses(),
      child: NgSheetList(
        children: [
          if (_groupings.length > 1)
            NgRow(
              key: const ValueKey('ng-view-group'),
              label: t.ng.b11.library.groupBy,
              icon: 'grid',
              autofocus: true,
              end: NgRowEnd.value(ngGroupingLabel(_o.grouping)),
              onPressed: _group,
            ),
          NgRow(
            key: const ValueKey('ng-view-mode'),
            label: t.ng.b11.library.viewMode,
            icon: 'list',
            autofocus: _groupings.length <= 1,
            end: NgRowEnd.value(_o.viewMode == ViewMode.list ? t.settings.listView : t.settings.gridView),
            onPressed: _mode,
          ),
          NgRow(
            key: const ValueKey('ng-view-size'),
            label: t.ng.b11.library.cardSize,
            icon: 'grid',
            end: NgRowEnd.value(ngDensityLabel(_o.density)),
            onPressed: _size,
          ),
        ],
      ),
    );
  }
}
