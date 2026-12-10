import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_headers.dart';
import 'package:plezy/ng/tv/kit/ng_identity.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/kit/ng_overlays.dart';
import 'package:plezy/ng/tv/kit/ng_progress.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';
import 'package:plezy/ng/tv/kit/ng_text_input.dart';
import 'package:plezy/ng/tv/kit/ng_value_dialogs.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import 'kit_board.dart';

const _foc = NgPartState.focus;
NgTokens get _t => NgTokens.tv;

Widget _text(String s, double size, double lh, Color c, {FontWeight w = FontWeight.w500, bool tabular = false}) => Text(
  s,
  softWrap: false,
  style: NgKit.text(size, lh, c, weight: w, tabular: tabular),
);

/// A stand-in poster (the boards use real art): warm gradient, radius 10, the card ring when focused.
class _Poster extends StatelessWidget {
  const _Poster({
    required this.width,
    required this.height,
    required this.seed,
    this.focused = false,
    this.dim = false,
  });

  final double width;
  final double height;
  final int seed;
  final bool focused;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    const tones = [Color(0xFF6A5330), Color(0xFF3F4E57), Color(0xFF5B3F45), Color(0xFF4A5240)];
    final card = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tones[seed % 4], Color.lerp(tones[seed % 4], const Color(0xFF0D0C0B), .6)!],
        ),
        border: focused ? Border.all(color: _t.accent, width: 4, strokeAlign: BorderSide.strokeAlignOutside) : null,
        boxShadow: focused ? NgKit.cardLift : null,
      ),
      foregroundDecoration: focused
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF121110), width: 1.5),
            )
          : null,
    );
    final scaled = focused ? Transform.scale(scale: 1.06, child: card) : card;
    return dim ? Opacity(opacity: .68, child: scaled) : scaled;
  }
}

/// Kit 9: QR and link code, avatar, profile tile, PIN (board kit-09).
Widget kit09() {
  final b = <Widget>[
    ...kitHead(
      'Kit 9 · QR and link code, avatar, profile tile, PIN',
      'Sign-in always offers both: the 4-character code for plex.tv/link and a QR. The QR tile is cream with a 4-module quiet zone.',
    ),
  ];
  b.add(kg(48, 86, 'Link code block'));
  b.add(at(48, 110, _text('On your phone or computer, go to', 13, 16, _t.textSecondary)));
  b.add(at(48, 128, _text('plex.tv/link', 26, 32, _t.textPrimary, w: FontWeight.w700)));
  b.add(at(48, 172, const NgCodeBoxes(code: 'K7QM', boxSize: Size(56, 68), gap: 8, fontSize: 44)));
  b.add(
    at(
      48,
      250,
      NgBusyLine(
        text: 'Waiting for you · new code in 14:32',
        size: 14,
        style: NgKit.text(12, 16, _t.textTertiary, weight: FontWeight.w500, tabular: true),
      ),
    ),
  );
  b.add(at(316, 196, _text('or', 13, 16, _t.textSecondary)));
  b.add(at(352, 110, const NgQrTile(data: 'https://plex.tv/link', size: 150)));
  b.add(kl(352, 268, 'Tile 150: code 114, quiet zone 4 modules'));
  b.add(
    kl(
      48,
      284,
      'Code characters 44/700 in 56 x 68 boxes, 8 apart. Letters and digits that look alike (0 O 1 I) are never used.',
    ),
  );
  b.add(kg(560, 86, 'Avatar'));
  for (final (s, x) in const [(22.0, 560.0), (32.0, 594.0), (52.0, 640.0), (96.0, 706.0)]) {
    b.add(at(x, 110 + (96 - s), NgAvatar(name: 'Alex', size: s, tone: NgKit.avatarTones[0])));
  }
  b.add(kl(560, 214, '22 rail · 32 rows · 52 people · 96 profile tile'));
  b.add(at(824, 110, NgAvatar(name: 'Sam', size: 80, tone: NgKit.avatarTones[2], badge: 'lock')));
  b.add(kl(824, 198, 'With a badge'));
  b.add(kl(560, 232, 'The profile’s own picture when it has one; else its initial'));
  b.add(kl(560, 246, 'on one of eight warm tones, picked by the profile’s id.'));
  b.add(kg(48, 312, 'Profile tile · 112 wide, avatar 96'));
  final tiles = <(NgProfileTileView, String)>[
    (NgProfileTileView(name: 'Alex', subtitle: 'Admin', tone: NgKit.avatarTones[0]), 'Rest'),
    (
      NgProfileTileView(
        name: 'Sam',
        subtitle: 'PIN',
        tone: NgKit.avatarTones[2],
        badge: 'lock',
        mode: NgProfileTileMode.focused,
      ),
      'Focused · locked',
    ),
    (NgProfileTileView(name: 'Kids', subtitle: 'Kids profile', tone: NgKit.avatarTones[4]), 'Kids'),
    (NgProfileTileView(name: 'Guest', subtitle: 'Signed in', tone: NgKit.avatarTones[3], badge: 'check'), 'Current'),
    (const NgProfileTileView(name: 'Add profile', add: true), 'Add'),
    (
      NgProfileTileView(
        name: 'Alex',
        subtitle: 'Switching…',
        tone: NgKit.avatarTones[0],
        mode: NgProfileTileMode.loading,
      ),
      'Loading: spinner, others dim',
    ),
  ];
  for (var i = 0; i < tiles.length; i++) {
    final x = 48 + i * 116.0;
    b.add(at(x, 338, tiles[i].$1));
    b.add(kl(x + 8, 492, tiles[i].$2));
  }
  b.add(kg(756, 312, 'PIN'));
  b.add(at(756, 338, const NgPinDots(filled: 2, size: 12, gap: 6)));
  b.add(at(842, 338, const NgPinDots(filled: 4, wrong: true, size: 12, gap: 6)));
  b.add(kl(756, 356, 'Entering'));
  b.add(kl(842, 356, 'Wrong'));
  b.add(at(756, 378, const NgPinPadView(focusedKey: '5', keySize: Size(44, 26), gap: 5)));
  b.add(kl(756, 296, 'Keys 56 x 40 on screen'));
  return board(b);
}

