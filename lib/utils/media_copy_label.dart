import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../media/ids.dart';
import '../media/media_item.dart';
import '../providers/multi_server_provider.dart';

/// The owner of this copy, even when a list or cached item omitted its name.
/// Never fall through to another online server or display an opaque machine ID.
String? copyServerName(BuildContext context, MediaItem item) {
  final name = item.serverName?.trim();
  if (name != null && name.isNotEmpty) return name;
  final id = serverIdOrNull(item.serverId);
  if (id == null) return null;
  final registered = context.read<MultiServerProvider?>()?.serverManager.serverDisplayName(id).trim();
  return registered == null || registered.isEmpty || registered == id ? null : registered;
}

/// Server first, so a long library or codec description cannot hide the owner.
String copyLocation(BuildContext context, MediaItem item) {
  final server = copyServerName(context, item);
  final library = item.libraryTitle?.trim();
  return [
    server ?? t.downloads.syncRuleUnknownServer,
    if (library != null && library.isNotEmpty && library != server) library,
  ].join(' · ');
}
