import 'dart:async';
import 'dart:io' show Platform, exit;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, KeyRepeatEvent;
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../connection/connection_registry.dart';
import '../i18n/strings.g.dart';
import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_library.dart';
import '../media/media_server_client.dart';
import '../profiles/active_profile_provider.dart';
import '../profiles/profile_selection_policy.dart';
import '../providers/companion_remote_provider.dart';
import '../providers/download_provider.dart';
import '../providers/hidden_libraries_provider.dart';
import '../providers/libraries_provider.dart';
import '../providers/multi_server_provider.dart';
import '../providers/playback_state_provider.dart';
import '../providers/seerr_account_provider.dart';
import '../screens/profile/profile_switch_screen.dart';
import '../screens/profile/profile_teardown.dart';
import '../screens/video_player_screen.dart';
import '../services/api_cache.dart';
import '../services/app_exit_service.dart';
import '../services/companion_remote/companion_remote_host_controller.dart';
import '../services/companion_remote/companion_remote_receiver.dart';
import '../services/deep_links/deep_link_launcher.dart';
import '../services/deep_links/deep_link_service.dart';
import '../services/external_player_service.dart';
import '../services/multi_server_manager.dart';
import '../services/music/music_endpoint_mode.dart';
import '../services/new_episode_notification_service.dart';
import '../services/offline_watch_sync_service.dart';
import '../services/settings_service.dart';
import '../services/tvos_system_navigation_service.dart';
import '../services/update_service.dart';
import '../services/webos_system_navigation_service.dart';
import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';
import '../utils/snackbar_helper.dart';
import '../utils/update_dialog.dart';
import '../utils/video_player_navigation.dart';
import '../watch_together/watch_together.dart';
import 'navigation_tabs.dart';

/// Whether a lifecycle resume should raise the "ask for a profile on open"
/// picker.
///
/// Mobile-only: on desktop `resumed` fires on every window focus gain
/// (alt-tab, click), which is far too frequent — the startup prompt is
/// sufficient there. An open player does not exempt the resume: "ask on
/// open" exists so that whoever wakes the device cannot carry on with the
/// previous profile's session, and a show left paused overnight is exactly
/// that (#2195). The player stays paused under the picker
/// ([VideoPlayerScreenState.holdActivePlaybackUntil]). A session that kept
/// playing in Picture in Picture never left the user's sight, so it never
/// arms [ProfileSelectionResumeGate]. Never while this device is a companion
/// remote driving another device: a phone in that role backgrounds and
/// sleeps constantly, and the picker + PIN would bury a session that already
/// belongs to the profile that started it (#2087). The exemption covers the
/// remote role only. A TV hosting the companion server still prompts: the
/// picker protects whoever is in front of the TV, and a host reads as in
/// session from server start to stop, phone paired or not (#3076).
@visibleForTesting
bool shouldShowProfileSelectionOnResume({
  required bool resumedFromBackground,
  required bool isOffline,
  required bool alreadyShowingProfileSelection,
  required bool isMobilePlatform,
  required bool isDrivingCompanionRemote,
}) {
  return resumedFromBackground &&
      !isOffline &&
      !alreadyShowingProfileSelection &&
      isMobilePlatform &&
      !isDrivingCompanionRemote;
}

/// Latches whether the app has genuinely left the foreground since the last
/// `resumed`, and consumes that fact on the next resume so the "ask for a
/// profile on open" rule can re-apply exactly once per backgrounding.
///
/// System overlays (Fire TV Alexa, notification shade, Control Center) only
/// produce `inactive -> resumed` — the app never left the foreground — so
/// they must not prompt (#1990). iOS returns from the background as
/// `hidden -> inactive -> resumed`, so inspecting only the immediately
/// previous state would miss a real return; latching the deepest state seen
/// handles both. The startup flow owns the cold open, so a first `resumed`
/// with no prior backgrounding does not prompt.
///
/// A backgrounding the active player spends in Picture in Picture does not
/// latch: the session never left the user's sight. Only the way out decides
/// that. Flutter walks every state in between, so a return from `paused`
/// passes back through `hidden`, by when PiP may already have handed the
/// session back to the app; that frame must not latch it after the fact.
@visibleForTesting
class ProfileSelectionResumeGate {
  bool _wasBackgrounded = false;
  AppLifecycleState? _lastState;

  /// Whether a genuine backgrounding has been observed since the last resume.
  bool get wasBackgrounded => _wasBackgrounded;

  /// Feeds one lifecycle transition through the gate. Returns true exactly
  /// once per backgrounding: on the first `resumed` after the sequence
  /// reached `hidden`/`paused`/`detached` other than in Picture in Picture.
  /// Consuming resets the latch.
  ///
  /// [sessionContinuesInPip] is whether the active player keeps playing in
  /// PiP were the app backgrounded now; it is read only for frames on the way
  /// out.
  bool consumePromptOn(AppLifecycleState state, {bool sessionContinuesInPip = false}) {
    final previous = _lastState;
    _lastState = state;
    switch (state) {
      case AppLifecycleState.resumed:
        final shouldPrompt = _wasBackgrounded;
        _wasBackgrounded = false;
        return shouldPrompt;
      case AppLifecycleState.hidden:
        if (previous != AppLifecycleState.paused && !sessionContinuesInPip) _wasBackgrounded = true;
        return false;
      case AppLifecycleState.paused:
        if (!sessionContinuesInPip) _wasBackgrounded = true;
        return false;
      case AppLifecycleState.detached:
        _wasBackgrounded = true;
        return false;
      case AppLifecycleState.inactive:
        return false;
    }
  }
}

