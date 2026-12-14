import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../titles/library_roles.dart';
import '../titles/title_group.dart';
import '../titles/title_grouper.dart';

String _titleSortKey(MediaItem item) {
  final source = (item.titleSort != null && item.titleSort!.isNotEmpty) ? item.titleSort! : (item.title ?? '');
  final normalized = source.trim().toLowerCase();
  if (normalized.startsWith('the ')) return normalized.substring(4).trimLeft();
  if (normalized.startsWith('an ')) return normalized.substring(3).trimLeft();
  if (normalized.startsWith('a ')) return normalized.substring(2).trimLeft();
  return normalized;
}

int _compareNullable<T extends Comparable<T>>(T? a, T? b, LibrarySortDirection direction) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  final cmp = a.compareTo(b);
  return direction == LibrarySortDirection.ascending ? cmp : -cmp;
}

int _compareTitles(TitleGroup a, TitleGroup b, LibrarySortDirection direction) {
  final cmp = _titleSortKey(a.display).compareTo(_titleSortKey(b.display));
  if (cmp != 0) return direction == LibrarySortDirection.ascending ? cmp : -cmp;
  final rawCmp = (a.display.title ?? '').toLowerCase().compareTo((b.display.title ?? '').toLowerCase());
  return direction == LibrarySortDirection.ascending ? rawCmp : -rawCmp;
}

/// Client-side comparator for merged [TitleGroup] lists.
///
/// Supports `'titleSort'`, `'addedAt'`, `'year'`, `'rating'`, and
/// `'lastViewedAt'`. A null [sort] defaults to `'titleSort'` ascending. Ties
/// always break by title ascending.
Comparator<TitleGroup> comparatorForSort(LibrarySort? sort) {
  final field = sort?.field ?? 'titleSort';
  final direction = sort?.direction ?? LibrarySortDirection.ascending;

  return (TitleGroup a, TitleGroup b) {
    final primary = switch (field) {
      'titleSort' || 'title' => _compareTitles(a, b, direction),
      'addedAt' => _compareNullable<num>(
        a.display.addedAt ?? a.copies.map((c) => c.item.addedAt).nonNulls.firstOrNull,
        b.display.addedAt ?? b.copies.map((c) => c.item.addedAt).nonNulls.firstOrNull,
        direction,
      ),
      'year' => _compareNullable<num>(
        a.display.year ?? a.copies.map((c) => c.item.year).nonNulls.firstOrNull,
        b.display.year ?? b.copies.map((c) => c.item.year).nonNulls.firstOrNull,
        direction,
      ),
      'rating' => _compareNullable<num>(
        a.display.rating ?? a.copies.map((c) => c.item.rating).nonNulls.firstOrNull,
        b.display.rating ?? b.copies.map((c) => c.item.rating).nonNulls.firstOrNull,
        direction,
      ),
      'lastViewedAt' => _compareNullable<num>(
        a.lastPlayedCopy?.item.lastViewedAt,
        b.lastPlayedCopy?.item.lastViewedAt,
        direction,
      ),
      _ => 0,
    };
    if (primary != 0) return primary;
    return _compareTitles(a, b, LibrarySortDirection.ascending);
  };
}

/// Progressive index for one [NgLibraryGroup].
///
/// The primary member loads page by page in server order while secondary
/// members load in full. Secondary copies attach to matching primary titles
/// immediately; secondary-only titles wait until [setPrimary] is marked
/// complete so visible row positions do not jump mid-scroll.
class MergedLibraryIndex {
  MergedLibraryIndex({required this.group, this.sort});

  final NgLibraryGroup group;
  final LibrarySort? sort;

  List<MediaItem> _primaryItems = const [];
  bool _primaryComplete = false;
  final Map<String, List<MediaItem>> _secondaryItems = {};

  bool _dirty = false;
  List<TitleGroup> _cachedTitles = const [];
  int _secondaryOnlyCount = 0;
  Map<String, int> _itemIndexByKey = const {};

  /// Replaces the primary member's items loaded so far.
  void setPrimary(List<MediaItem> items, {required bool complete}) {
    _primaryItems = List<MediaItem>.of(items);
    _primaryComplete = complete;
    _dirty = true;
  }

