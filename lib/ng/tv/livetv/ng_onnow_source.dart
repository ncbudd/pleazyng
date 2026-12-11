import 'dart:async';

import '../../../providers/multi_server_provider.dart';
import '../../../screens/livetv/live_tv_server_iteration.dart';
import '../../../utils/app_logger.dart';
import '../../core/livetv/ng_livetv_model.dart';

/// [NgOnNowSource] over Keith's What's On loading: every Live TV server's hubs (Plex only, the hubs API is Plex's).
class AppNgOnNowSource extends NgOnNowSource {
  AppNgOnNowSource(this.multiServer);

  final MultiServerProvider multiServer;
  bool _loading = true;
  bool _disposed = false;
  List<NgOnNowHub> _hubs = const [];

  @override
  bool get loading => _loading;
  @override
  List<NgOnNowHub> get hubs => _hubs;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  Future<void> load() async {
    if (_disposed) return;
    if (_hubs.isEmpty) {
      _loading = true;
      notifyListeners();
    }
    try {
      final all = <NgOnNowHub>[];
      await forEachLiveTvServer(
        multiServer,
        resolveClient: multiServer.getPlexClientForServer,
        body: (client, info) async {
          for (final hub in await client.getLiveTvHubs()) {
            all.add(NgOnNowHub(key: '${info.serverId}\u0000${hub.hubKey}', title: hub.title, entries: hub.entries));
          }
        },
        onError: (client, info, e, s) => appLogger.e('Failed to load hubs from server ${info.serverId}', error: e),
      );
      if (_disposed) return;
      _hubs = all;
    } catch (e) {
      appLogger.e('Failed to load live TV hubs', error: e);
    }
    if (_disposed) return;
    _loading = false;
    notifyListeners();
  }
}
