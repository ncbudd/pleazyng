import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_glyph.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';

import 'kit_board.dart';

const _rest = NgPartState.rest;
const _foc = NgPartState.focus;
const _prs = NgPartState(pressed: true);
const _dis = NgPartState.off;

/// Kit 1: buttons, tiles, tabs, chips (board kit-01).
Widget kit01() {
  final b = <Widget>[
    ...kitHead(
      'Kit 1 · Buttons, tiles, tabs, chips',
      'One shape per job. Focus is always the apricot ring over an apricot tint; pressed is the frame while OK is held.',
    ),
  ];
  b.add(kg(48, 86, 'Action pill · 36 tall, radius full'));
  final tw1 = pw('Trailer', icon: true);
  b.addAll(
    flow(110, [
      (const NgPillView(label: 'Trailer', icon: 'trailer'), tw1, 'Rest', null),
      (const NgPillView(label: 'Trailer', icon: 'trailer', state: _foc), tw1, 'Focused · 1.05', null),
      (const NgPillView(label: 'Trailer', icon: 'trailer', state: _prs), tw1, 'Pressed · 1.00', null),
      (const NgPillView(label: 'Trailer', icon: 'trailer', state: _dis), tw1, 'Disabled (skipped)', null),
      (
        const NgPillView(label: 'Watched', icon: 'check', iconColor: NgKit.done, state: NgPartState(chosen: true)),
        pw('Watched', icon: true),
        'Chosen',
        null,
      ),
      (
        const NgPillView(label: 'Delete', icon: 'trash', state: NgPartState(destructive: true)),
        pw('Delete', icon: true),
        'Destructive',
        null,
      ),
      (
        const NgPillView(label: 'Delete', icon: 'trash', state: NgPartState(destructive: true, focused: true)),
        pw('Delete', icon: true),
        'Destructive focused',
        null,
      ),
      (const NgPillView(label: 'Undo', small: true), 60, 'Small · 30', 30),
    ], gap: 13),
  );
  b.add(kg(48, 176, 'Icon button · 36 circle (transport 40, Play 48)'));
  b.addAll(
    flow(200, [
      (const NgIconButtonView(icon: 'heart', name: 'Favorite'), 36, 'Rest', null),
      (const NgIconButtonView(icon: 'heart', name: 'Favorite', state: _foc), 48, 'Focused · name shows', 56),
      (const NgIconButtonView(icon: 'heart', name: 'Favorite', state: _prs), 36, 'Pressed', null),
      (const NgIconButtonView(icon: 'heart', name: 'Favorite', state: _dis), 36, 'Disabled', null),
      (const NgIconButtonView(icon: 'shuffle', name: 'Shuffle on', on: true), 36, 'Toggled on', null),
      (const NgIconButtonView(icon: 'shuffle', name: 'Shuffle on', on: true, state: _foc), 48, 'On and focused', 56),
    ], gap: 44),
  );
  b.add(kg(48, 286, 'Play tile · 184 x 56, radius 16'));
  b.addAll(
    flow(
      310,
      [
        (const NgPlayTileView(title: 'Play 4K', subtitle: 'HDR10 · Atmos 7.1'), 184, 'Rest', null),
        (
          const NgPlayTileView(title: 'Resume 4K', subtitle: 'HDR10 · Atmos 7.1', state: _foc, resume: .45),
          184,
          'Focused, with resume bar',
          null,
        ),
        (const NgPlayTileView(title: 'Play 4K', subtitle: 'HDR10 · Atmos 7.1', state: _prs), 184, 'Pressed', null),
        (
          const NgPlayTileView(title: 'Play 3D', subtitle: 'Needs 3D TV', stereo3d: true),
          184,
          '3D (always last)',
          null,
        ),
      ],
      gap: 28,
      h: 56,
    ),
  );
  b.add(kg(48, 400, 'Tab'));
  b.add(
    at(
      42,
      422,
      const Row(
        children: [
          NgTabView(label: 'Recommended', chosen: true),
          SizedBox(width: 16),
          NgTabView(label: 'Browse', focused: true),
          SizedBox(width: 16),
          NgTabView(label: 'Collections'),
        ],
      ),
    ),
  );
  b.add(kl(48, 460, 'Chosen (bar) · Focused · Rest'));
  b.add(kg(372, 400, 'Segmented choice · 32 tall'));
  b.add(at(372, 422, const NgSegmentedView(options: ['Off', 'Auto', 'Always'], chosen: 1)));
  b.add(kl(372, 462, 'Rest, Auto chosen'));
  b.add(at(552, 422, const NgSegmentedView(options: ['Off', 'Auto', 'Always'], chosen: 1, focusedIndex: 2)));
  b.add(kl(552, 462, 'Focus on a segment'));
  b.add(at(732, 422, const NgSegmentedView(options: ['Off', 'Auto', 'Always'], chosen: 1, disabled: true)));
  b.add(kl(732, 462, 'Disabled'));
  b.add(
    kl(
      48,
      492,
      'Pills never fill with white, cream or solid apricot. A disabled pill is skipped by the D-pad; a disabled list row is not (kit 2).',
    ),
  );
  return board(b);
}