/// Latches when the app leaves the foreground and, on the next `resumed`,
/// reports whether it stayed backgrounded long enough that on-screen content
/// should be refetched (#2043).
///
/// TV launchers resume the resident process rather than cold-starting it, so
/// "opening the app" hours later otherwise shows the in-memory grids from the
/// previous session. The [staleAfter] threshold keeps short interruptions
/// (app switch, notification shade, desktop alt-tab reaching `hidden`) from
/// refetching and resetting scroll/focus state, and `inactive`-only overlays
/// never latch at all — same shape as [ProfileSelectionResumeGate].
@visibleForTesting
class ContentRefreshResumeGate {
  ContentRefreshResumeGate({this.staleAfter = const Duration(minutes: 5), DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Minimum time spent backgrounded before a resume triggers a refresh.
  final Duration staleAfter;
  final DateTime Function() _now;

  DateTime? _backgroundedAt;

  /// Feeds one lifecycle transition through the gate. Returns true exactly
  /// once per backgrounding: on the first `resumed` after the sequence
  /// reached `hidden`/`paused`/`detached` at least [staleAfter] ago. Keeps
  /// the *earliest* backgrounded timestamp, so `hidden -> paused` churn while
  /// backgrounded doesn't restart the clock.
  bool consumeRefreshOn(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        final backgroundedAt = _backgroundedAt;
        _backgroundedAt = null;
        return backgroundedAt != null && _now().difference(backgroundedAt) >= staleAfter;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _backgroundedAt ??= _now();
        return false;
      case AppLifecycleState.inactive:
        return false;
    }
  }
}

/// The initial-profile prompt flow behind [ShellDutiesMixin]'s post-frame
/// prompt and its late-profiles re-arm, extracted so the mid-await re-entry
/// race is testable without the full shell tree.
///
/// [claimPrompt] must synchronously claim the "picker is up" guard and return
/// false when it is already claimed. The claim is taken before the first
/// await: the provider notifies mid-initialize (e.g. a fresh sign-in's slow
/// home-user fetch), and the listener's re-entrant call would otherwise stack
/// a second requireSelection picker on the root navigator. [releasePrompt]
/// clears the claim on every exit; on the push path that re-clear is
/// idempotent with [pushProfileSelection]'s own post-pop clear.
@visibleForTesting
Future<void> runInitialProfilePrompt({
  required ActiveProfileProvider activeProfile,
  required bool Function() claimPrompt,
  required void Function() releasePrompt,
  required bool Function() isMounted,
  required bool isOfflineMode,
  required Future<bool> Function() hasConnections,
  required Future<void> Function() settleSession,
  required Future<void> Function() pushProfileSelection,
  Future<SettingsService> Function() settings = SettingsService.getInstance,
}) async {
  if (!claimPrompt()) return;
  try {
    // The provider's initialize() is fire-and-forget from MultiProvider —
    // wait for it to settle so `active` and `profiles` reflect storage
    // before we decide whether to prompt.
    await activeProfile.initialize();
    if (!isMounted()) return;

    final settingsService = await settings();
    if (!isMounted()) return;

    // Connections but ZERO resolvable profiles (e.g. the home-user fetch
    // failed at sign-in): a session with nothing to select and no picker is
    // a dead end. Mirror the boot guard — prune orphans and route to auth
    // when nothing selectable remains.
    if (activeProfile.active == null && activeProfile.profiles.isEmpty) {
      // Offline, "unresolvable" may just be an unreachable plex.tv — don't
      // kick the user to auth over it.
      if (!isOfflineMode && await hasConnections() && isMounted()) {
        appLogger.w('MainScreen: connections exist but no profiles resolved — settling session');
        await settleSession();
      }
      return;
    }

    // Always prompt when there's no active profile but profiles exist
    // (fresh sign-in with multiple Plex Home users): otherwise the binder
    // has no profile to bind, and the user lands on an empty screen with
    // no way back to the picker.
    final hasNoActive = activeProfile.active == null && activeProfile.profiles.isNotEmpty;

    if (!hasNoActive && !activeProfile.requiresSelectionOnOpen(settingsService)) return;

    await pushProfileSelection();
  } finally {
    releasePrompt();
  }
}

/// One slide of the content screensaver: an item's artwork from a library.
class ShellScreensaverMedia {
  const ShellScreensaverMedia({
    required this.client,
    required this.item,
    required this.libraryTitle,
    required this.imagePath,
  });

  final MediaServerClient client;
  final MediaItem item;
  final String libraryTitle;
  final String imagePath;
}

/// The navigation a profile shell offers to [ShellDutiesMixin]: the companion
/// remote moves between tabs and searches, and the session refreshes the
/// content tabs.
abstract interface class ShellNavigator {
  /// The tabs the shell shows now, in order; the first is home.
  List<NavigationTab> get shellVisibleTabs;

  NavigationTabId get shellCurrentTab;

  void selectShellTab(NavigationTabId tab, {bool focusSearchInput = true});

  /// Puts focus on the home entry of the shell's navigation.
  void focusShellHomeItem();

  /// Runs [query] in the search tab (already selected) and focuses its results.
  void submitShellSearchQuery(String query);

  /// Non-destructive refetch of the mounted content tabs.
  void refreshContentTabs();

  /// Online-entry refresh of the mounted content tabs.
  void primeContentTabs();

