import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_identity.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_forms.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_screens.dart';
import 'package:plezy/ng/tv/onboarding/ng_plex_link.dart';
import 'package:plezy/ng/tv/onboarding/ng_profiles.dart';
import 'package:plezy/ng/tv/onboarding/ng_welcome.dart';

import '../kit/kit_board.dart';

void _none() {}

/// An id whose avatar tone is the board's tone [index] (the boards colour tiles by position).
String _toneId(String name, int index) {
  final want = NgKit.avatarTones[index % NgKit.avatarTones.length];
  for (var k = 0; ; k++) {
    final id = '$name-$k';
    if (ngAvatarTone(id) == want) return id;
  }
}

const _names = [
  ('Alex', 'Admin', false),
  ('Sam', null, true),
  ('Kids', 'Kids profile', false),
  ('Guest', null, false),
  ('Jordan', null, true),
  ('Taylor', null, false),
  ('Casey', null, true),
  ('Riley', 'Kids profile', false),
  ('Morgan', null, false),
  ('Robin', null, true),
  ('Jamie', null, false),
  ('Avery', null, false),
  ('Quinn', 'Kids profile', false),
  ('Drew', null, true),
  ('Parker', null, false),
  ('Rowan', null, false),
  ('Skyler', null, false),
  ('Devon', null, false),
];

List<NgProfileEntry> get _profiles => [
  for (var i = 0; i < _names.length; i++)
    NgProfileEntry(id: _toneId(_names[i].$1, i), name: _names[i].$1, subtitle: _names[i].$2, locked: _names[i].$3),
];

/// The board golden at 960 x 540, then `<name>-1200` on the app's 1200 x 675 canvas (the page must adapt: more
/// content, nothing stretched or pinned wrongly). [images] are decoded for real before each capture.
Future<void> _board(
  WidgetTester tester,
  String name,
  Widget page, {
  int minute = 30,
  List<ImageProvider> images = const [],
}) async {
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, minute);
  addTearDown(() => NgClock.debugNow = null);
  // Images are decoded for real before the page first asks for them (a load that starts inside the test's fake
  // async zone never finishes).
  await tester.pumpWidget(const SizedBox.shrink());
  final host = tester.element(find.byType(SizedBox));
  await tester.runAsync(() async {
    for (final image in images) {
      await precacheImage(image, host);
    }
  });
  for (final canvas in [null, ngWideCanvas]) {
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpBoard(tester, page, canvas: canvas ?? const Size(960, 540));
    // The brand mark is an asset image: decode it for real, then draw again.
    final context = tester.element(find.byKey(ngBoardKey));
    await tester.runAsync(() async {
      await precacheImage(const AssetImage('assets/pleazyng.webp'), context);
    });
    await tester.pumpAndSettle();
    await expectBoard(canvas == null ? name : '$name-1200');
  }
}

final _backdrop = FileImage(File('test/ng/fixtures/art-backdrop.jpg'));
final _avatars = [
  for (final i in [1, 2]) FileImage(File('test/ng/fixtures/art-avatar-$i.jpg')),
];

DateTime _at(int minute, Duration plus) => DateTime(2026, 12, 10, 20, minute).add(plus);