/// Kit 2: list rows (board kit-02).
Widget kit02() {
  final b = <Widget>[
    ...kitHead(
      'Kit 2 · List rows',
      '40 tall, 54 with a second line, radius 12, 2 apart. The ring is drawn inside the row. Focus is on the row, never on the control inside it.',
    ),
  ];
  const w = 276.0;
  final cols = [(48.0, 'Rest', _rest), (342.0, 'Focused', _foc), (636.0, 'Disabled', _dis)];
  final kinds = <(Widget Function(NgPartState s), double)>[
    ((s) => NgRowView(label: 'Sign out', state: s, width: w), 40),
    ((s) => NgRowView(label: 'Poster size', state: s, width: w, end: NgRowEnd.value('Comfortable')), 40),
    (
      (s) => NgRowView(
        label: 'Title logos',
        caption: 'Logo art where the server has one',
        state: s,
        width: w,
        end: NgRowEnd.toggle(!s.disabled),
      ),
      54,
    ),
    ((s) => NgRowView(label: 'Movies', icon: 'film', state: s, width: w, end: NgRowEnd.checkbox(true)), 40),
    ((s) => NgRowView(label: 'English', state: s, width: w, end: NgRowEnd.radio(true)), 40),
    (
      (s) => NgRowView(
        label: 'Server address',
        state: s,
        width: w,
        error: s.disabled ? null : 'Couldn’t reach tower.local',
        caption: s.disabled ? 'Not available offline' : null,
        end: NgRowEnd.chevron(),
      ),
      54,
    ),
    (
      (s) => NgRowView(
        label: 'Delete profile',
        icon: 'trash',
        state: s.copyWith(destructive: !s.disabled),
        width: w,
      ),
      40,
    ),
  ];
  for (final (x, label, _) in cols) {
    b.add(kg(x + 12, 84, label));
  }
  var y = 104.0;
  for (final (k, hh) in kinds) {
    for (final (x, _, s) in cols) {
      b.add(at(x, y, k(s)));
    }
    y += hh + 4;
  }
  b.add(
    kl(
      48,
      y + 4,
      'A disabled row stays focusable (ring at .45, no tint) so its second line can say why. Pressed: the tint deepens to .44 while OK is held. An error line replaces the value.',
    ),
  );
  b.add(at(636, y + 24, NgRowView(label: 'Pressed row', state: _prs, width: w, end: NgRowEnd.value('Comfortable'))));
  b.add(at(342, y + 24, NgRowView(label: 'Chosen in a list', current: true, width: w, end: NgRowEnd.check())));
  b.add(
    at(
      48,
      y + 24,
      NgRowView(
        label: 'Disabled, focused',
        state: const NgPartState(disabled: true, focused: true),
        width: w,
        end: NgRowEnd.value('Off'),
      ),
    ),
  );
  return board(b);
}

Widget _sliderEnd(double f, String v, {bool adjusting = false}) =>
    NgSliderEnd(fraction: f, value: v, adjusting: adjusting);