  /// Sets a secondary member's full item list.
  void setMember(String libraryGlobalKey, List<MediaItem> items) {
    final primaryKey = group.primary.globalKey;
    if (libraryGlobalKey == primaryKey || !group.contains(libraryGlobalKey)) return;
    _secondaryItems[libraryGlobalKey] = List<MediaItem>.of(items);
    _dirty = true;
  }

  List<TitleGroup> get titles {
    _recomputeIfNeeded();
    return _cachedTitles;
  }

  int get count {
    _recomputeIfNeeded();
    return _cachedTitles.length;
  }

  int get secondaryOnlyCount {
    _recomputeIfNeeded();
    return _secondaryOnlyCount;
  }

  TitleGroup? titleForItem(MediaItem item) {
    _recomputeIfNeeded();
    final idx = _itemIndexByKey[item.globalKey];
    return idx == null ? null : _cachedTitles[idx];
  }

  int indexOfItem(MediaItem item) {
    _recomputeIfNeeded();
    return _itemIndexByKey[item.globalKey] ?? -1;
  }

  bool get isComplete {
    if (!_primaryComplete) return false;
    final primaryKey = group.primary.globalKey;
    for (final member in group.members) {
      if (member.globalKey == primaryKey) continue;
      if (!_secondaryItems.containsKey(member.globalKey)) return false;
    }
    return true;
  }

  void _recomputeIfNeeded() {
    if (!_dirty) return;
    _dirty = false;

    final primaryKey = group.primary.globalKey;
    final primaryRole = group.roleOf(group.primary);

    final entries = <TitleSourceEntry>[
      for (final item in _primaryItems) (item: item, libraryKey: primaryKey, role: primaryRole),
    ];

    for (final member in group.members) {
      final memberKey = member.globalKey;
      if (memberKey == primaryKey) continue;
      final items = _secondaryItems[memberKey];
      if (items == null) continue;
      final role = group.roleOf(member);
      for (final item in items) {
        entries.add((item: item, libraryKey: memberKey, role: role));
      }
    }

    if (entries.isEmpty) {
      _cachedTitles = const [];
      _secondaryOnlyCount = 0;
      _itemIndexByKey = const {};
      return;
    }

    final primaryItemKeys = {for (final item in _primaryItems) item.globalKey};
    final grouped = groupTitleEntries(entries);

    final primaryTitles = <TitleGroup>[];
    final secondaryOnlyTitles = <TitleGroup>[];
    for (final title in grouped) {
      final hasPrimary = title.items.any((item) => primaryItemKeys.contains(item.globalKey));
      if (hasPrimary) {
        primaryTitles.add(title);
      } else {
        secondaryOnlyTitles.add(title);
      }
    }

    _secondaryOnlyCount = secondaryOnlyTitles.length;

    final List<TitleGroup> merged;
    if (!_primaryComplete || secondaryOnlyTitles.isEmpty) {
      merged = primaryTitles;
    } else {
      final comparator = comparatorForSort(sort);
      secondaryOnlyTitles.sort(comparator);
      merged = _mergeSorted(primaryTitles, secondaryOnlyTitles, comparator);
    }

    final indexMap = <String, int>{};
    for (var i = 0; i < merged.length; i++) {
      for (final item in merged[i].items) {
        indexMap[item.globalKey] = i;
      }
    }

    _cachedTitles = List<TitleGroup>.unmodifiable(merged);
    _itemIndexByKey = indexMap;
  }

  static List<TitleGroup> _mergeSorted(
    List<TitleGroup> primary,
    List<TitleGroup> secondary,
    Comparator<TitleGroup> comparator,
  ) {
    final result = <TitleGroup>[];
    var p = 0;
    var s = 0;
    while (p < primary.length && s < secondary.length) {
      if (comparator(secondary[s], primary[p]) <= 0) {
        result.add(secondary[s++]);
      } else {
        result.add(primary[p++]);
      }
    }
    while (p < primary.length) {
      result.add(primary[p++]);
    }
    while (s < secondary.length) {
      result.add(secondary[s++]);
    }
    return result;
  }
}
