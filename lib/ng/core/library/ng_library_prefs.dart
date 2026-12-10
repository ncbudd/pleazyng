import 'package:flutter/foundation.dart';

import '../../../media/media_library.dart';
import '../../../services/settings_service.dart';
import '../titles/library_roles.dart';

/// The viewer's library choices for the NG UI (R2; they move to Settings > Libraries in R6):
/// - merge copies: Movies, Movies4k and Movies3D show as one "Movies" (default on);
/// - libraries taken out of merging (they show on their own);
/// - share watched state: marking or finishing one copy marks the title, and resume follows the last copy played
///   (default on).
class NgLibraryPrefs extends ChangeNotifier {
  NgLibraryPrefs({this._settings}) {
    final s = _settings;
    if (s != null) {
      _merge = s.read(mergePref);
      _excluded = s.read(excludedPref).toSet();
      _shareWatched = s.read(sharePref);
    }
  }

  static const mergePref = BoolPref('ng_merge_libraries', defaultValue: true);
  static const excludedPref = StringListPref('ng_merge_excluded');
  static const sharePref = BoolPref('ng_share_watch_state', defaultValue: true);

  final SettingsService? _settings;
  bool _merge = true;
  Set<String> _excluded = {};
  bool _shareWatched = true;

  bool get mergeCopies => _merge;
  Set<String> get excluded => Set.unmodifiable(_excluded);
  bool get shareWatched => _shareWatched;

  set mergeCopies(bool value) {
    if (value == _merge) return;
    _merge = value;
    _settings?.write(mergePref, value);
    notifyListeners();
  }

  set shareWatched(bool value) {
    if (value == _shareWatched) return;
    _shareWatched = value;
    _settings?.write(sharePref, value);
    notifyListeners();
  }

  /// Takes [libraryGlobalKey] out of merging, or puts it back.
  void setExcluded(String libraryGlobalKey, bool excluded) {
    final changed = excluded ? _excluded.add(libraryGlobalKey) : _excluded.remove(libraryGlobalKey);
    if (!changed) return;
    _settings?.write(excludedPref, _excluded.toList()..sort());
    notifyListeners();
  }

  /// The merged groups of [libraries] under these choices (none when merging is off).
  List<NgLibraryGroup> groupsFor(List<MediaLibrary> libraries) =>
      _merge ? buildLibraryGroups(libraries, disabled: _excluded) : const [];
}
