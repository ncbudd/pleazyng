import 'package:flutter/widgets.dart';

import '../media/media_backend.dart';
import '../profiles/profile.dart';

/// Whole-screen replacements for the TV front end, one builder per Keith screen.
///
/// Each screen keeps its state and logic; its build hands the hook what it would have drawn (data, busy and error
/// state, and its own methods as callbacks) and draws the hook's widget instead when one comes back. Null builders
/// (and a null [UiHooks.tvScreens]) keep every screen exactly as it was.
@immutable
class TvScreenHooks {
  const TvScreenHooks({
    this.profilePicker,
    this.profileSwitching,
    this.addConnection,
    this.addPlexAccount,
    this.addDirectPlex,
    this.addMediaBrowser,
    this.addLocalProfile,
    this.borrowConnection,
    this.listPage,
    this.accessGate,
    this.starting,
  });

  final Widget? Function(BuildContext context, TvProfilePickerRequest request)? profilePicker;

  /// The full-screen "switching profile" cover (Keith's ProfileSwitchingOverlay).
  final Widget? Function(BuildContext context, TvProfileSwitchingRequest request)? profileSwitching;
  final Widget? Function(BuildContext context, TvAddConnectionRequest request)? addConnection;
  final Widget? Function(BuildContext context, TvAddPlexAccountRequest request)? addPlexAccount;
  final Widget? Function(BuildContext context, TvAddDirectPlexRequest request)? addDirectPlex;
  final Widget? Function(BuildContext context, TvAddMediaBrowserRequest request)? addMediaBrowser;
  final Widget? Function(BuildContext context, TvAddLocalProfileRequest request)? addLocalProfile;
  final Widget? Function(BuildContext context, TvBorrowConnectionRequest request)? borrowConnection;

  /// A plain page of grouped rows (household setup and other hubs).
  final Widget? Function(BuildContext context, TvListPageRequest request)? listPage;
  final Widget? Function(BuildContext context, TvAccessGateRequest request)? accessGate;

  /// The first screen while saved connections come up (Keith's SetupScreen).
  final Widget? Function(BuildContext context, TvStartingRequest request)? starting;
}

/// Who's watching: every profile, the active one, and the screen's actions.
@immutable
class TvProfilePickerRequest {
  const TvProfilePickerRequest({
    required this.profiles,
    required this.activeId,
    required this.loading,
    required this.switching,
    required this.requireSelection,
    required this.avatarUrlFor,
    required this.onPick,
    required this.onAdd,
    required this.onManage,
    required this.onShowLink,
    required this.onDelete,
    required this.onSignOut,
  });

  final List<Profile> profiles;
  final String? activeId;
  final bool loading;

  /// A switch is running (the screen covers itself until it is done).
  final bool switching;

  /// First run: a profile must be chosen; Back leaves the app.
  final bool requireSelection;
  final String? Function(String profileId) avatarUrlFor;
  final void Function(Profile profile) onPick;
  final VoidCallback onAdd;
  final void Function(Profile profile) onManage;
  final void Function(Profile profile) onShowLink;

  /// Local profiles only.
  final void Function(Profile profile) onDelete;

  /// Plex Home profiles with a parent account only.
  final void Function(Profile profile) onSignOut;
}

@immutable
class TvProfileSwitchingRequest {
  const TvProfileSwitchingRequest({this.profile, this.avatarUrl});

  /// The profile being switched to, when the screen knows it.
  final Profile? profile;
  final String? avatarUrl;
}

enum TvConnectionKind { plexAccount, plexAddress, jellyfin, emby, liveTv, borrow }

/// One way to add a connection.
@immutable
class TvConnectionOption {
  const TvConnectionOption({required this.kind, required this.title, required this.subtitle, required this.open});

  final TvConnectionKind kind;
  final String title;
  final String subtitle;
  final VoidCallback open;
}

@immutable
class TvAddConnectionRequest {
  const TvAddConnectionRequest({required this.title, required this.options, this.profileName});

  final String title;
  final String? profileName;
  final List<TvConnectionOption> options;
}

/// Adding a Plex account: the PIN flow widget (its waits come back through the Plex wait hook) and the busy state
/// after the code was accepted.
@immutable
class TvAddPlexAccountRequest {
  const TvAddPlexAccountRequest({required this.flow, required this.busy, this.error});

  /// Builds the flow; [idle] draws it when no code is running (after Back on the code page).
  final Widget Function({Widget Function(BuildContext context, VoidCallback startQr)? idle}) flow;
  final bool busy;
  final String? error;
}

/// A server found on the network.
@immutable
class TvFoundServer {
  const TvFoundServer({required this.name, required this.caption, required this.onUse});

  final String name;
  final String caption;
  final VoidCallback onUse;
}

@immutable
class TvAddDirectPlexRequest {
  const TvAddDirectPlexRequest({
    required this.title,
    required this.address,
    required this.token,
    required this.found,
    required this.searching,
    required this.busy,
    required this.onConnect,
    this.error,
    this.serverName,
    this.needsToken = false,
  });

