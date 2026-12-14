import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_headers.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/kit/ng_overlays.dart';
import 'package:plezy/ng/tv/kit/ng_progress.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';
import 'package:plezy/ng/tv/kit/ng_states.dart';
import 'package:plezy/ng/tv/kit/ng_text_input.dart';
import 'package:plezy/ng/tv/kit/ng_transient.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import 'kit_board.dart';

const _foc = NgPartState.focus;

/// Kit 4: text input and the on-screen keyboard (board kit-04).
Widget kit04(TextEditingController controller) {
  final b = <Widget>[
    ...kitHead(
      'Kit 4 · Text input and the on-screen keyboard',
      'Forms use this keyboard. Search keeps the a to z panel from S2. Voice typing is the remote’s mic key, when the remote has one.',
    ),
  ];
  const x = 51.0, w = 267.0;
  final specs = <(String, Widget, double)>[
    (
      'Empty: placeholder in t3',
      const NgFieldView(text: '', label: 'Server address', placeholder: 'tower.local:8096', width: w),
      61,
    ),
    (
      'Focused. OK opens the keyboard',
      const NgFieldView(text: '', mode: NgFieldMode.focused, placeholder: 'tower.local:8096', width: w),
      40,
    ),
    (
      'Editing: apricot line, the ring is on a key',
      const NgFieldView(text: 'tower.loc', mode: NgFieldMode.editing, width: w),
      40,
    ),
    (
      'Error: coral line and a reason',
      const NgFieldView(
        text: 'towr.local',
        mode: NgFieldMode.error,
        message: 'No server answered. Check the address',
        width: w,
      ),
      61,
    ),
  ];
  var y = 84.0;
  for (final (label, field, hh) in specs) {
    b.add(at(x, y, field));
    b.add(kl(x, y + hh + 7, label));
    y += hh + 36;
  }
  const kx = 400.0;
  b.add(at(kx - 18, 84, const NgSurfaceBox(width: 530, height: 352, child: SizedBox())));
  b.add(at(kx, 98, const NgFieldView(text: 'tower.loc', mode: NgFieldMode.editing, width: 494)));
  b.add(
    at(
      kx,
      150,
      NgFormKeyboard(
        controller: controller,
        onDone: () {},
        onClose: () {},
        initialKey: 'c',
        shortcuts: const ['https://', 'http://', '.local', ':8096', ':8920', '.com'],
      ),
    ),
  );
  b.add(at(x, 448, const NgFieldView(text: 'hunter22', obscure: true, icon: 'lock', width: w)));
  b.add(kl(x, 495, 'Password: dots; “Show” is a key in the shortcut row'));
  b.add(at(kx - 18, 448, const NgFieldView(text: 'tower.local', mode: NgFieldMode.disabled, width: w)));
  b.add(kl(kx - 18, 495, 'Disabled'));
  b.add(kl(kx + 262, 448, 'Keys 44 x 33, pitch 50 x 39, radius 10.'));
  b.add(kl(kx + 262, 463, 'Back closes, text is kept. No Cancel.'));
  b.add(kl(kx + 262, 478, 'Shortcuts follow the server kind.'));
  return board(b);
}