/// Kit 10: headers, hints, tooltips, scroll indicators (board kit-10).
Widget kit10() {
  final b = <Widget>[
    ...kitHead(
      'Kit 10 · Headers, hints, tooltips, scroll indicators',
      'How a screen says where you are, what a key does, and that there is more.',
    ),
  ];
  b.add(kg(48, 86, 'Headers'));
  b.add(at(48, 108, const NgPageTitle('Movies')));
  b.add(at(144, 119, _text('1,678 titles', 13, 18, _t.textTertiary, tabular: true)));
  b.add(kl(48, 144, 'Page title 26/32 with a quiet count'));
  b.add(at(48, 172, const NgRowTitle('Keep watching')));
  b.add(kl(48, 196, 'Row title 16/20'));
  b.add(at(210, 172, const NgRowTitle('Science fiction for you', count: '24')));
  b.add(kl(210, 196, 'With a count'));
  b.add(at(48, 226, const NgGroupLabel('Sort by')));
  b.add(kl(48, 246, 'Group label 12/600'));
  b.add(at(210, 220, const NgPanelTitle('Appearance')));
  b.add(kl(210, 250, 'Panel title 20/26'));
  b.add(kg(480, 86, 'Hints and tooltips'));
  b.add(at(480, 112, const NgKeyHints([('Back', 'closes')])));
  b.add(kl(480, 134, 'Key hint: one per sheet, bottom left'));
  b.add(at(720, 112, const NgKeyHints([('OK', 'chooses'), ('Hold OK', 'shows more')])));
  b.add(kl(720, 134, 'Two at most'));
  b.add(at(480, 166, const NgIconButtonView(icon: 'shuffle', name: 'Shuffle', state: _foc)));
  b.add(kl(540, 176, 'Name under a focused icon button: the only tooltip an icon needs'));
  b.add(at(480, 236, const NgPillView(label: 'Compare versions', icon: 'layers', state: _foc)));
  b.add(at(480, 284, const NgCoachTip('Every copy side by side')));
  b.add(kl(680, 240, 'Coach tip: shown once, the first time a new'));
  b.add(kl(680, 254, 'control is focused, for 4 s. It never covers'));
  b.add(kl(680, 268, 'the focused part.'));
  b.add(kg(48, 290, 'Scroll indicators'));
  for (var i = 0; i < 4; i++) {
    b.add(at(48 + i * 82.0, 316, _Poster(width: 72, height: 108, seed: i)));
  }
  b.add(
    at(
      300,
      312,
      Container(
        width: 80,
        height: 116,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0x00121110), Color(0x00121110), Color(0xFF121110)],
            stops: [0, .55, .56],
          ),
        ),
      ),
    ),
  );
  b.add(kl(48, 432, 'Rows: the next card peeks (at least 28 showing). No arrows.'));
  b.add(at(400, 316, const NgSurfaceBox(width: 190, height: 108, color: Color(0xFF181715), child: SizedBox())));
  for (final (i, t) in const [(0, 'Audio'), (1, 'Subtitles'), (2, 'Playback')]) {
    b.add(at(408, 322 + i * 34.0, NgRowView(label: t, small: true, width: 166)));
  }
  b.add(
    at(
      402,
      388,
      Container(
        width: 186,
        height: 34,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00181715), Color(0xFF181715)],
          ),
        ),
      ),
    ),
  );
  b.add(at(582, 326, const NgScrollThumb(height: 88, start: 0, fraction: .5)));
  b.add(kl(400, 432, 'Lists: 40 dp fade + a 3 dp thumb while moving'));
  b.add(at(620, 322, const NgPagerMarks(count: 6, current: 1)));
  b.add(kl(620, 336, 'Pager marks (hero)'));
  const letters = 'GHIJK';
  for (var i = 0; i < letters.length; i++) {
    final on = letters[i] == 'I';
    b.add(
      at(
        620 + i * 20.0,
        372,
        Container(
          width: 16,
          height: 16,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: on ? _t.currentFill : null),
          child: _text(letters[i], 11, 16, on ? _t.textPrimary : _t.textTertiary, w: FontWeight.w600),
        ),
      ),
    );
  }
  b.add(kl(620, 396, 'A to Z strip (library)'));
  b.add(at(770, 322, _text('12 of 48', 12, 16, _t.textSecondary, tabular: true)));
  b.add(kl(770, 342, 'Position text, for long'));
  b.add(kl(770, 356, 'grids without A to Z'));
  b.add(
    kl(
      48,
      462,
      'A list or grid never ends flush with the screen edge when there is more: the next row always shows at least 28 dp, or the fade is drawn.',
    ),
  );
  b.add(kl(48, 477, 'The thumb is not focusable and has no track ends; it fades 1.5 s after the last move.'));
  return board(b);
}

