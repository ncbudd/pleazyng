import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'romm_models.dart';

/// Keep the loopback origin of each WebRTC room isolated across profiles.
class RommRoomOrigins {
  RommRoomOrigins(this.profileId, this.check);
  final String profileId;
  final void Function() check;
  final browserPorts = <String, int>{};
  String _key(String value) => sha256.convert(utf8.encode(value)).toString();

  /// Reserve origins across all profiles, including retired connections, so a
  /// newly assigned loopback port cannot inherit another account's IndexedDB.
  static Future<void> _originWrites = Future.value();
  Future<bool> rememberBrowserPort(String connection, int port) async {
    final result = Completer<bool>();
    _originWrites = _originWrites.catchError((_) {}).then((_) async {
      RandomAccessFile? lock;
      try {
        check();
        final support = await getApplicationSupportDirectory();
        final root = await Directory('${support.path}/romm').create(recursive: true);
        final registry = File('${root.path}/browser-origins.json');
        // Lock a stable inode; replacing the registry is atomic and must not
        // replace the file whose cross-process lock serializes its writers.
        lock = await File('${registry.path}.lock').open(mode: FileMode.append);
        await lock.lock(FileLock.exclusive);
        final exists = await registry.exists();
        final size = exists ? await registry.length() : 0;
        if (size > 1024 * 1024) {
          throw const RommFailure('romm.invalidResponse');
        }
        if (exists && size == 0) {
          throw const RommFailure('romm.invalidResponse');
        }
        final decoded = exists ? jsonDecode(await registry.readAsString()) : <String, dynamic>{};
        if (decoded is! Map) {
          throw const RommFailure('romm.invalidResponse');
        }
        final all = rommMap(decoded);
        final reservations = <String, List<int>>{};
        for (final entry in all.entries) {
          final values = entry.value is int ? [entry.value] : entry.value;
          if (values is! List || values.any((p) => p is! int || p < 1024 || p > 65535)) {
            throw const RommFailure('romm.invalidResponse');
          }
          reservations[entry.key] = values.cast<int>();
        }
        final owner = _key('$profileId:$connection');
        if (reservations.entries.any((e) => e.key != owner && e.value.contains(port))) {
          result.complete(false);
          return;
        }
        final ports = reservations.putIfAbsent(owner, () => []);
        if (!ports.contains(port)) {
          ports.add(port);
        }
        final bytes = utf8.encode(jsonEncode(reservations));
        if (bytes.length > 1024 * 1024) {
          throw const RommFailure('romm.responseTooLarge');
        }
        final next = File('${registry.path}.next');
        await next.writeAsBytes(bytes, flush: true);
        await next.rename(registry.path);
        browserPorts[connection] = port;
        check();
        result.complete(true);
      } catch (error, stack) {
        result.completeError(error, stack);
      } finally {
        if (lock != null) {
          try {
            await lock.unlock();
          } catch (_) {
            /* best-effort: Closing also releases the lock. */
          }
          try {
            await lock.close();
          } catch (_) {
            /* best-effort: Preserve the registry result. */
          }
        }
      }
    });
    return result.future;
  }
}
