import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../utils/app_logger.dart';

/// Tracks app-owned subtitle files for as long as a native player may read them.
///
/// Only paths inside the app's known subtitle staging directories are accepted.
/// Files are removed after the owning player has torn down. Successfully
/// imported tracks remain reselectable, so successive imports are retained.
final class PlayerTemporarySubtitleFiles {
  PlayerTemporarySubtitleFiles({Future<Directory> Function()? temporaryDirectory})
    : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  final Future<Directory> Function() _temporaryDirectory;
  final Set<String> _paths = <String>{};
  Future<void>? _serial;
  int _pendingOperations = 0;
  bool _disposed = false;

  @visibleForTesting
  Set<String> get retainedPaths => Set.unmodifiable(_paths);

  Future<void> retain(Iterable<String> paths) {
    final requested = paths.toSet();
    return _enqueue(() async {
      final next = await _managedPaths(requested);
      if (_disposed) {
        await _delete(next);
      } else {
        _paths.addAll(next);
      }
    });
  }

  /// Deletes app-owned paths that were never transferred to the player.
  Future<void> deleteUnretained(Iterable<String> paths) {
    final requested = paths.toSet();
    return _enqueue(() async {
      final retained = _paths;
      final managed = await _managedPaths(requested);
      await _delete(managed.where((path) => !retained.contains(path)));
    });
  }

  Future<void> dispose() {
    if (_disposed) return _serial ?? Future<void>.value();
    if (_paths.isEmpty && _pendingOperations == 0) {
      _disposed = true;
      return Future<void>.value();
    }
    return _enqueue(() async {
      _disposed = true;
      final previous = Set<String>.of(_paths);
      _paths.clear();
      await _delete(previous);
    });
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    _pendingOperations++;
    final previous = _serial;
    final result = previous == null ? Future<void>.sync(operation) : previous.then((_) => operation());
    late final Future<void> tail;
    tail = result
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stackTrace) {
            appLogger.w('Could not update temporary subtitle files', error: error, stackTrace: stackTrace);
          },
        )
        .whenComplete(() {
          _pendingOperations--;
          if (identical(_serial, tail)) _serial = null;
        });
    _serial = tail;
    return result;
  }

  Future<Set<String>> _managedPaths(Iterable<String> paths) async {
    final requested = paths.toSet();
    if (requested.isEmpty) return const <String>{};
    final temporary = await _temporaryDirectory();
    final roots = <String>[
      p.join(temporary.path, 'plezyng_incoming_subtitles', 'imported'),
      p.join(temporary.path, 'plezyng_subtitle_imports'),
      p.join(temporary.path, 'plezyng_subtitle_drop'),
    ].map(p.normalize).toList(growable: false);
    return {
      for (final path in requested)
        if (roots.any((root) => p.isWithin(root, p.normalize(p.absolute(path))))) p.normalize(p.absolute(path)),
    };
  }

  Future<void> _delete(Iterable<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (error, stackTrace) {
        appLogger.w('Could not remove a temporary subtitle file', error: error, stackTrace: stackTrace);
      }
    }
  }
}
