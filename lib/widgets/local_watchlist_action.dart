import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../profiles/active_profile_provider.dart';
import '../services/local_watchlist.dart';
import '../services/settings_service.dart';
import '../utils/snackbar_helper.dart';

LocalWatchlist? localWatchlistOf(BuildContext context, {bool listen = false}) {
  final profile = Provider.of<ActiveProfileProvider?>(context, listen: listen);
  final id = profile?.activeId;
  final settings = SettingsService.instanceOrNull;
  if (id == null || id.isEmpty || settings == null || profile!.isBinding) return null;
  return LocalWatchlist(id, settings);
}

String localWatchlistLabel(bool saved) =>
    '${saved ? t.explore.removeFromWatchlist : t.explore.addToWatchlist} · ${t.discover.findNext.localOnly}';

Future<bool> changeLocalWatchlist(
  BuildContext context,
  LocalWatchlist list,
  MediaItem item, {
  required bool saved,
}) async {
  bool current() => context.mounted && localWatchlistOf(context)?.profileId == list.profileId;
  try {
    final changed = await list.setSaved(item, saved: saved, current: current);
    if (changed && context.mounted && localWatchlistOf(context)?.profileId == list.profileId) {
      showAppSnackBar(
        context,
        '${saved ? t.explore.addedToWatchlist : t.explore.removedFromWatchlist} · ${t.discover.findNext.localOnly}',
      );
    }
    return changed;
  } catch (_) {
    if (context.mounted && localWatchlistOf(context)?.profileId == list.profileId) {
      showErrorSnackBar(context, t.explore.watchlistUpdateFailed);
    }
    return false;
  }
}

/// Listens only while the title is mounted. A press affects this profile's
/// device list alone, even if the connected tracker changes during the write.
class LocalWatchlistAction extends StatelessWidget {
  const LocalWatchlistAction({super.key, required this.item, required this.builder});
  final MediaItem item;
  final Widget Function(bool saved, VoidCallback toggle) builder;

  @override
  Widget build(BuildContext context) {
    final list = localWatchlistOf(context, listen: true);
    final key = LocalWatchlist.keyOf(item);
    if (list == null || key == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: list.entries,
      builder: (context, items, _) {
        final saved = items.containsKey(key);
        return Semantics(
          toggled: saved,
          label: localWatchlistLabel(saved),
          child: builder(saved, () => changeLocalWatchlist(context, list, item, saved: !saved)),
        );
      },
    );
  }
}
