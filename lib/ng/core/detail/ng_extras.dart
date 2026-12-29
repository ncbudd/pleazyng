import 'package:flutter/widgets.dart';

import '../../../extras/extras_playback.dart';
import '../../../extras/extras_screen.dart';
import '../../../extras/extras_session.dart';
import '../../../extras/extras_widgets.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';

/// A title's bonus extras (the library's own extras plus the curated ones, as the existing detail screen shows
/// them): the preview cards for a row and the full browser. Notifies as the list loads.
abstract interface class NgExtras implements Listenable {
  /// The preview cards, in display order (empty while loading or when there are none).
  List<MediaItem> get previews;

  /// Plays the extra behind [preview].
  void play(BuildContext context, MediaItem preview);

  /// Opens the full extras browser (search, filters, settings).
  void browse(BuildContext context);

  /// Gives the library extras the server listed (they feed the session).
  void setLibrary(MediaItem item, List<MediaItem> library);

  void dispose();
}

/// [NgExtras] on the app's curated extras session.
class AppExtras extends ChangeNotifier implements NgExtras {
  AppExtras._(this._session, this._subjectItem) {
    _session.addListener(notifyListeners);
  }

  /// Null when the title cannot have extras (not a movie or show, or offline).
  static AppExtras? create(BuildContext context, MediaItem item) {
    if (item.kind != MediaKind.movie && item.kind != MediaKind.show) return null;
    final subject = extrasSubjectForMedia(
      item,
      restricted: extrasRestricted(context),
      language: LocaleSettings.currentLocale.languageCode,
      region: WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? 'US',
    );
    late AppExtras self;
    final session = createExtrasSession(context, subject, isCurrent: () => !self._disposed);
    self = AppExtras._(session, item);
    return self;
  }

  final ExtrasSession _session;
  final MediaItem _subjectItem;
  bool _disposed = false;

  @override
  List<MediaItem> get previews => [for (final e in _session.preview) extraDisplayItem(e, session: _session)];

  @override
  void setLibrary(MediaItem item, List<MediaItem> library) {
    if (_disposed) return;
    _session.library = [
      for (final x in library)
        x.copyWith(serverId: _subjectItem.serverId ?? x.serverId, serverName: _subjectItem.serverName ?? x.serverName),
    ];
    _session.subject = extrasSubjectForMedia(
      item,
      restricted: _session.subject.restricted,
      language: _session.subject.language,
      region: _session.subject.region,
    );
    _session.refresh();
  }

  @override
  void play(BuildContext context, MediaItem preview) {
    final entry = _session.entries.where((e) => 'extra:${e.id}' == preview.id).firstOrNull;
    if (entry != null) playExtra(context, _session, entry);
  }

  @override
  void browse(BuildContext context) {
    if (_session.active) openExtras(context, _session);
  }

  @override
  void dispose() {
    _disposed = true;
    _session.removeListener(notifyListeners);
    _session.dispose();
    super.dispose();
  }
}
