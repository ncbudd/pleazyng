import 'package:flutter/foundation.dart';

import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';

/// Role of a library within a merged title group.
enum NgLibraryRole { standard, uhd, stereo3d }

final RegExp _uhdTokenPattern = RegExp(
  r'(?:(?<![a-z0-9])|(?<=[a-z]))(?:4k|uhd|2160p?)(?![a-z0-9])',
  caseSensitive: false,
);

final RegExp _stereo3dTokenPattern = RegExp(
  r'(?:(?<![a-z0-9])|(?<=[a-z]))(?:3d|sbs)(?![a-z0-9])',
  caseSensitive: false,
);

final RegExp _anyRoleTokenPattern = RegExp(
  r'(?:(?<![a-z0-9])|(?<=[a-z]))(?:4k|uhd|2160p?|3d|sbs)(?![a-z0-9])',
  caseSensitive: false,
);

final RegExp _emptyBracketsPattern = RegExp(r'\([\s\-–—/_:|.,&]*\)|\[[\s\-–—/_:|.,&]*\]');
final RegExp _edgeSeparatorsPattern = RegExp(r'^[\s\-–—/_:|.]+|[\s\-–—/_:|.]+$');
final RegExp _whitespacePattern = RegExp(r'\s+');

/// Detects a library's [NgLibraryRole] from its [title].
///
/// `4k` / `uhd` / `2160` tokens yield [NgLibraryRole.uhd]; `3d` / `sbs` tokens
/// yield [NgLibraryRole.stereo3d]; everything else yields [NgLibraryRole.standard].
NgLibraryRole detectLibraryRole(String title) {
  if (_uhdTokenPattern.hasMatch(title)) return NgLibraryRole.uhd;
  if (_stereo3dTokenPattern.hasMatch(title)) return NgLibraryRole.stereo3d;
  return NgLibraryRole.standard;
}

/// Returns [title] with any role token and surrounding separators removed,
/// lower-cased and trimmed.
String libraryStem(String title) {
  var stem = title.replaceAll(_anyRoleTokenPattern, ' ');
  stem = stem.replaceAll(_emptyBracketsPattern, ' ');
  stem = stem.replaceAll(_edgeSeparatorsPattern, '');
  stem = stem.replaceAll(_whitespacePattern, ' ').trim().toLowerCase();
  return stem;
}

/// A group of compatible movie or show libraries on one server that merge into a
/// single browsing entry.
@immutable
class NgLibraryGroup {
  NgLibraryGroup({
    required this.kind,
    required this.serverId,
    required this.stem,
    required List<MediaLibrary> members,
    String? key,
  }) : assert(members.isNotEmpty),
       members = List.unmodifiable(members),
       key = key ?? 'ng-group:$serverId:${kind.name}:$stem';

  final String key;
  final MediaKind kind;
  final String serverId;
  final String stem;
  final List<MediaLibrary> members;

  MediaLibrary get primary {
    for (final member in members) {
      if (roleOf(member) == NgLibraryRole.standard) return member;
    }
    return members.first;
  }

  String get title => primary.title;

  NgLibraryRole roleOf(MediaLibrary library) => detectLibraryRole(library.title);

  bool contains(String libraryGlobalKey) => members.any((m) => m.globalKey == libraryGlobalKey);
}

/// Groups movie and show libraries sharing server, kind, and stem when at least
/// two members remain and at most one has [NgLibraryRole.standard].
List<NgLibraryGroup> buildLibraryGroups(List<MediaLibrary> libraries, {Set<String> disabled = const {}}) {
  final buckets = <({String serverId, MediaKind kind, String stem}), List<MediaLibrary>>{};

  for (final library in libraries) {
    if (library.kind != MediaKind.movie && library.kind != MediaKind.show) continue;
    if (disabled.contains(library.globalKey)) continue;
    final key = (serverId: library.serverId ?? '', kind: library.kind, stem: libraryStem(library.title));
    (buckets[key] ??= []).add(library);
  }

  final groups = <NgLibraryGroup>[];
  for (final entry in buckets.entries) {
    final members = entry.value;
    if (members.length < 2) continue;
    final standardCount = members.where((m) => detectLibraryRole(m.title) == NgLibraryRole.standard).length;
    if (standardCount > 1) continue;
    groups.add(
      NgLibraryGroup(kind: entry.key.kind, serverId: entry.key.serverId, stem: entry.key.stem, members: members),
    );
  }
  return groups;
}

/// Entry shown on the library rail: either a standalone [NgSingleLibrary] or a
/// merged [NgMergedLibrary].
sealed class NgRailLibrary {
  const NgRailLibrary();

  String get key;
  String get title;
  MediaKind get kind;
}

final class NgSingleLibrary extends NgRailLibrary {
  const NgSingleLibrary(this.library);

  final MediaLibrary library;

  @override
  String get key => library.globalKey;

  @override
  String get title => library.title;

  @override
  MediaKind get kind => library.kind;

  @override
  bool operator ==(Object other) => other is NgSingleLibrary && other.library == library;

  @override
  int get hashCode => library.hashCode;
}

final class NgMergedLibrary extends NgRailLibrary {
  const NgMergedLibrary(this.group);

  final NgLibraryGroup group;

  @override
  String get key => group.key;

  @override
  String get title => group.title;

  @override
  MediaKind get kind => group.kind;

  @override
  bool operator ==(Object other) => other is NgMergedLibrary && other.group == group;

  @override
  int get hashCode => group.hashCode;
}

// ignore: unused-code
/// Collapses [libraries] into rail order, replacing each group's members at the
/// position of its first member while leaving ungrouped libraries unchanged.
List<NgRailLibrary> collapseLibraryGroups(List<MediaLibrary> libraries, List<NgLibraryGroup> groups) {
  final emittedGroupKeys = <String>{};
  final entries = <NgRailLibrary>[];

  for (final library in libraries) {
    final group = groupContaining(groups, library.globalKey);
    if (group == null) {
      entries.add(NgSingleLibrary(library));
    } else if (emittedGroupKeys.add(group.key)) {
      entries.add(NgMergedLibrary(group));
    }
  }
  return entries;
}

/// Returns the group in [groups] containing [libraryGlobalKey], or null.
NgLibraryGroup? groupContaining(List<NgLibraryGroup> groups, String libraryGlobalKey) {
  for (final group in groups) {
    if (group.contains(libraryGlobalKey)) return group;
  }
  return null;
}