/// Kit 5: dialogs (board kit-05).
Widget kit05() {
  final b = <Widget>[
    ...kitHead(
      'Kit 5 · Dialogs',
      'Four kinds. Left-aligned, the safe choice first and focused. Back always equals the safe choice. Width 420, radius 20, 24 padding.',
    ),
  ];
  b.add(
    at(
      48,
      82,
      const NgDialogCard(
        title: 'Exit PleazyNG?',
        actions: [
          NgPillView(label: 'Stay', state: _foc),
          NgPillView(label: 'Exit'),
        ],
      ),
    ),
  );
  b.add(kl(60, 266, 'Confirm · a question in the title, verbs on the buttons, no body unless it adds a fact'));
  b.add(
    at(
      492,
      82,
      const NgDialogCard(
        title: 'Delete Avatar from the server?',
        body: 'This deletes all 3 versions (71 GB) from Tower, for everyone. This cannot be undone.',
        actions: [
          NgPillView(label: 'Keep', state: _foc),
          NgPillView(label: 'Delete', icon: 'trash', state: NgPartState(destructive: true)),
        ],
      ),
    ),
  );
  b.add(kl(504, 266, 'Destructive confirm · says what and how much; focus starts on Keep'));
  b.add(
    at(
      48,
      292,
      NgDialogCard(
        title: 'When I press Play',
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SizedBox(
            height: 100,
            child: OverflowBox(
              maxWidth: 396,
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NgRowView(
                    label: 'Remember my last choice',
                    small: true,
                    current: true,
                    width: 396,
                    end: NgRowEnd.check(),
                  ),
                  const SizedBox(height: ngRowGap),
                  const NgRowView(label: 'Always the best copy', small: true, state: _foc, width: 396),
                  const SizedBox(height: ngRowGap),
                  const NgRowView(label: 'Ask every time', small: true, width: 396),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  b.add(kl(60, 482, 'Choice list · opens on the current choice; OK picks and closes. No buttons'));
  b.add(
    at(
      492,
      292,
      const NgDialogCard(
        title: 'Name this playlist',
        content: Padding(
          padding: EdgeInsets.only(top: 14),
          child: NgFieldView(text: 'Friday night', mode: NgFieldMode.focused, width: 372),
        ),
        actions: [
          NgPillView(label: 'Save'),
          NgPillView(label: 'Cancel'),
        ],
      ),
    ),
  );
  b.add(kl(504, 482, 'Input · opens on the field; OK brings up the keyboard (kit 4)'));
  b.add(
    kl(
      48,
      499,
      'Opaque #1C1A18 over a .58 dim. One dialog at a time. Title 20/26, body 14/20 up to 3 lines, at most 3 pills, 18 apart.',
    ),
  );
  return board(b);
}

/// Kit 6: picker sheet and side panel (board kit-06).
Widget kit06() {
  final b = <Widget>[
    ...kitHead(
      'Kit 6 · Picker sheet and side panel',
      'Both float on the right, 36 from the screen edge so their rows end on the safe line. Radius 20. Back closes and returns focus to the opener.',
    ),
  ];
  b.add(at(48, 84, const NgSurfaceBox(width: 300, height: 388, child: SizedBox())));
  b.add(at(72, 100, const NgPanelTitle('Poster size')));
  const opts = [('Compact', '9 across'), ('Comfortable', '8 across'), ('Large', '6 across')];
  var y = 140.0;
  for (var i = 0; i < opts.length; i++) {
    b.add(
      at(
        60,
        y,
        NgRowView(
          label: opts[i].$1,
          caption: opts[i].$2,
          current: i == 1,
          state: i == 2 ? _foc : NgPartState.rest,
          width: 276,
          end: i == 1 ? NgRowEnd.check() : null,
        ),
      ),
    );
    y += 56;
  }
  b.add(at(72, 440, const NgKeyHints([('Back', 'closes')])));
  b.add(kl(48, 480, 'Picker sheet · 300 wide. One list, one choice.'));
  b.add(kl(48, 494, 'OK picks, the sheet closes, the row shows the new value.'));
  const px = 384.0;
  b.add(at(px, 84, const NgSurfaceBox(width: 340, height: 388, child: SizedBox())));
  b.add(at(px + 24, 100, const NgPanelTitle('Sort & filter')));
  b.add(at(px + 24, 138, const NgGroupLabel('Sort by')));
  b.add(at(px + 12, 158, NgRowView(label: 'Title', small: true, current: true, width: 316, end: NgRowEnd.check())));
  b.add(at(px + 12, 192, const NgRowView(label: 'Date added', small: true, state: _foc, width: 316)));
  b.add(at(px + 12, 226, const NgRowView(label: 'Release date', small: true, width: 316)));
  b.add(at(px + 24, 270, const NgGroupLabel('Show only')));
  b.add(at(px + 12, 290, NgRowView(label: 'Unwatched', small: true, width: 316, end: NgRowEnd.checkbox(true))));
  b.add(at(px + 12, 324, NgRowView(label: '4K', small: true, width: 316, end: NgRowEnd.checkbox(false))));
  b.add(at(px + 12, 358, NgRowView(label: 'Genre', small: true, width: 316, end: NgRowEnd.value('Any'))));
  b.add(at(px + 12, 392, NgRowView(label: 'Year', small: true, width: 316, end: NgRowEnd.value('Any'))));
  b.add(at(px + 332, 140, const NgScrollThumb(height: 280, start: 0, fraction: .7)));
  b.add(
    at(
      px + 1,
      412,
      Container(
        width: 338,
        height: 59,
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(19)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x001C1A18), NgKit.dialogSurface],
            stops: [0, .6],
          ),
        ),
      ),
    ),
  );
  b.add(at(px + 24, 440, const NgKeyHints([('Back', 'closes')])));
  b.add(kl(px, 480, 'Side panel · 340 wide (500 with two columns, as More).'));
  b.add(kl(px, 494, 'Changes apply at once; the page behind updates live.'));
  const notes = [
    'Rows 32 tall at a 34 pitch,',
    'radius 8, ring inside (S2).',
    '',
    'Group labels 12/600 t3,',
    '20 above their rows.',
    '', //
    'A list longer than the sheet',
    'fades out over the last 40',
    'and shows a 3 dp scroll thumb',
    'while it moves.',
    '', //
    'Over art: glass .94 (one',
    'blur per screen). Over the',
    'plain page or video: fully',
    'opaque #1C1A18 / #171513.',
    '', //
    'In: 250 ms, 24 dp slide', 'from the right. Page dim .38.',
  ];
  for (var i = 0; i < notes.length; i++) {
    b.add(kl(752, 100 + i * 15.0, notes[i]));
  }
  return board(b);
}

/// A toast centred on [cx] with its top at [y].
Widget _toastAt(double cx, double y, Widget toast) => Positioned(
  left: cx - 300,
  width: 600,
  top: y,
  child: Center(child: toast),
);

/// Kit 7: bottom sheet, toasts, snackbars, banners (board kit-07).
Widget kit07() {
  final b = <Widget>[
    ...kitHead(
      'Kit 7 · Bottom sheet, toasts, snackbars, banners',
      'Transient parts. A toast never takes focus. A snackbar has one action and takes focus on it for 6 seconds.',
    ),
  ];
  b.add(kg(48, 86, 'Toast · 40 tall, bottom centre, 4 s'));
  b.add(_toastAt(140, 108, const NgToastView(text: 'Added to watchlist', icon: 'check', kind: NgToastKind.done)));
  b.add(_toastAt(372, 108, const NgToastView(text: 'Subtitles: English (SDH)', icon: 'sub')));
  b.add(_toastAt(600, 108, const NgToastView(text: 'Couldn’t reach Tower', icon: 'alert', kind: NgToastKind.error)));
  b.add(
    _toastAt(812, 108, const NgToastView(text: 'Downloading · 2 items', icon: 'download', kind: NgToastKind.progress)),
  );
  b.add(
    kl(
      48,
      156,
      'Done (sage tick) · Neutral · Error (coral alert, 6 s) · Progress. One line, at most 44 characters. A new toast replaces the old one.',
    ),
  );
  b.add(kg(48, 186, 'Snackbar · a toast with one action'));
  b.add(_toastAt(192, 208, const NgToastView(text: 'Removed from Keep watching', action: 'Undo', actionFocused: true)));
  b.add(_toastAt(560, 208, const NgToastView(text: 'Removed from Keep watching', action: 'Undo')));
  b.add(kl(48, 256, 'Focus lands on the action (OK is ignored for the first 400 ms).'));
  b.add(kl(420, 256, 'After any arrow key, Back or 6 s: focus goes back to where it was, the bar fades.'));
  b.add(kg(48, 286, 'Banner · inside the page, under the title; stays until fixed'));
  b.add(
    at(
      48,
      308,
      const NgBannerView(
        strong: 'Tower needs you to sign in again',
        text: '',
        action: 'Sign in',
        actionState: _foc,
        width: 420,
      ),
    ),
  );
  b.add(
    at(
      492,
      308,
      const NgBannerView(
        strong: 'You’re offline.',
        text: 'Showing downloads only',
        icon: 'wifi-off',
        action: 'Reconnect',
        width: 420,
      ),
    ),
  );
  b.add(
    kl(
      48,
      356,
      'Warning and offline both use the amber icon; the first has its action focused. One banner per page; it is the first stop when you press Up from the content.',
    ),
  );
  b.add(kg(48, 384, 'Bottom sheet · 36 from the sides, 14 from the bottom, radius 20, up to 260 tall'));
  b.add(at(48, 406, const NgSurfaceBox(width: 864, height: 104, child: SizedBox())));
  b.add(at(72, 418, const NgPanelTitle('Playback speed', size: 16, lineHeight: 20)));
  const speeds = ['0.5×', '0.75×', '1×', '1.25×', '1.5×', '2×'];
  b.add(
    at(
      72,
      452,
      Row(
        children: [
          for (final s in speeds) ...[
            NgChipView(
              label: s,
              state: NgPartState(chosen: s == '1×', focused: s == '1.25×'),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    ),
  );
  b.add(at(72, 484, const NgKeyHints([('Back', 'closes')])));
  return board(b);
}

/// Kit 8: progress, skeletons, empty / error / offline (board kit-08).
Widget kit08() {
  final t = NgTokens.tv;
  final b = <Widget>[
    ...kitHead(
      'Kit 8 · Progress, skeletons, empty / error / offline',
      'Cached content shows first; a skeleton only appears on a cold start. State blocks are left-aligned at the content edge, never centred.',
    ),
  ];
  b.add(kg(48, 86, 'Spinner'));
  b.add(at(48, 112, const NgSpinner(size: 20)));
  b.add(at(92, 108, const NgSpinner(size: 28)));
  b.add(at(146, 100, const NgSpinner(size: 44)));
  b.add(kl(48, 154, '20 in rows · 28 in pills and tiles · 44 full page'));
  b.add(kg(300, 86, 'Progress bar · 4 tall'));
  b.add(at(300, 112, const SizedBox(width: 220, child: NgBar(fraction: .38))));
  b.add(kl(300, 126, 'Known: “Downloading 38% · 1.2 GB of 3.1 GB”'));
  b.add(at(300, 150, const SizedBox(width: 220, child: NgIndeterminateBar(frozenStart: .3))));
  b.add(kl(300, 164, 'Unknown length: a 28% bar travelling, 1.2 s'));
  b.add(kg(600, 86, 'In a pill or row'));
  b.add(at(600, 106, const NgPillView(label: 'Signing in…', busy: true, state: NgPartState.off)));
  b.add(at(740, 108, NgRowView(label: 'Checking…', small: true, width: 172, end: NgRowEnd.spinner())));
  b.add(kl(600, 154, 'The control keeps its size; its label says what is happening'));
  b.add(kg(48, 186, 'Skeleton · warm tone, same shapes as the real parts, at most two rows'));
  for (var i = 0; i < 5; i++) {
    b.add(at(48 + i * 88.0, 210, const NgSkeleton(width: 76, height: 114)));
  }
  b.add(at(504, 210, const NgSkeleton(width: 176, height: 99, radius: 12)));
  b.add(at(504, 318, const NgSkeleton.text(width: 120)));
  b.add(at(504, 334, const NgSkeleton.text(width: 80)));
  for (var i = 0; i < 3; i++) {
    b.add(at(700, 210 + i * 44.0, const NgSkeleton(width: 212, height: 40, radius: 12)));
  }
  b.add(kl(48, 332, 'Poster cards'));
  b.add(kl(504, 350, 'Landscape card, two text bars'));
  b.add(kl(700, 346, 'List rows'));
  b.add(kl(48, 346, 'Not grey: #201C19 with a soft #2A2420 band drifting'));
  b.add(kl(48, 360, 'across every 1.6 s (still with Reduce motion).'));
  b.add(
    at(
      48,
      376,
      const NgStateBlock(
        compact: true,
        width: 250,
        icon: 'empty',
        title: 'Nothing in your watchlist yet',
        body: 'Add a movie or show with the\nWatchlist button.',
      ),
    ),
  );
  b.add(
    at(
      342,
      376,
      const NgStateBlock(
        compact: true,
        width: 250,
        kind: NgStateKind.error,
        icon: 'alert',
        title: 'Couldn’t load this row',
        body: 'Tower didn’t answer in time.',
      ),
    ),
  );
  b.add(
    at(
      636,
      376,
      const NgStateBlock(
        compact: true,
        width: 250,
        kind: NgStateKind.offline,
        icon: 'wifi-off',
        title: 'You’re offline',
        body: 'Downloads still play.',
      ),
    ),
  );
  b.add(
    kl(
      48,
      496,
      'Empty (neutral) · Error (coral) · Offline (amber). Icon, plain title, one sentence, then up to two pills. Full size on the state boards.',
    ),
  );
  assert(t.accent.a > 0);
  return board(b);
}

void main() {
  setUpAll(loadNgFonts);

  testWidgets('kit-04 text input', (tester) async {
    final controller = TextEditingController(text: 'tower.loc');
    addTearDown(controller.dispose);
    await pumpBoard(tester, kit04(controller));
    await expectBoard('kit-04-text-input');
  });
  testWidgets('kit-05 dialogs', (tester) async {
    await pumpBoard(tester, kit05());
    await expectBoard('kit-05-dialogs');
  });
  testWidgets('kit-06 sheets', (tester) async {
    await pumpBoard(tester, kit06());
    await expectBoard('kit-06-sheets');
  });
  testWidgets('kit-07 transient', (tester) async {
    await pumpBoard(tester, kit07());
    await expectBoard('kit-07-transient');
  });
  testWidgets('kit-08 progress and states', (tester) async {
    await pumpBoard(tester, kit08());
    await expectBoard('kit-08-progress-states');
  });
}