/// Kit 11: the focus model on every part (board kit-11).
Widget kit11() {
  final b = <Widget>[
    ...kitHead(
      'Kit 11 · The focus model on every part',
      'One ring on screen, always apricot #F2B48E. What changes is where the ring is drawn and whether the part grows.',
    ),
  ];
  final cells = <(String, Widget, String)>[
    ('Pill', const NgPillView(label: 'Trailer', icon: 'trailer', state: _foc), 'ring 2.5 outside · 1.05'),
    ('Icon button', const NgIconButtonView(icon: 'heart', name: '', state: _foc), 'ring 2.5 outside · 1.08'),
    (
      'Play tile',
      const NgPlayTileView(title: 'Play 4K', subtitle: 'HDR10 · Atmos 7.1', state: _foc),
      'ring 2.5 outside · 1.05',
    ),
    ('Tab', const NgTabView(label: 'Browse', focused: true), 'ring 2.5, radius 8 · 1.00'),
    ('Chip', const NgChipView(label: 'Unwatched', state: _foc), 'ring 2.5 outside · 1.00'),
    ('Key', const NgKeyView(size: Size(44, 33), label: 'n', state: _foc), 'ring 2.5 outside · 1.00'),
    (
      'Segment',
      const NgSegmentedView(options: ['Off', 'Auto'], chosen: 0, focusedIndex: 1),
      'ring on the segment · 1.00',
    ),
    (
      'List row',
      NgRowView(label: 'Poster size', state: _foc, width: 190, end: NgRowEnd.value('Large')),
      'ring 2.5 INSIDE · 1.00',
    ),
    (
      'Text field',
      const NgFieldView(text: '', mode: NgFieldMode.focused, placeholder: 'Name', width: 180),
      'ring 2.5 outside · 1.00',
    ),
    (
      'Slider (adjusting)',
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: NgSliderView(fraction: .6, width: 150, adjusting: true),
      ),
      'ring 3 on the knob',
    ),
    ('Stepper (adjusting)', const NgStepperView(value: '45 s', adjusting: true), 'ring 2.5 on the capsule'),
    ('Snackbar action', const NgPillView(label: 'Undo', small: true, state: _foc), 'ring 2.5 outside · 1.05'),
  ];
  for (var i = 0; i < cells.length; i++) {
    final r = i ~/ 4, c = i % 4;
    final x = 48 + c * 222.0, y = 88 + r * 110.0;
    b.add(kg(x, y, cells[i].$1));
    b.add(at(x + 4, y + 28, cells[i].$2));
    b.add(kl(x, r == 0 ? y + 92 : y + 76, cells[i].$3));
  }
  const y = 418.0;
  b.add(kg(48, y, 'Card'));
  for (var i = 0; i < 3; i++) {
    b.add(at(52 + i * 54.0, y + 24, _Poster(width: 40, height: 60, seed: i, focused: i == 1, dim: i != 1)));
  }
  b.add(kl(226, y + 30, 'ring 4 outside + 1.5 dark keyline · 1.06'));
  b.add(kl(226, y + 45, '(landscape 1.04); row-mates dim to 68%'));
  b.add(kg(492, y, 'Profile tile'));
  b.add(at(498, y + 30, NgAvatar(name: 'Sam', size: 52, tone: NgKit.avatarTones[2], ring: true)));
  b.add(kl(570, y + 30, 'ring 4 on the avatar · 1.06'));
  b.add(kl(570, y + 45, 'name turns t1 700'));
  b.add(kg(740, y, 'Never'));
  b.add(kl(740, y + 24, 'white, cream or solid fills'));
  b.add(kl(740, y + 39, 'a second ring, or a glow'));
  b.add(kl(740, y + 54, 'focus on a bare switch,'));
  b.add(kl(740, y + 69, 'checkbox or radio'));
  return board(b);
}

