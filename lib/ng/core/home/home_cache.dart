import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../media/media_item.dart';
import 'home_row.dart';

/// Persistence interface for serialized Home snapshots keyed by profile.
abstract interface class HomeCacheStore {
  Future<String?> read(String profileKey);
  Future<void> write(String profileKey, String data);
}

/// In-memory [HomeCacheStore] backed by a map.
class MemoryHomeCacheStore implements HomeCacheStore {
  final Map<String, String> _entries = {};

  @override
  Future<String?> read(String profileKey) => Future.value(_entries[profileKey]);

  @override
  Future<void> write(String profileKey, String data) {
    _entries[profileKey] = data;
    return Future<void>.value();
  }
}

/// File-backed [HomeCacheStore] storing snapshots under `<dir>/ng_home/<sanitized profileKey>.json`.
class FileHomeCacheStore implements HomeCacheStore {
  static final RegExp _unsafeKeyChars = RegExp(r'[^a-zA-Z0-9_-]');
  static int _tempCounter = 0;

  final Future<Directory> Function() directory;

  const FileHomeCacheStore({this.directory = getApplicationSupportDirectory});

  @override
  Future<String?> read(String profileKey) async {
    try {
      final file = await _fileFor(profileKey);
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String profileKey, String data) async {
    File? temp;
    try {
      final target = await _fileFor(profileKey);
      await target.parent.create(recursive: true);
      temp = File('${target.path}.${_tempCounter++}.tmp');
      await temp.writeAsString(data, flush: true);
      await temp.rename(target.path);
    } catch (_) {
      try {
        if (temp != null && await temp.exists()) {
          await temp.delete();
        }
      } catch (_) {}
    }
  }

  Future<File> _fileFor(String profileKey) async {
    final root = await directory();
    final safeKey = _sanitizeProfileKey(profileKey);
    return File(p.join(root.path, 'ng_home', '$safeKey.json'));
  }

  static String _sanitizeProfileKey(String profileKey) {
    final sanitized = profileKey.replaceAll(_unsafeKeyChars, '_');
    return sanitized.isEmpty ? '_' : sanitized;
  }
}

/// Versioned snapshot of the TV Home screen state for fast startup caching.
@immutable
class HomeSnapshot {
  static const int currentVersion = 2; // Older snapshots can contain unrelated Keep watching cards.

  final DateTime savedAt;
  final List<MediaItem> spotlight;
  final List<HomeRow> rows;

  const HomeSnapshot({required this.savedAt, required this.spotlight, required this.rows});

  /// Encodes this snapshot to a versioned JSON string with raw payloads stripped from items.
  String encode() => jsonEncode({
    'version': currentVersion,
    'savedAt': savedAt.toIso8601String(),
    'spotlight': [for (final item in spotlight) item.copyWith(raw: null).toJson()],
    'rows': [for (final row in rows) row.toJson()],
  });

  /// Decodes [data] into a [HomeSnapshot], returning `null` if null, malformed, or version-mismatched.
  static HomeSnapshot? tryDecode(String? data) {
    if (data == null || data.isEmpty) return null;
    try {
      final decoded = jsonDecode(data);
      if (decoded is! Map) return null;
      final version = decoded['version'];
      if (version is! int || version != currentVersion) return null;

      final savedAtRaw = decoded['savedAt'];
      if (savedAtRaw is! String) return null;
      final savedAt = DateTime.tryParse(savedAtRaw);
      if (savedAt == null) return null;

      final rawSpotlight = decoded['spotlight'];
      final rawRows = decoded['rows'];
      if (rawSpotlight is! List || rawRows is! List) return null;

      final spotlight = <MediaItem>[];
      for (final entry in rawSpotlight) {
        if (entry is! Map) return null;
        spotlight.add(MediaItem.fromJson(Map<String, dynamic>.from(entry)));
      }

      final rows = <HomeRow>[];
      for (final entry in rawRows) {
        if (entry is! Map) return null;
        rows.add(HomeRow.fromJson(Map<String, Object?>.from(entry)));
      }

      return HomeSnapshot(savedAt: savedAt, spotlight: spotlight, rows: rows);
    } catch (_) {
      return null;
    }
  }
}
