/// The shell's small decisions, the same rules MainScreen keeps beside it (they are test-only there, so the
/// NG shell keeps its own copy; a change to one should be mirrored in the other).
library;

/// Reconnect pressed: whether to rebind the active profile after the servers were rechecked.
bool ngShouldRebindAfterReconnect({
  required bool hasActiveProfile,
  required bool hasVisibleConnectedServers,
  required bool hasManagerOnlineServers,
  required bool hasKnownOfflineServers,
}) {
  return hasActiveProfile && !hasVisibleConnectedServers && (hasManagerOnlineServers || !hasKnownOfflineServers);
}

/// Whether the shell renders offline: the provider says so, or startup came in offline and no visible server
/// has connected yet.
bool ngShouldRenderOffline({
  required bool providerOffline,
  required bool startupOfflineUntilConnected,
  required bool hasVisibleConnectedServers,
}) {
  return providerOffline || (startupOfflineUntilConnected && !hasVisibleConnectedServers);
}

/// Whether Back at the home root goes to the system (tvOS Menu, webOS Back): only from Home's content with the
/// rail closed and nothing over it, the one place the NG Back ladder exits (TV-SPEC 18).
bool ngShouldPassBackToSystem({
  required bool supportsSystemBackPassthrough,
  required bool isShowingProfileSelection,
  required bool isOverlaySheetOpen,
  required bool isRouteCurrent,
  required bool isRailOpen,
  required bool hasVisibleTabs,
  required bool isCurrentTabRoot,
}) {
  return supportsSystemBackPassthrough &&
      !isRailOpen &&
      !isShowingProfileSelection &&
      !isOverlaySheetOpen &&
      isRouteCurrent &&
      hasVisibleTabs &&
      isCurrentTabRoot;
}

/// Whether a profile notification asks the shell to invalidate session data: the same profile finished a
/// rebind. A changed profile id remounts the whole session (and this shell), so there is nothing to do.
bool ngShouldInvalidateAfterRebind({
  required String? previousProfileId,
  required String? currentProfileId,
  required bool wasBindingPreviously,
  required bool isBindingNow,
}) {
  return currentProfileId == previousProfileId && wasBindingPreviously && !isBindingNow;
}
