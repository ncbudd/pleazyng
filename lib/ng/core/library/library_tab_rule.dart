/// How a library screen was entered.
enum NgLibraryEntry { rail, back, other }

/// Selects the initial tab when entering a library screen.
///
/// The rail opens the first tab unless the active profile enables [restoreOnRail].
/// [NgLibraryEntry.back] restores [rememberedTab] if visible, otherwise falling back to the first tab.
/// [NgLibraryEntry.other] uses [savedTab] if visible, otherwise falling back to the first tab.
T resolveLibraryEntryTab<T>({
  required NgLibraryEntry entry,
  required List<T> visibleTabs,
  T? rememberedTab,
  T? savedTab,
  bool restoreOnRail = false,
}) {
  assert(visibleTabs.isNotEmpty, 'visibleTabs must not be empty');
  switch (entry) {
    case NgLibraryEntry.rail:
      if (restoreOnRail && savedTab != null && visibleTabs.contains(savedTab)) return savedTab;
      return visibleTabs.first;
    case NgLibraryEntry.back:
      if (rememberedTab != null && visibleTabs.contains(rememberedTab)) {
        return rememberedTab;
      }
      return visibleTabs.first;
    case NgLibraryEntry.other:
      if (savedTab != null && visibleTabs.contains(savedTab)) {
        return savedTab;
      }
      return visibleTabs.first;
  }
}