  /// Full refresh of the mounted content tabs after the session was rebound.
  void fullRefreshContentTabs();
}

/// The session duties of a profile shell that are not its UI: startup priming
/// and queued-download resume, the profile prompts, deep links, the update
/// check, Watch Together and companion remote wiring, the content screensaver,
/// TV Back passthrough and press-back-again exit, app lifecycle, and session
/// invalidation after a rebind.
///
/// Moved out of `MainScreen` unchanged so another shell can run the same
/// duties. The host calls each entry point where `MainScreen` always did
/// (initState, didChangeDependencies, dispose, its back policy, its
/// lifecycle observer) and reports its state through the abstract getters.
mixin ShellDutiesMixin<T extends StatefulWidget> on State<T> implements ShellNavigator {
  /// Whether the shell renders offline now.
  bool get shellIsOffline;

  /// Whether the shell's route is the current one (nothing pushed above it).
  bool get shellRouteIsCurrent;

  /// Whether an overlay sheet is open in the shell.
  bool get shellOverlaySheetOpen;

  /// Whether a Back at this moment should go to the system (tvOS / webOS).
  bool get shellShouldPassBackToSystem;

  /// Whether the session was started offline.
  bool get shellStartedOffline;

  /// Whether the screen before the shell already handled the launch profile
  /// prompt.
  bool get shellInitialPromptHandled;

  // ---------------------------------------------------------------------
  // Startup priming and queued-download resume

  /// Subscription to MultiServerManager status changes. Held for the
  /// shell lifetime (cancelled in dispose) so queued downloads resume
  /// whenever a server comes online — first connect after launch or a later
  /// reconnect (legacy main.dart used to do the launch half from SetupScreen
  /// before navigating).
  StreamSubscription<Map<String, bool>>? _serverStatusSub;

  /// Online-server snapshot covered by the last queued-download resume. A
  /// server missing from the latest snapshot drops out of the set, so a
  /// disconnect/reconnect surfaces it as newly online again and triggers a
  /// fresh resume for rows the queue drain skipped while it was away.
  final Set<String> _resumeCoveredServerIds = {};

  /// Listener that fires when `ActiveProfileBinder` settles (Plex *and*
  /// Jellyfin both bound). Drives the once-per-launch priming of
  /// LibrariesProvider + watch sync + tab fullRefresh — wiring this off
  /// the first online-server emission instead would prime before
  /// Jellyfin gets added, leaving its libraries out of the navbar.
  VoidCallback? _bindingSettleListener;
  ActiveProfileProvider? _bindingSettleProfile;
  bool _startupServicesPrimed = false;
  Timer? _startupSettleTimeout;

  /// Hard ceiling on how long we wait for `ActiveProfileBinder` to settle
  /// before priming libraries, watch sync, and downloads anyway. The binder
  /// always calls `markBindingFinished` in its `finally`, but this is a
  /// defence in depth against a transient bug or hung HTTP path keeping
  /// `isBinding` true. Discover never fetches while the binder runs (the
  /// clients may still carry the previous profile's token, #2599), so a
  /// fallback prime that fires mid-bind leaves the settle prime armed.
  static const _startupSettleFallback = Duration(seconds: 15);

  /// Whether the once-per-launch online priming has run with settled clients.
  bool get startupServicesPrimed => _startupServicesPrimed;

  /// Run startup tasks that depend on having at least one online server:
  /// initialize and load the libraries provider, kick off the initial
  /// watch-state sync, and resume any queued downloads. The legacy
  /// `SetupScreen` path used to do all this before navigating to the
  /// shell; with the binder taking over for the connect, we hook
  /// into [ActiveProfileProvider.isBinding] (for the once-only priming,
  /// which must wait for *all* connections — Plex *and* Jellyfin — to
  /// land so the navbar shows libraries from both backends) and
  /// [MultiServerManager.statusStream] (for download resume, which
  /// re-fires whenever a server comes online that the last resume didn't
  /// cover, so rows skipped while their server was offline get drained).
  /// The priming fires at most once per shell lifetime.
  void runStartupOnFirstOnlineServer(MultiServerManager manager) {
    if (shellIsOffline) return;

    final activeProfile = context.read<ActiveProfileProvider>();

    void primeServicesOnBindingSettle({bool fromTimeout = false}) {
      if (_startupServicesPrimed || !mounted) return;
      // Wait for the binder to finish — `_rebind` only flips `isBinding`
      // false after both `_bindPlexHome` AND `_bindJoinRows` (where
      // Jellyfin gets added) complete. Priming on the first Plex status
      // emit instead would load libraries before Jellyfin is registered.
      //
      // The `fromTimeout` escape hatch lets the [_startupSettleTimeout]
      // bypass this gate if the binder has somehow not flipped the flag
      // within [_startupSettleFallback]. Logs a warning so the silent
      // path is still surfaced in diagnostics.
      if (activeProfile.isBinding && !fromTimeout) return;
      if (fromTimeout) {
        appLogger.w(
          'ActiveProfileBinder still binding after ${_startupSettleFallback.inSeconds}s '
          '— priming services anyway; the settle will prime again.',
        );
      }
      // Set the guard before the await so re-entrant listener fires can't
      // race a second prime. A fallback prime while the binder still runs is
      // provisional: the real settle must prime again with the rebound
      // clients.
      _startupServicesPrimed = !activeProfile.isBinding;
      _startupSettleTimeout?.cancel();
      _startupSettleTimeout = null;

      unawaited(primeOnlineServices(manager));
    }

    void tryDownloadResume() {
      // Wait for any online client before firing the resume — the download
      // pipeline is backend-neutral (resumeQueuedDownloads accepts a
      // MediaServerClient and per-item resolution picks up the right
      // backend), so a Jellyfin-only setup can resume too.
      final onlineClients = manager.onlineClients;
      _resumeQueuedDownloadsForServers(onlineClients.keys.toSet(), onlineClients.values.firstOrNull);
    }

    // Listen for binding-settle so the once-only priming runs after both
    // Plex and Jellyfin are wired up.
    _bindingSettleListener = () => primeServicesOnBindingSettle();
    _bindingSettleProfile = activeProfile;
    activeProfile.addListener(_bindingSettleListener!);

    // Defence in depth: prime libraries, watch sync, and downloads after a
    // hard ceiling so a hung bind path can't hold them back indefinitely.
    _startupSettleTimeout?.cancel();
    _startupSettleTimeout = Timer(_startupSettleFallback, () {
      primeServicesOnBindingSettle(fromTimeout: true);
    });

    // Fast paths: binder may have already settled / first server may
    // already be online (binder finished before this microtask).
    primeServicesOnBindingSettle();
    tryDownloadResume();

    // Held for the shell lifetime (cancelled in dispose): every status
    // change re-checks the resume so a server that connects late — or drops
    // and reconnects — re-drives the queue for rows skipped while offline.
    _serverStatusSub = manager.statusStream.listen((_) => tryDownloadResume());
  }

  /// Shared online-entry hook for cold startup and reconnect-from-offline.
  /// It mirrors [invalidateSessionData]: libraries load before tab refreshes
  /// so screens don't initialize against an empty provider and remain blank.
  Future<void> primeOnlineServices(MultiServerManager manager) async {
    if (manager.onlineServerIds.isNotEmpty) {
      if (!mounted) return;
      final mp = context.read<MultiServerProvider>();
      if (mp.hasConnectedServers) {
        final lp = context.read<LibrariesProvider>();
        lp.initialize(mp.aggregationService);
        await lp.loadLibraries();
        if (!mounted) return;
        context.read<OfflineWatchSyncService>().onServersConnected();
        unawaited(context.read<DownloadProvider>().refreshMetadataFromCache());
        _resumeQueuedDownloadsForServers(
          mp.onlineServerIds.toSet(),
          mp.onlineServerIds.map((id) => mp.getClientForServer(ServerId(id))).nonNulls.firstOrNull,
        );
      }
    }

    if (!mounted) return;
    primeContentTabs();
  }

  /// Resume queued downloads for servers the last resume didn't cover,
  /// shared by the startup status-stream path and [primeOnlineServices] —
  /// each caller resolves its own view of online server ids plus a candidate
  /// client (unfiltered manager view vs the visibility-filtered provider)
  /// and hands them here. Replacing (not accumulating) the covered snapshot
  /// means a disconnected server drops out and its reconnect counts as newly
  /// online again. No-op while nothing new is online or no client resolves;
  /// per-item client resolution inside the drain picks the right server.
  /// The newly online servers also refresh their downloads' collection
  /// membership.
  void _resumeQueuedDownloadsForServers(Set<String> onlineServerIds, MediaServerClient? onlineClient) {
    final newlyOnline = onlineServerIds.difference(_resumeCoveredServerIds);
    if (!mounted || newlyOnline.isEmpty || onlineClient == null) {
      // Drop servers that went offline so their reconnect counts as newly
      // online, but never mark servers covered that no resume actually saw —
      // a null client here would otherwise swallow their trigger for good.
      _resumeCoveredServerIds.retainAll(onlineServerIds);
      return;
    }
    _resumeCoveredServerIds
      ..clear()
      ..addAll(onlineServerIds);
    final downloadProvider = context.read<DownloadProvider>();
    final serverManager = context.read<MultiServerProvider>().serverManager;
    unawaited(
      downloadProvider.ensureInitialized().then((_) {
        if (!mounted) return;
        downloadProvider.resumeQueuedDownloads(onlineClient);
        unawaited(downloadProvider.syncDownloadCollections(serverManager, newlyOnline));
      }),
    );
  }

  /// Invalidate cached data across screens after a profile switch.
  /// The `ActiveProfileBinder` has already pushed fresh per-server tokens
  /// into [MultiServerManager], so this just clears UI caches and refreshes
  /// the visible screens.
  Future<void> invalidateSessionData() async {
    appLogger.d('Invalidating screen data after profile switch');

    final multiServerProvider = context.read<MultiServerProvider>();
    final hiddenLibrariesProvider = context.read<HiddenLibrariesProvider>();
    final librariesProvider = context.read<LibrariesProvider>();
    final playbackStateProvider = context.read<PlaybackStateProvider>();

    // Drop volatile API cache rows before screens kick off their refetch.
    // Pinned rows back offline downloads and must survive profile switches.
    try {
      await ApiCache.clearRegisteredVolatile();
    } catch (e, st) {
      appLogger.w('Failed to clear ApiCache on profile switch', error: e, stackTrace: st);
    }

    await hiddenLibrariesProvider.refresh();
    if (!mounted) return;

    librariesProvider.clear();

    if (multiServerProvider.serverManager.serverIds.isNotEmpty) {
      if (!mounted) return;
      context.read<OfflineWatchSyncService>().onServersConnected();
      // Profile switches re-bind connections — give DownloadProvider a chance
      // to repopulate metadata that the per-backend caches now resolve.
      unawaited(context.read<DownloadProvider>().refreshMetadataFromCache());
      librariesProvider.initialize(multiServerProvider.aggregationService);
      await librariesProvider.refresh();
    }

    playbackStateProvider.clearShuffle();

    fullRefreshContentTabs();
  }

  // ---------------------------------------------------------------------
  // Profile prompts

  /// Prevents double-pushing the profile selection screen
  bool _isShowingProfileSelection = false;

  /// Whether the profile picker is up over this session.
  bool get isShowingProfileSelection => _isShowingProfileSelection;

  Future<void> promptForInitialProfileSelection() async {
    if (!mounted || _isShowingProfileSelection) return;
    if (shellInitialPromptHandled) return;

    final activeProfile = context.read<ActiveProfileProvider>();
    final connections = context.read<ConnectionRegistry>();
    await runInitialProfilePrompt(
      activeProfile: activeProfile,
      claimPrompt: () {
        if (_isShowingProfileSelection) return false;
        _isShowingProfileSelection = true;
        return true;
      },
      releasePrompt: () => _isShowingProfileSelection = false,
      isMounted: () => mounted,
      isOfflineMode: shellStartedOffline,
      hasConnections: () async => (await connections.list()).isNotEmpty,
      settleSession: () => settleSessionAfterRemoval(SessionTeardownScope.of(context)),
      pushProfileSelection: pushProfileSelection,
    );
  }

  /// Push the picker in "must choose" mode, suppressing the tvOS menu-button
  /// passthrough for as long as it is up.
  Future<void> pushProfileSelection() async {
    _isShowingProfileSelection = true;
    setTvBackPassthrough(false);
    // A link waits for the viewer's choice; a different profile acts on it
    // in its own session.
    detachDeepLinks();
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute(builder: (context) => const ProfileSwitchScreen(requireSelection: true)));
    if (!mounted) return;
    _isShowingProfileSelection = false;
    updateTvBackPassthrough();
    attachDeepLinks();
  }