Widget _valueCard(double w, String title, Widget control, {bool hints = true, List<Widget> actions = const []}) =>
    NgDialogCard(
      title: title,
      width: w,
      actions: actions,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [control, if (hints) const NgValueHints()],
      ),
    );

/// Kit 12: value dialogs (board kit-12).
Widget kit12() {
  final b = <Widget>[
    ...kitHead(
      'Kit 12 · Value dialogs',
      'Small dialogs for one value. Same card as kit 5; the value control is in adjust mode from the start, so the arrows work at once.',
    ),
  ];
  b.add(at(48, 82, _valueCard(270, 'Skip forward', const NgNumberValueView(value: '30', unit: 'seconds'))));
  b.add(kl(60, 300, 'Number · Left / Right step by 5'));
  const swatches = [
    Color(0xFFF6EFE7), Color(0xFFF2E9A0), Color(0xFFF2B48E), Color(0xFFA9BFA3), //
    Color(0xFF9CC4E4), Color(0xFFE79AB0), Color(0xFFC9B6F0), Color(0xFFFFFFFF),
  ];
  // The board draws this label under the card.
  b.add(kl(354, 300, 'Colour · OK picks and closes'));
  b.add(
    at(
      342,
      82,
      _valueCard(
        280,
        'Subtitle colour',
        const NgSwatchesView(colors: swatches, chosen: 1, preview: 'Subtitle preview'),
      ),
    ),
  );
  b.add(
    at(646, 82, _valueCard(266, 'Release date', const NgDatePartsView(parts: ['March', '14', '2026'], focused: 1))),
  );
  b.add(kl(658, 300, 'Date · Up / Down change, Left / Right move'));
  b.add(
    at(
      48,
      324,
      _valueCard(
        270,
        'Button for “Skip intro”',
        const NgKeyRecorderView(ask: 'Press the button to use', waiting: 'Waiting 8 s · Back cancels'),
        hints: false,
      ),
    ),
  );
  b.add(kl(60, 456, 'Key recorder · the next key press is captured'));
  b.add(
    at(
      342,
      324,
      _valueCard(
        280,
        'Sign out of Tower?',
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SizedBox(
            height: 32,
            child: OverflowBox(
              maxWidth: 256,
              child: DecoratedBox(
                decoration: BoxDecoration(color: _t.restFill, borderRadius: BorderRadius.circular(8)),
                child: NgRowView(label: 'Also remove downloads', small: true, width: 256, end: NgRowEnd.toggle(false)),
              ),
            ),
          ),
        ),
        hints: false,
        actions: const [
          NgPillView(label: 'Stay signed in', state: _foc),
          NgPillView(label: 'Sign out', state: NgPartState(destructive: true)),
        ],
      ),
    ),
  );
  b.add(kl(354, 499, 'Confirm with a switch · Up from the pills reaches it'));
  b.add(at(646, 324, _valueCard(266, 'Rate Avatar', const NgRatingView(value: 4, label: '4 of 5'))));
  b.add(kl(658, 499, 'Rating · half steps; none = cleared'));
  return board(b);
}

void main() {
  setUpAll(loadNgFonts);

  testWidgets('kit-09 identity', (tester) async {
    await pumpBoard(tester, kit09());
    await expectBoard('kit-09-identity');
  });
  testWidgets('kit-10 headers, hints, scroll', (tester) async {
    await pumpBoard(tester, kit10());
    await expectBoard('kit-10-headers-hints-scroll');
  });
  testWidgets('kit-11 focus model', (tester) async {
    await pumpBoard(tester, kit11());
    await expectBoard('kit-11-focus-model');
  });
  testWidgets('kit-12 value dialogs', (tester) async {
    await pumpBoard(tester, kit12());
    await expectBoard('kit-12-value-dialogs');
  });
}
