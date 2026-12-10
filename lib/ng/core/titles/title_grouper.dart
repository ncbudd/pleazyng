import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import 'library_roles.dart';
import 'title_group.dart';
import 'title_identity.dart';

/// Input item annotated with an explicit source library key and role for cases
/// where [MediaItem.libraryGlobalKey] may be absent (e.g. progressive index
/// merges over test fixtures).
typedef TitleSourceEntry = ({MediaItem item, String? libraryKey, NgLibraryRole role});

/// Groups [items] from multiple libraries into [TitleGroup]s.
///
/// Two items join when they share a [titleIdentityKeys] key and have the same
/// [MediaKind], unless unioning their groups would place two items from the
/// same library together (same-library quarantine, resolved first-come). Items
/// without identity keys remain singletons. Output preserves the order of each
/// group's first item in [items].
List<TitleGroup> groupTitles(List<MediaItem> items, {Map<String, NgLibraryRole> roles = const {}}) {
  final entries = [
    for (final item in items)
      (
        item: item,
        libraryKey: item.libraryGlobalKey ?? item.libraryId,
        role: (item.libraryGlobalKey != null ? roles[item.libraryGlobalKey!] : null) ?? NgLibraryRole.standard,
      ),
  ];
  return groupTitleEntries(entries);
}

/// Variant of [groupTitles] that uses caller-supplied library keys and roles.
List<TitleGroup> groupTitleEntries(List<TitleSourceEntry> entries) {
  final n = entries.length;
  if (n == 0) return const [];

  final parent = List<int>.generate(n, (i) => i);
  final firstIndex = List<int>.generate(n, (i) => i);
  final groupLibs = <int, Set<String>>{
    for (var i = 0; i < n; i++)
      if (entries[i].libraryKey case final lib?) i: {lib},
  };
  final members = <int, List<int>>{
    for (var i = 0; i < n; i++) i: [i],
  };

  int find(int x) {
    while (parent[x] != x) {
      parent[x] = parent[parent[x]];
      x = parent[x];
    }
    return x;
  }

  bool canUnion(int a, int b) {
    final libsA = groupLibs[a];
    final libsB = groupLibs[b];
    if (libsA == null || libsB == null) return true;
    for (final lib in libsA) {
      if (libsB.contains(lib)) return false;
    }
    return true;
  }

  void union(int a, int b) {
    final rootA = find(a);
    final rootB = find(b);
    if (rootA == rootB) return;

    final keep = firstIndex[rootA] <= firstIndex[rootB] ? rootA : rootB;
    final drop = keep == rootA ? rootB : rootA;

    parent[drop] = keep;
    final dropLibs = groupLibs.remove(drop);
    if (dropLibs != null) {
      (groupLibs[keep] ??= {}).addAll(dropLibs);
    }
    final dropMembers = members.remove(drop)!;
    members[keep]!.addAll(dropMembers);
  }

  final keyToRoots = <(MediaKind, String), List<int>>{};

  for (var i = 0; i < n; i++) {
    final item = entries[i].item;
    final keys = titleIdentityKeys(item);
    if (keys.isEmpty) continue;

    final candidateRoots = <int>{};
    for (final key in keys) {
      final roots = keyToRoots[(item.kind, key)];
      if (roots == null) continue;
      for (final root in roots) {
        candidateRoots.add(find(root));
      }
    }

    if (candidateRoots.isNotEmpty) {
      final orderedCandidates = candidateRoots.toList()..sort((a, b) => firstIndex[a].compareTo(firstIndex[b]));
      for (final candidate in orderedCandidates) {
        final myRoot = find(i);
        final targetRoot = find(candidate);
        if (myRoot == targetRoot) continue;
        if (canUnion(myRoot, targetRoot)) {
          union(myRoot, targetRoot);
        }
      }
    }

    final finalRoot = find(i);
    for (final key in keys) {
      final bucket = keyToRoots[(item.kind, key)] ??= [];
      if (!bucket.any((r) => find(r) == finalRoot)) {
        bucket.add(finalRoot);
      }
    }
  }

  final seenRoots = <int>{};
  final result = <TitleGroup>[];
  for (var i = 0; i < n; i++) {
    final root = find(i);
    if (!seenRoots.add(root)) continue;
    final groupIndices = members[root]!..sort();
    result.add(
      TitleGroup([for (final idx in groupIndices) TitleCopy(item: entries[idx].item, role: entries[idx].role)]),
    );
  }
  return result;
}