  final String title;
  final TextEditingController address;
  final TextEditingController token;
  final List<TvFoundServer> found;
  final bool searching;
  final bool busy;
  final String? error;

  /// Set once the address answered.
  final String? serverName;
  final bool needsToken;
  final VoidCallback onConnect;
}

@immutable
class TvAddMediaBrowserRequest {
  const TvAddMediaBrowserRequest({
    required this.product,
    required this.address,
    required this.username,
    required this.password,
    required this.found,
    required this.searching,
    required this.busy,
    required this.onFindServer,
    required this.onSignIn,
    required this.onChangeServer,
    this.serverLine,
    this.error,
    this.onQuickConnect,
    this.quickConnectCode,
    this.onCancelQuickConnect,
  });

  /// "Jellyfin" or "Emby".
  final String product;
  final TextEditingController address;
  final TextEditingController username;
  final TextEditingController password;
  final List<TvFoundServer> found;
  final bool searching;
  final bool busy;
  final String? error;

  /// "tower.local:8096 · Jellyfin 10.10" once the address answered; null before.
  final String? serverLine;
  final VoidCallback onFindServer;
  final VoidCallback onSignIn;
  final VoidCallback onChangeServer;

  /// Null when the server has Quick Connect off (or the product has none).
  final VoidCallback? onQuickConnect;
  final String? quickConnectCode;
  final VoidCallback? onCancelQuickConnect;
}

@immutable
class TvAddLocalProfileRequest {
  const TvAddLocalProfileRequest({
    required this.name,
    required this.hasPin,
    required this.busy,
    required this.onSetPin,
    required this.onClearPin,
    required this.onCreate,
    required this.onCancel,
  });

  final TextEditingController name;
  final bool hasPin;
  final bool busy;
  final VoidCallback onSetPin;
  final VoidCallback onClearPin;
  final VoidCallback onCreate;
  final VoidCallback onCancel;
}

/// A connection another profile can lend.
@immutable
class TvBorrowCandidate {
  const TvBorrowCandidate({
    required this.ownerName,
    required this.ownerId,
    required this.label,
    required this.backend,
    required this.onBorrow,
  });

  final String ownerName;
  final String ownerId;
  final String label;
  final MediaBackend backend;
  final VoidCallback onBorrow;
}

@immutable
class TvBorrowConnectionRequest {
  const TvBorrowConnectionRequest({
    required this.profileName,
    required this.loading,
    required this.failed,
    required this.busy,
    required this.candidates,
    required this.onRetry,
  });

  final String profileName;
  final bool loading;
  final bool failed;
  final bool busy;
  final List<TvBorrowCandidate> candidates;
  final VoidCallback onRetry;
}

/// One row of a list page. [icon] names a glyph of the TV front end ("server", "folder", "alert").
@immutable
class TvListRow {
  const TvListRow({
    required this.icon,
    required this.label,
    this.caption,
    this.value,
    this.onPressed,
    this.warn = false,
  });

  final String icon;
  final String label;
  final String? caption;
  final String? value;

  /// Null: an information row, not focusable.
  final VoidCallback? onPressed;
  final bool warn;
}

@immutable
class TvListSection {
  const TvListSection({required this.rows, this.label});

  final String? label;
  final List<TvListRow> rows;
}

@immutable
class TvListPageRequest {
  const TvListPageRequest({required this.name, required this.title, required this.sections, this.sub});

  /// The surface name (for the legacy detector and tests).
  final String name;
  final String title;
  final String? sub;
  final List<TvListSection> sections;
}

/// The access gate: still loading, or the offer. Null callbacks are unavailable right now (busy, no price yet).
@immutable
class TvAccessGateRequest {
  const TvAccessGateRequest({
    required this.loading,
    this.trialEnded = false,
    this.description = '',
    this.error,
    this.note,
    this.price,
    this.offerTrial = false,
    this.onTrial,
    this.onBuy,
    this.onRetryPrice,
    this.onRestore,
    this.onRecoveryCode,
  });

  final bool loading;
  final bool trialEnded;
  final String description;
  final String? error;

  /// "Purchase pending" and similar.
  final String? note;
  final String? price;
  final bool offerTrial;
  final VoidCallback? onTrial;
  final VoidCallback? onBuy;

  /// Set when the price failed to load (shown in place of buying).
  final VoidCallback? onRetryPrice;
  final VoidCallback? onRestore;

  /// LG builds: restore with a recovery code.
  final VoidCallback? onRecoveryCode;
}

/// Starting up: the status line and each saved server's state (null: still trying).
@immutable
class TvStartingRequest {
  const TvStartingRequest({required this.status, required this.servers, this.onWatchDownloads});

  final String status;
  final List<({String name, bool? connected})> servers;

  /// Go offline and watch downloads.
  final VoidCallback? onWatchDownloads;
}
