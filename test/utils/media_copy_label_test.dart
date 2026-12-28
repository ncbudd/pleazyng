import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/utils/media_copy_label.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';

class _Server extends Fake implements MediaServerClient {
  _Server(this.serverId, this.serverName);

  @override
  final ServerId serverId;
  @override
  final String serverName;
  @override
  void close() {}
}

void main() {
  testWidgets('server lookup uses the exact owner, including offline registrations', (tester) async {
    final home = _Server(ServerId('s1'), 'Home');
    final garage = _Server(ServerId('s2'), 'Garage');
    final servers = testMultiServer(clients: [home, garage], offline: [garage]);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: servers.provider, child: const SizedBox()));
    final context = tester.element(find.byType(SizedBox));
    final copy = testMediaItem(id: '42', serverId: 's2', libraryTitle: 'Movies', serverName: ' ');
    expect(copyLocation(context, copy), 'Garage · Movies');
    expect(copyLocation(context, copy.copyWith(serverId: 's1')), 'Home · Movies');
    expect(copyLocation(context, copy.copyWith(serverName: ' Archive ', libraryTitle: ' Archive ')), 'Archive');
    expect(copyLocation(context, copy.copyWith(serverId: 'absent')), '${t.downloads.syncRuleUnknownServer} · Movies');
  });
}
