import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_identity.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/ng/tv/onboarding/ng_profiles.dart';
import 'package:plezy/ng/tv/onboarding/ng_srv.dart';

import '../kit/kit_board.dart';

void _none() {}

/// An id whose avatar tone is the board's tone [index].
String _toneId(String name, int index) {
  for (var k = 0; ; k++) {
    if (ngAvatarTone('$name-$k') == NgKit.avatarTones[index]) return '$name-$k';
  }
}

Future<void> _board(WidgetTester tester, String name, Widget page, {int hour = 21, int minute = 4}) async {
  NgClock.debugNow = () => DateTime(2026, 12, 10, hour, minute);
  addTearDown(() => NgClock.debugNow = null);
  await pumpBoard(tester, page);
  final context = tester.element(find.byKey(ngBoardKey));
  await tester.runAsync(() => precacheImage(const AssetImage('assets/pleazyng.webp'), context));
  await tester.pumpAndSettle();
  await expectBoard(name);
}

void main() {
  setUpAll(loadNgFonts);

  testWidgets('srv-01 add connection', (tester) async {
    await _board(
      tester,
      'srv-01-add-connection',
      const NgAddConnection(
        profileName: 'Alex',
        onPlex: _none,
        onPlexAddress: _none,
        onMediaBrowser: _none,
        onLiveTv: _none,
        onFiles: _none,
        onBorrow: _none,
        borrowFrom: 'Sam or Guest',
      ),
    );
  });

  testWidgets('srv-02 add profile', (tester) async {
    await _board(
      tester,
      'srv-02-add-profile',
      NgNewProfile(
        initialName: 'Jordan',
        initialTone: 4,
        pinValue: 'Off',
        onPin: _none,
        initialConnections: const {'tower', 'family'},
        connections: const [
          NgConnectionEntry(id: 'tower', name: 'Tower', caption: 'Plex · signed in as Alex'),
          NgConnectionEntry(id: 'cabin', name: 'Cabin', caption: 'Plex · shared by Sam'),
          NgConnectionEntry(id: 'family', name: 'Family playlist', caption: 'Live TV'),
        ],
        onCreate: (_) {},
        onCancel: _none,
      ),
      minute: 5,
    );
  });

  testWidgets('srv-03 borrow connection', (tester) async {
    await _board(
      tester,
      'srv-03-borrow-connection',
      NgBorrowConnection(
        profileName: 'Alex',
        initial: const {'cabin'},
        librariesFor: (_) => 'Movies, TV Shows',
        onPickLibraries: (_) {},
        onSave: (_) {},
        onCancel: _none,
        connections: [
          NgConnectionEntry(
            id: 'cabin',
            name: 'Cabin',
            caption: 'From Sam · Plex · 2 libraries',
            ownerName: 'Sam',
            ownerId: _toneId('Sam', 1),
          ),
          NgConnectionEntry(
            id: 'den',
            name: 'Den',
            caption: 'From Sam · Jellyfin',
            ownerName: 'Sam',
            ownerId: _toneId('Sam', 1),
          ),
          NgConnectionEntry(
            id: 'sports',
            name: 'Sports guide',
            caption: 'From Guest · Live TV',
            ownerName: 'Guest',
            ownerId: _toneId('Guest', 3),
          ),
        ],
      ),
      minute: 6,
    );
  });

  testWidgets('srv-05 switching', (tester) async {
    await _board(
      tester,
      'srv-05-switching',
      NgSwitchingProfile(
        profile: NgProfileEntry(id: _toneId('Sam', 1), name: 'Sam'),
        fromName: 'Alex',
        onStay: _none,
      ),
    );
  });

  testWidgets('srv-06 household', (tester) async {
    await _board(
      tester,
      'srv-06-household',
      NgHouseholdSharing(
        sharing: true,
        onSharing: (_) {},
        tvName: 'Living room',
        onRename: _none,
        shareSettings: false,
        onShareSettings: (_) {},
        code: '5831',
        devices: const [
          NgHouseholdDevice(
            name: 'Bedroom TV',
            caption: 'Copied 4 profiles · today, 7:12 PM',
            inStep: true,
            onPressed: _none,
          ),
          NgHouseholdDevice(name: 'Kitchen tablet', caption: 'Asks for the code shown on this TV', onPressed: _none),
        ],
      ),
      minute: 8,
    );
  });
}