  Future<void> _showProfileSelectionOnResume() async {
    final settingsService = await SettingsService.getInstance();
    if (!mounted) return;

    final activeProfile = context.read<ActiveProfileProvider>();
    final requiresSelection = activeProfile.requiresSelectionOnOpen(settingsService);
    final linkSelectsProfile = DeepLinkService.instance.selectsProfile;
    appLogger.d(
      'Resume profile prompt: requiresSelectionOnOpen=$requiresSelection '
      '(setting=${settingsService.read(SettingsService.requireProfileSelectionOnOpen)}, '
      'profiles=${activeProfile.profiles.length}), linkSelectsProfile=$linkSelectsProfile',
    );
    if (!requiresSelection) return;
    // The link that brought the app forward names the profile to open.
    if (linkSelectsProfile) return;

    final selection = pushProfileSelection();
    // Pushed synchronously above; from here on the picker stands between
    // whoever woke the device and the previous profile's session.
    VideoPlayerScreenState.holdActivePlaybackUntil(selection);
    await selection;
  }

  // ---------------------------------------------------------------------
  // Deep links

  DeepLinkSession? _deepLinkSession;

  /// Acts on `pleazyng://` links for this profile session ([DeepLinkService]).
  void attachDeepLinks() {
    if (!mounted || _isShowingProfileSelection) return;
    final session = _deepLinkSession ??= DeepLinkSession(
      profileId: context.read<ActiveProfileProvider>().activeId,
      externalReturn: (uri) => ExternalPlayerService.handleCallbackUrl(uri, context: context),
      launch: (link) async {
        if (mounted) await launchDeepLink(context, link, isOffline: shellIsOffline);
      },
    );
    DeepLinkService.instance.attach(session);
  }