/// Kit 3: switch, checkbox, radio, slider, stepper (board kit-03).
Widget kit03() {
  final b = <Widget>[
    ...kitHead(
      'Kit 3 · Switch, checkbox, radio, slider, stepper',
      'None of these takes focus by itself: the row does. Sliders and steppers have an adjust mode entered with OK.',
    ),
  ];
  b.add(kg(48, 86, 'Switch · 38 x 22'));
  b.addAll(
    flow(
      110,
      [
        (const NgSwitchView(on: false), 38, 'Off', null),
        (const NgSwitchView(on: true), 38, 'On', null),
        (const Opacity(opacity: .4, child: NgSwitchView(on: false)), 38, 'Off, disabled', null),
        (const Opacity(opacity: .4, child: NgSwitchView(on: true)), 38, 'On, disabled', null),
      ],
      gap: 40,
      h: 22,
    ),
  );
  b.add(kg(480, 86, 'Checkbox · 18, radius 5'));
  b.addAll(
    flow(
      112,
      [
        (const NgCheckboxView(on: false), 18, 'Off', null),
        (const NgCheckboxView(on: true), 18, 'On', null),
        (const NgCheckboxView(on: false, some: true), 18, 'Some', null),
        (const Opacity(opacity: .4, child: NgCheckboxView(on: true)), 18, 'Disabled', null),
      ],
      x0: 480,
      gap: 30,
      h: 18,
    ),
  );
  b.add(kg(720, 86, 'Radio · 18'));
  b.addAll(
    flow(
      112,
      [
        (const NgRadioView(on: false), 18, 'Off', null),
        (const NgRadioView(on: true), 18, 'On', null),
        (const Opacity(opacity: .4, child: NgRadioView(on: true)), 18, 'Disabled', null),
      ],
      x0: 720,
      gap: 30,
      h: 18,
    ),
  );
  const w = 420.0;
  b.add(kg(48, 176, 'Slider row'));
  b.add(at(48, 198, NgRowView(label: 'Subtitle size', width: w, end: _sliderEnd(.5, '100%'))));
  b.add(kl(60, 242, 'Rest'));
  b.add(at(48, 262, NgRowView(label: 'Subtitle size', state: _foc, width: w, end: _sliderEnd(.5, '100%'))));
  b.add(kl(60, 306, 'Focused. OK starts adjusting'));
  b.add(
    at(
      48,
      326,
      NgRowView(label: 'Subtitle size', adjusting: true, width: w, end: _sliderEnd(.62, '125%', adjusting: true)),
    ),
  );
  b.add(kl(60, 370, 'Adjusting: ring on the knob. Left / Right change it live, OK keeps, Back undoes'));
  b.add(at(48, 390, NgRowView(label: 'Subtitle size', state: _dis, width: w, end: _sliderEnd(.5, '100%'))));
  b.add(kl(60, 434, 'Disabled'));
  b.add(kg(492, 176, 'Stepper row'));
  b.add(
    at(
      492,
      198,
      NgRowView(
        label: 'Skip forward',
        width: w,
        end: NgRowEnd.custom(const NgStepperView(value: '30 s')),
      ),
    ),
  );
  b.add(kl(504, 242, 'Rest'));
  b.add(
    at(
      492,
      262,
      NgRowView(
        label: 'Skip forward',
        state: _foc,
        width: w,
        end: NgRowEnd.custom(const NgStepperView(value: '30 s')),
      ),
    ),
  );
  b.add(kl(504, 306, 'Focused. OK starts adjusting'));
  b.add(
    at(
      492,
      326,
      NgRowView(
        label: 'Skip forward',
        adjusting: true,
        width: w,
        end: NgRowEnd.custom(const NgStepperView(value: '45 s', adjusting: true)),
      ),
    ),
  );
  b.add(kl(504, 370, 'Adjusting: Left / Right step, hold to repeat'));
  b.add(
    at(
      492,
      390,
      NgRowView(
        label: 'Skip forward',
        adjusting: true,
        width: w,
        end: NgRowEnd.custom(const NgStepperView(value: '120 s', adjusting: true, atEnd: true)),
      ),
    ),
  );
  b.add(kl(504, 434, 'At the limit: that arrow dims, the value does not wrap'));
  b.add(
    kl(
      48,
      470,
      'Why an adjust mode: in the two-pane settings Left already means "back to the list". Entering with OK keeps Left and Right free for the value,',
    ),
  );
  b.add(
    kl(
      48,
      485,
      'and is the same gesture as the player timeline (Up to it, Left / Right, OK). In adjust mode the row keeps its tint and a 1 dp line; the ring is on the knob or stepper.',
    ),
  );
  return board(b);
}

void main() {
  setUpAll(loadNgFonts);

  testWidgets('kit-01 buttons', (tester) async {
    await pumpBoard(tester, kit01());
    await expectBoard('kit-01-buttons');
  });
  testWidgets('kit-02 list rows', (tester) async {
    await pumpBoard(tester, kit02());
    await expectBoard('kit-02-list-rows');
  });
  testWidgets('kit-03 controls', (tester) async {
    await pumpBoard(tester, kit03());
    await expectBoard('kit-03-controls');
  });
  testWidgets('every glyph parses', (tester) async {
    for (final name in ['check', 'chev', 'alert', 'trash', 'heart', 'shuffle', 'film', 'back', 'more', 'play']) {
      expect(ngGlyphShapes(name), isNotEmpty, reason: name);
    }
  });
}