void main() {
  setUpAll(loadNgFonts);

  testWidgets('onb-01 welcome', (tester) async {
    await _board(
      tester,
      'onb-01-welcome',
      const NgWelcome(
        debugFocused: 0,
        version: 'Version 1.0',
        choices: [
          NgWelcomeChoice(
            kind: NgConnectKind.plex,
            label: 'Plex',
            caption: 'Sign in with a code or your phone’s camera',
            onPressed: _none,
          ),
          NgWelcomeChoice(
            kind: NgConnectKind.plexAddress,
            label: 'Plex server by address',
            caption: 'For a server you reach without a Plex account',
            onPressed: _none,
          ),
          NgWelcomeChoice(
            kind: NgConnectKind.mediaBrowser,
            label: 'Jellyfin or Emby',
            caption: 'Server address, then your name and password',
            onPressed: _none,
          ),
          NgWelcomeChoice(
            kind: NgConnectKind.files,
            label: 'Files on this TV or your network',
            caption: 'Folders, USB drives and shared folders',
            onPressed: _none,
          ),
        ],
      ),
    );
  });

  testWidgets('onb-02 plex link', (tester) async {
    await _board(
      tester,
      'onb-02-plex-link',
      NgPlexLink(
        code: 'K7QM',
        authUrl: 'https://plex.tv/link/?pin=K7QM',
        onNewCode: _none,
        onOtherWays: _none,
        expiresAt: _at(31, const Duration(minutes: 14, seconds: 32)),
        debugFocus: 1,
      ),
      minute: 31,
    );
  });

  testWidgets('onb-03 plex link expired', (tester) async {
    await _board(
      tester,
      'onb-03-plex-link-expired',
      const NgPlexLink(
        code: 'K7QM',
        authUrl: 'https://plex.tv/link/?pin=K7QM',
        onNewCode: _none,
        onOtherWays: _none,
        mode: NgPlexLinkMode.expired,
        debugFocus: 0,
      ),
      minute: 46,
    );
  });

  testWidgets('onb-04 plex link error', (tester) async {
    await _board(
      tester,
      'onb-04-plex-link-error',
      NgPlexLink(
        code: '',
        authUrl: '',
        onNewCode: _none,
        onOtherWays: _none,
        mode: NgPlexLinkMode.offline,
        onNetworkSettings: _none,
        onAddressInstead: _none,
        retryAt: _at(31, const Duration(seconds: 8)),
        debugFocus: 0,
      ),
      minute: 31,
    );
  });

  testWidgets('onb-05 finding servers', (tester) async {
    await _board(
      tester,
      'onb-05-finding-servers',
      const NgFindingServers(userName: 'Alex', onCancel: _none, debugFocus: true),
      minute: 33,
    );
  });

  testWidgets('onb-06 server picker', (tester) async {
    await _board(
      tester,
      'onb-06-server-picker',
      const NgServerPicker(
        userName: 'Alex',
        debugFocused: 0,
        onAddByAddress: _none,
        onOtherAccount: _none,
        servers: [
          NgServerEntry(
            name: 'Tower',
            caption: 'Yours · On this network',
            online: true,
            onPressed: _none,
            kind: 'Plex Media Server · on this network',
            libraries: [
              (icon: 'film', label: 'Movies', count: '1,678 movies'),
              (icon: 'tv', label: 'TV Shows', count: '212 shows'),
              (icon: 'music', label: 'Music', count: '4,120 albums'),
              (icon: 'live', label: 'Live TV', count: '86 channels'),
            ],
          ),
          NgServerEntry(name: 'Cabin', caption: 'Shared by Sam · Away from home', online: true, onPressed: _none),
          NgServerEntry(name: 'Garage NAS', caption: 'Yours · Last seen 3 days ago', online: false, onPressed: _none),
        ],
      ),
      minute: 33,
    );
  });

  testWidgets('onb-07 jellyfin keyboard', (tester) async {
    await _board(
      tester,
      'onb-07-jellyfin-keyboard',
      NgMediaBrowserForm(
        title: 'Connect Jellyfin or Emby',
        initialAddress: 'tower.loc',
        debugEditing: 0,
        onConnect: (a, u, p) async => null,
        onBack: _none,
        onQuickConnect: _none,
      ),
      minute: 36,
    );
  });

  testWidgets('onb-08 quick connect', (tester) async {
    await _board(
      tester,
      'onb-08-quick-connect',
      const NgQuickConnect(
        title: 'Connect Jellyfin or Emby',
        serverLine: 'tower.local:8096 · Jellyfin 10.10',
        code: '482913',
        onPasswordInstead: _none,
        onNewCode: _none,
        debugFocus: true,
      ),
      minute: 37,
    );
  });

  testWidgets('onb-09 plex by address', (tester) async {
    await _board(
      tester,
      'onb-09-plex-by-address',
      NgPlexByAddress(
        searching: true,
        debugFocused: 0,
        onConnect: (a, t) async => null,
        onBack: _none,
        found: const [
          NgFoundServer(name: 'Tower', caption: '192.168.1.20:32400 · Plex Media Server 1.42', onConnect: _none),
          NgFoundServer(name: 'Den Mini', caption: '192.168.1.44:32400 · Plex Media Server 1.41', onConnect: _none),
        ],
      ),
      minute: 38,
    );
  });

  testWidgets('onb-10 profiles', (tester) async {
    await _board(
      tester,
      'onb-10-profiles',
      NgProfilePicker(
        profiles: _profiles,
        serverName: 'Tower',
        onPick: (_) {},
        onManage: _none,
        onAdd: _none,
        debugFocused: 8,
      ),
      minute: 40,
    );
  });

  testWidgets('onb-10 profiles over real art', (tester) async {
    await _board(
      tester,
      'onb-10-profiles-art',
      NgProfilePicker(
        profiles: [
          for (final (i, p) in _profiles.indexed)
            i < 2
                ? NgProfileEntry(id: p.id, name: p.name, subtitle: p.subtitle, locked: p.locked, image: _avatars[i])
                : p,
        ],
        serverName: 'Tower',
        backdrop: _backdrop,
        onPick: (_) {},
        onManage: _none,
        onAdd: _none,
        debugFocused: 1,
      ),
      minute: 40,
      images: [_backdrop, ..._avatars],
    );
  });

  for (final wrong in [false, true]) {
    testWidgets('onb-1${wrong ? 2 : 1} pin', (tester) async {
      final sam = _profiles[1];
      await _board(
        tester,
        wrong ? 'onb-12-pin-wrong' : 'onb-11-pin',
        Stack(
          children: [
            NgProfilePicker(profiles: _profiles, onPick: (_) {}, onAdd: _none, debugFocused: -1),
            const Positioned.fill(child: ColoredBox(color: NgKit.panelDim)),
            NgPinPanel(
              profile: sam,
              check: (_) async => const NgPinResult.ok(),
              onDone: (_) {},
              debugFilled: wrong ? 0 : 2,
              debugWrong: wrong ? '2 tries left, then a 1 minute wait' : null,
              debugKey: wrong ? '1' : '7',
            ),
          ],
        ),
      );
    });
  }

  testWidgets('onb-13 starting', (tester) async {
    await _board(tester, 'onb-13-starting', const NgStarting(serverName: 'Tower'));
  });

  testWidgets('onb-14 connecting slow', (tester) async {
    await _board(
      tester,
      'onb-14-connecting-slow',
      const NgStarting(serverName: 'Tower', debugSlow: true, onSwitchServer: _none, onWatchDownloads: _none),
    );
  });

  testWidgets('onb-15 access gate', (tester) async {
    await _board(
      tester,
      'onb-15-access-gate',
      const NgAccessGate(
        body: 'Your 14-day trial has ended. One purchase unlocks every device on your store account.',
        price: r'$9.99',
        onUnlock: _none,
        onRestore: _none,
        onSupporterCode: _none,
        onReview: _none,
        debugFocused: 0,
      ),
    );
  });
}