  void detachDeepLinks() {
    if (_deepLinkSession case final session?) DeepLinkService.instance.detach(session);
  }

  // ---------------------------------------------------------------------
  // Update check

  Future<void> checkForUpdatesOnStartup() async {
    if (!mounted) return;

    final settingsService = await SettingsService.getInstance();
    if (!settingsService.read(SettingsService.autoCheckUpdatesOnStartup)) return;

    // Native updater (Sparkle/WinSparkle) handles everything — skip Flutter dialog
    if (UpdateService.useNativeUpdater) {
      await UpdateService.checkForUpdatesNative(inBackground: true);
      return;
    }

    try {
      final updateInfo = await UpdateService.checkForUpdatesOnStartup();

      if (updateInfo != null && updateInfo['hasUpdate'] == true && mounted) {
        await _showUpdateDialog(updateInfo);
      }
    } catch (e) {
      appLogger.e('Error checking for updates', error: e);
    }
  }

  Future<void> _showUpdateDialog(Map<String, dynamic> updateInfo) => showUpdateAvailableDialog(
    context,
    updateInfo,
    title: t.update.available,
    dismissLabel: t.common.later,
    showSkipVersion: true,
  );

  // ---------------------------------------------------------------------
  // Watch Together

  WatchTogetherProvider? _watchTogether;

  /// Lets the Watch Together room open its file when no player is open.
  void setupWatchTogetherCallback() {
    try {
      final watchTogether = context.read<WatchTogetherProvider>();
      _watchTogether = watchTogether;
      watchTogether.navigatorOpener = _navigateToWatchTogetherMedia;
    } catch (e) {
      appLogger.w('Could not set up Watch Together callback', error: e);
    }
  }

  /// Opens the Watch Together room's file in a new player. Returns whether
  /// navigation started.
  Future<bool> _navigateToWatchTogetherMedia(WatchCopy copy) async {
    if (!mounted) return false;
    try {
      return await navigateToWatchTogetherPlayback(context, copy);
    } catch (e) {
      appLogger.e('WatchTogether: Failed to navigate to media', error: e);
      return false;
    }
  }

  /// Clears the room's opener if it is still this shell's.
  void releaseWatchTogetherCallback() {
    if (_watchTogether?.navigatorOpener == _navigateToWatchTogetherMedia) _watchTogether?.navigatorOpener = null;
  }

  // ---------------------------------------------------------------------
  // Companion remote

  bool _companionRemoteSetup = false;

  /// Whether the companion remote command routing has been wired.
  bool get companionRemoteSetup => _companionRemoteSetup;

  /// Wire up Companion Remote command routing (host devices only, once).
  void ensureCompanionRemoteSetup() {
    if (!_companionRemoteSetup) {
      _companionRemoteSetup = true;
      _setupCompanionRemote();
    }
  }

  void _setupCompanionRemote() {
    final companionRemote = context.read<CompanionRemoteProvider>();
    companionRemote.onCommandReceived = (command) {
      if (mounted) {
        CompanionRemoteReceiver.instance.handleCommand(command, context);
      }
    };

    final receiver = CompanionRemoteReceiver.instance;
    receiver.navigationOwner = this;
    receiver.onTabNext = () {
      final tabs = shellVisibleTabs;
      final idx = tabs.indexWhere((t) => t.id == shellCurrentTab);
      if (idx >= 0) selectShellTab(tabs[(idx + 1) % tabs.length].id);
    };
    receiver.onTabPrevious = () {
      final tabs = shellVisibleTabs;
      final idx = tabs.indexWhere((t) => t.id == shellCurrentTab);
      if (idx >= 0) selectShellTab(tabs[(idx - 1 + tabs.length) % tabs.length].id);
    };
    receiver.onTabDiscover = () => selectShellTab(NavigationTabId.discover);
    receiver.onTabLibraries = () => selectShellTab(NavigationTabId.libraries);
    receiver.onTabSearch = () => selectShellTab(NavigationTabId.search);
    receiver.onTabDownloads = () => selectShellTab(NavigationTabId.downloads);
    receiver.onTabSettings = () => selectShellTab(NavigationTabId.settings);
    receiver.onHome = () {
      final tabs = shellVisibleTabs;
      if (tabs.isEmpty) return;
      selectShellTab(tabs.first.id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focusShellHomeItem();
      });
    };
    receiver.onSearchAction = (query) {
      final trimmed = query?.trim() ?? '';
      final hasQuery = trimmed.isNotEmpty;
      // With a query, don't focus the input (which would auto-open the TV
      // keyboard); submitSearchQuery runs the search and focuses results.
      selectShellTab(NavigationTabId.search, focusSearchInput: !hasQuery);
      if (hasQuery) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          submitShellSearchQuery(trimmed);
        });
      }
    };
  }

  Future<void> autoStartCompanionRemoteServer() async {
    try {
      final settings = await SettingsService.getInstance();
      if (!MusicEndpointMode.shouldStartHost(
        offline: shellIsOffline,
        enabledBySetting: settings.read(SettingsService.enableCompanionRemoteServer),
      )) {
        return;
      }
      if (!mounted) return;
      await startCompanionRemoteHost(context);
    } catch (e) {
      appLogger.e('CompanionRemote: Failed to auto-start server', error: e);
    }
  }

  /// Clean up only callbacks still owned by this shell. A replacement shell
  /// may already have installed its callbacks this frame.
  void releaseCompanionRemote() {
    if (_companionRemoteSetup) {
      final receiver = CompanionRemoteReceiver.instance;
      if (identical(receiver.navigationOwner, this)) {
        receiver.onTabNext = null;
        receiver.onTabPrevious = null;
        receiver.onTabDiscover = null;
        receiver.onTabLibraries = null;
        receiver.onTabSearch = null;
        receiver.onTabDownloads = null;
        receiver.onTabSettings = null;
        receiver.onHome = null;
        receiver.onSearchAction = null;
        receiver.navigationOwner = null;
      }
    }
  }

  // ---------------------------------------------------------------------
  // Content screensaver

  Timer? _screensaverIdleTimer;
  Timer? _screensaverCycleTimer;
  List<ShellScreensaverMedia> _screensaverItems = const [];
  int _screensaverIndex = 0;
  bool _showContentScreensaver = false;
  bool _loadingScreensaverItems = false;
  Listenable? _screensaverSettingsListenable;

  /// Whether the content screensaver is up.
  bool get showContentScreensaver => _showContentScreensaver;

  /// The slide the screensaver shows now, if it has any.
  ShellScreensaverMedia? get currentScreensaverMedia =>
      _screensaverItems.isEmpty ? null : _screensaverItems[_screensaverIndex.clamp(0, _screensaverItems.length - 1)];

  /// Follows the screensaver settings; call from didChangeDependencies.
  void bindScreensaverSettings() {
    final settings = SettingsService.instanceOrNull;
    if (settings != null) {
      final listenable = settings.listenableOfAll([
        SettingsService.contentScreensaverEnabled,
        SettingsService.contentScreensaverDelayMinutes,
        SettingsService.contentScreensaverLibraryKeys,
      ]);
      if (listenable != _screensaverSettingsListenable) {
        _screensaverSettingsListenable?.removeListener(_handleScreensaverSettingsChanged);
        _screensaverSettingsListenable = listenable;
        listenable.addListener(_handleScreensaverSettingsChanged);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) scheduleScreensaver();
        });
      }
    }
  }

  void _handleScreensaverSettingsChanged() {
    final settings = SettingsService.instanceOrNull;
    if (settings == null || !settings.read(SettingsService.contentScreensaverEnabled)) {
      _screensaverIdleTimer?.cancel();
      _screensaverIdleTimer = null;
      dismissContentScreensaver();
      return;
    }
    scheduleScreensaver();
  }

  void cancelScreensaverIdleTimer() => _screensaverIdleTimer?.cancel();

  void scheduleScreensaver() {
    _screensaverIdleTimer?.cancel();
    _screensaverIdleTimer = null;
    if (!mounted || !shellRouteIsCurrent || shellIsOffline || shellOverlaySheetOpen) return;
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    if (lifecycleState != null && lifecycleState != AppLifecycleState.resumed) return;
    if (VideoPlayerScreenState.activeGlobalKey != null) return;
    final settings = SettingsService.instanceOrNull;
    if (settings == null || !settings.read(SettingsService.contentScreensaverEnabled)) return;
    final delay = settings.read(SettingsService.contentScreensaverDelayMinutes).clamp(1, 60);
    _screensaverIdleTimer = Timer(Duration(minutes: delay), () => unawaited(_activateContentScreensaver()));
  }

  void recordScreensaverActivity() {
    if (_showContentScreensaver) dismissContentScreensaver();
    scheduleScreensaver();
  }

  bool handleScreensaverHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (_showContentScreensaver) {
      dismissContentScreensaver();
      return true;
    }
    if (shellRouteIsCurrent) recordScreensaverActivity();
    return false;
  }

  void dismissContentScreensaver() {
    _screensaverCycleTimer?.cancel();
    _screensaverCycleTimer = null;
    if (!_showContentScreensaver || !mounted) return;
    setState(() => _showContentScreensaver = false);
    scheduleScreensaver();
  }

  Future<void> _activateContentScreensaver() async {
    if (_loadingScreensaverItems || !mounted || !shellRouteIsCurrent || shellIsOffline || shellOverlaySheetOpen) {
      return;
    }
    if (VideoPlayerScreenState.activeGlobalKey != null) return;
    _loadingScreensaverItems = true;
    try {
      final items = await _loadScreensaverItems();
      if (!mounted || !shellRouteIsCurrent || shellIsOffline || shellOverlaySheetOpen) return;
      final settings = SettingsService.instanceOrNull;
      if (settings == null || !settings.read(SettingsService.contentScreensaverEnabled)) return;
      if (items.isEmpty) {
        scheduleScreensaver();
        return;
      }
      setState(() {
        _screensaverItems = items;
        _screensaverIndex = 0;
        _showContentScreensaver = true;
      });
      _screensaverCycleTimer?.cancel();
      _screensaverCycleTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!mounted || !_showContentScreensaver || _screensaverItems.isEmpty) return;
        setState(() => _screensaverIndex = (_screensaverIndex + 1) % _screensaverItems.length);
      });
    } catch (error, stackTrace) {
      appLogger.w('Could not load content screensaver artwork', error: error, stackTrace: stackTrace);
      scheduleScreensaver();
    } finally {
      _loadingScreensaverItems = false;
    }
  }

  Future<List<ShellScreensaverMedia>> _loadScreensaverItems() async {
    final settings = SettingsService.instanceOrNull;
    if (settings == null) return const [];
    final selectedKeys = settings.read(SettingsService.contentScreensaverLibraryKeys).toSet();
    if (selectedKeys.contains('__none__')) return const [];
    final servers = context.read<MultiServerProvider>();
    final results = <ShellScreensaverMedia>[];
    final seen = <String>{};
    for (final serverId in servers.onlineServerIds) {
      final client = servers.getClientForServer(ServerId(serverId));
      if (client == null) continue;
      List<MediaLibrary> libraries;
      try {
        libraries = await client.fetchLibraries();
      } catch (error, stackTrace) {
        appLogger.w('Could not list screensaver libraries for $serverId', error: error, stackTrace: stackTrace);
        continue;
      }
      for (final library in libraries) {
        if (selectedKeys.isNotEmpty && !selectedKeys.contains(library.globalKey)) continue;
        try {
          final hubs = await client.fetchLibraryHubs(
            library.id,
            libraryName: library.title,
            limit: 40,
            includePlaybackHubs: false,
            libraryKind: library.kind,
          );
          for (final item in hubs.expand((hub) => hub.items)) {
            final artwork = item.heroBackdropPaths;
            final imagePath = artwork.isNotEmpty ? artwork.first : (item.thumbPath ?? item.artPath);
            if (imagePath == null || imagePath.isEmpty || !seen.add(item.globalKey)) continue;
            results.add(
              ShellScreensaverMedia(client: client, item: item, libraryTitle: library.title, imagePath: imagePath),
            );
          }
        } catch (error, stackTrace) {
          appLogger.w(
            'Could not load screensaver artwork from ${library.title} on $serverId',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    }
    return results;
  }

  void _disposeScreensaver() {
    _screensaverIdleTimer?.cancel();
    _screensaverCycleTimer?.cancel();
    _screensaverSettingsListenable?.removeListener(_handleScreensaverSettingsChanged);
  }

  // ---------------------------------------------------------------------
  // TV Back passthrough and press-back-again exit

  static const _backExitWindow = Duration(seconds: 3);
  DateTime? _lastBackPressAt;
  Future<void>? _desktopExitFuture;

  void setTvBackPassthrough(bool enabled) {
    if (PlatformDetector.isAppleTV()) {
      unawaited(TvosSystemNavigationService.setMenuPassthroughEnabled(enabled));
    } else if (PlatformDetector.isWebOSBuild()) {
      unawaited(WebosSystemNavigationService.setBackPassthroughEnabled(enabled));
    }
  }

  void updateTvBackPassthrough() {
    if (!mounted) return;
    setTvBackPassthrough(shellShouldPassBackToSystem);
  }

  /// Forgets a first Back press, so the next one at home asks again.
  void resetBackToExit() => _lastBackPressAt = null;

  /// Back at the home root: tvOS only logs, desktop and the others arm
  /// press-back-twice to exit and exit on the second press in the window.
  void handleBackAtHomeRoot() {
    // The tvOS engine normally passes root Menu presses through to UIKit. If a
    // stale event still reaches Flutter, avoid showing an exit prompt that
    // cannot be honored app-side. Log it: a Menu swallowed here with the
    // picker up or focus off this route is how #2239 read as a dead remote.
    if (PlatformDetector.isAppleTV()) {
      _lastBackPressAt = null;
      appLogger.d(
        'tvOS Menu reached MainScreen at the home root: '
        'passthrough=$shellShouldPassBackToSystem picker=$_isShowingProfileSelection '
        'focus=${FocusManager.instance.primaryFocus?.debugLabel}',
      );
      return;
    }

    final now = DateTime.now();
    final lastBackPressAt = _lastBackPressAt;
    if (lastBackPressAt != null && now.difference(lastBackPressAt) < _backExitWindow) {
      _lastBackPressAt = null;
      // AppExitService.requestExit is a required exit on desktop, which skips
      // the root exit observer's teardown; quit the way the close button does.
      if (PlatformDetector.isDesktopOS()) {
        requestDesktopExit();
      } else {
        unawaited(AppExitService.requestExit());
      }
      return;
    }

    _lastBackPressAt = now;
    showBackToExitPrompt(t.common.pressBackAgainToExit, _backExitWindow);
  }

  /// Tells the viewer to press Back again to exit. The classic shell uses a snackbar; a UI can draw its own.
  @protected
  void showBackToExitPrompt(String message, Duration window) => showMainSnackBar(message, duration: window);

  /// Quits through the root exit observer so exit teardown runs. Shared by the
  /// window close button and the root press-back-again exit; overlapping
  /// requests join the one in flight.
  void requestDesktopExit() {
    unawaited(
      _desktopExitFuture ??= _exitDesktopGracefully().whenComplete(() {
        _desktopExitFuture = null;
      }),
    );
  }

  /// The root exit observer owns the shutdown deadline. Do not time out its
  /// dispatch here or interpret a canceled close as permission to force exit.
  Future<void> _exitDesktopGracefully() async {
    try {
      await AppExitService.requestGracefulExit();
    } catch (e, st) {
      appLogger.w('Graceful window close failed; destroying window', error: e, stackTrace: st);
      try {
        await windowManager.destroy().timeout(const Duration(seconds: 3));
      } catch (fallbackError, fallbackStack) {
        appLogger.e('Window destruction failed; forcing exit', error: fallbackError, stackTrace: fallbackStack);
        exit(1);
      }
    }
  }

  // ---------------------------------------------------------------------
  // App lifecycle

  /// Latches a genuine backgrounding so "ask for a profile on open" fires
  /// exactly once on the next resume, while transient focus losses
  /// (`inactive`, e.g. the Fire TV Alexa overlay) never prompt.
  final _profileSelectionResumeGate = ProfileSelectionResumeGate();

  /// Latches a genuine backgrounding and, on resume, reports whether the app
  /// was gone long enough that the content tabs should refetch (#2043).
  final _contentRefreshResumeGate = ContentRefreshResumeGate();

  /// The session's part of `didChangeAppLifecycleState`.
  void handleShellLifecycleState(AppLifecycleState state) {
    NewEpisodeNotificationService.instance.setForeground(state == AppLifecycleState.resumed && shellRouteIsCurrent);
    if (state == AppLifecycleState.resumed) {
      scheduleScreensaver();
    } else {
      _screensaverIdleTimer?.cancel();
      dismissContentScreensaver();
    }
    // Always consume: the gates latch backgrounding on every lifecycle event.
    final resumedFromBackground = _profileSelectionResumeGate.consumePromptOn(
      state,
      sessionContinuesInPip: VideoPlayerScreenState.activeSessionContinuesInPip,
    );
    final refreshStaleContent = _contentRefreshResumeGate.consumeRefreshOn(state);
    // Seerr authority is independent of media-server reachability and stale
    // content. A grant must recover hidden Request actions on any real resume.
    if (resumedFromBackground && mounted) {
      unawaited(context.read<SeerrAccountProvider?>()?.refreshUser());
    }
    final isMobilePlatform = Platform.isAndroid || Platform.isIOS;
    // Short-circuit on resumedFromBackground: the provider is lazy and
    // otherwise unused on phones, so an unconditional read would create it
    // on the first lifecycle event for users who never open the remote.
    // Driving counts a remote that is still `reconnecting` (isInSession, not
    // isConnected): on resume the held reconnect cycle means the session is
    // typically still `reconnecting` (#2035).
    final isDrivingCompanionRemote =
        resumedFromBackground && context.read<CompanionRemoteProvider>().isDrivingRemoteSession;
    final showProfileSelection = shouldShowProfileSelectionOnResume(
      resumedFromBackground: resumedFromBackground,
      isOffline: shellIsOffline,
      alreadyShowingProfileSelection: _isShowingProfileSelection,
      isMobilePlatform: isMobilePlatform,
      isDrivingCompanionRemote: isDrivingCompanionRemote,
    );
    // One line per real resume, so an exported log shows why a resume did or
    // did not ask for a profile (#3076).
    if (resumedFromBackground) {
      appLogger.d(
        'Resume profile prompt: show=$showProfileSelection (offline=$shellIsOffline, '
        'pickerShowing=$_isShowingProfileSelection, mobilePlatform=$isMobilePlatform, '
        'drivingRemote=$isDrivingCompanionRemote)',
      );
    }
    if (showProfileSelection) _showProfileSelectionOnResume();
    if (refreshStaleContent) _refreshContentAfterStaleResume();
  }

  /// Refetch the content tabs after the app resumes from a long backgrounding.
  ///
  /// TV launchers resume the resident process rather than cold-starting it, so
  /// without this the tabs keep showing the in-memory content from the previous
  /// session — the Libraries grid could sit hours stale until the user switched
  /// libraries (#2043). Goes through `Refreshable.refresh`, each screen's
  /// non-destructive refetch: Discover refreshes Continue Watching in place
  /// (plus a full hub pass when the hub list has gone stale, #1646), Libraries
  /// refetches the selected library's loaded tabs, Search re-runs a non-empty
  /// query. Skipped while playback is up — nothing content-stale is on screen
  /// and the playback path must stay quiet.
  void _refreshContentAfterStaleResume() {
    if (shellIsOffline || !_startupServicesPrimed || !mounted) return;
    if (VideoPlayerScreenState.activeGlobalKey != null) return;
    if (!context.read<MultiServerProvider>().hasConnectedServers) return;
    appLogger.d('Refreshing content tabs after stale resume');
    unawaited(context.read<LibrariesProvider>().refresh());
    refreshContentTabs();
  }

  // ---------------------------------------------------------------------
  // Teardown

  /// Releases every duty's timers, listeners and global callbacks except the
  /// ones the host releases at their own point ([releaseWatchTogetherCallback],
  /// [releaseCompanionRemote], [detachDeepLinks], [setTvBackPassthrough]).
  void disposeShellDuties() {
    _disposeScreensaver();
    if (_bindingSettleListener != null) {
      _bindingSettleProfile?.removeListener(_bindingSettleListener!);
    }
    _serverStatusSub?.cancel();
    _startupSettleTimeout?.cancel();
    _startupSettleTimeout = null;
  }
}
