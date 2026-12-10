import 'package:flutter/widgets.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../i18n/strings.g.dart';
import '../theme/ng_tokens.dart';
import 'ng_glyph.dart';
import 'ng_kit_theme.dart';
import 'ng_progress.dart';

/// The avatar tone for a profile id: one of the eight warm tones (S3-KIT §2.16), stable per id.
Color ngAvatarTone(String id) {
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash * 31 + unit) & 0x7FFFFFFF;
  }
  return NgKit.avatarTones[hash % NgKit.avatarTones.length];
}

/// A profile avatar (S3-KIT §2.16): a circle of [size] (22 rail, 32 rows, 52 people, 72 dialogs, 96 tiles) with
/// the profile's [image] when there is one, else its initial (40% of the size, 700) on [tone]. An optional [badge]
/// glyph sits bottom right in a 26 opaque-chip circle (lock = PIN, check = current). [add] draws the dashed
/// "Add profile" circle with a plus.
class NgAvatar extends StatelessWidget {
  const NgAvatar({
    super.key,
    required this.name,
    this.size = 96,
    this.tone,
    this.image,
    this.badge,
    this.add = false,
    this.ring = false,
    this.dimmed = false,
  });

  final String name;
  final double size;
  final Color? tone;
  final ImageProvider? image;
  final String? badge;
  final bool add;

  /// The focused profile tile: a 4 dp apricot ring outside with the 1.5 dark keyline and the card lift.
  final bool ring;

  /// Other tiles while one is loading: at 68%.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    Widget face;
    if (add) {
      face = CustomPaint(
        painter: _DashedCircle(),
        child: Center(
          child: NgGlyph('plus', size: (size * .42).roundToDouble(), color: tokens.textPrimary),
        ),
      );
    } else {
      final letter = Center(
        child: Text(
          initial,
          style: NgKit.text((size * .4).roundToDouble(), size * .5, tokens.textPrimary, weight: FontWeight.w700),
        ),
      );
      // The initial stays under the picture until it loads, and when it fails.
      face = DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: tone ?? ngAvatarTone(name)),
        child: image == null
            ? letter
            : Stack(
                fit: StackFit.expand,
                children: [
                  letter,
                  ClipOval(
                    child: Image(
                      image: image!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stack) => const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
      );
    }
    final circle = Container(
      width: size,
      height: size,
      foregroundDecoration: ring
          ? const ShapeDecoration(
              shape: CircleBorder(side: BorderSide(color: Color(0xFF121110), width: 1.5)),
            )
          : (add || size < 60
                ? null
                : const ShapeDecoration(
                    shape: CircleBorder(side: BorderSide(color: Color(0x1AF6EFE7))),
                  )),
      decoration: ring
          ? ShapeDecoration(
              shape: CircleBorder(
                side: BorderSide(color: tokens.accent, width: 4, strokeAlign: BorderSide.strokeAlignOutside),
              ),
              shadows: NgKit.cardLift,
            )
          : null,
      child: ClipOval(child: face),
    );
    final body = badge == null
        ? circle
        : Stack(
            clipBehavior: Clip.none,
            children: [
              circle,
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: const ShapeDecoration(
                    color: NgKit.opaqueChip,
                    shape: CircleBorder(
                      side: BorderSide(color: Color(0xFF121110), width: 2, strokeAlign: BorderSide.strokeAlignOutside),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: NgGlyph(badge!, size: 14, color: tokens.textPrimary),
                ),
              ),
            ],
          );
    if (!dimmed) return body;
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix([
        .68, 0, 0, 0, 0, //
        0, .68, 0, 0, 0, //
        0, 0, .68, 0, 0, //
        0, 0, 0, 1, 0,
      ]),
      child: body,
    );
  }
}

class _DashedCircle extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color(0x57F6EFE7);
    final r = size.width / 2 - 0.75;
    final c = size.center(Offset.zero);
    const dashes = 36;
    for (var i = 0; i < dashes; i++) {
      final a0 = i * 6.2831853 / dashes;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), a0, 6.2831853 / dashes * .55, false, paint);
    }
    canvas.drawCircle(c, r, Paint()..color = const Color(0x14F6EFE7));
  }

  @override
  bool shouldRepaint(_DashedCircle oldDelegate) => false;
}

/// How a profile tile shows.
enum NgProfileTileMode { rest, focused, dimmed, loading }

/// The profile tile drawn (S3-KIT §2.16): 112 wide, avatar 96, name 14/18 600 t2 10 below, an optional [subtitle]
/// 12/16 t3. Focused: the card ring on the avatar, scale 1.06, the name t1 700 (14 below). Loading: a 28 spinner
/// over the avatar; [NgProfileTileMode.dimmed]: the other tiles at 68% while one loads.
class NgProfileTileView extends StatelessWidget {
  const NgProfileTileView({
    super.key,
    required this.name,
    this.subtitle,
    this.mode = NgProfileTileMode.rest,
    this.tone,
    this.image,
    this.badge,
    this.add = false,
    this.avatarSize = 96,
  });

  final String name;
  final String? subtitle;
  final NgProfileTileMode mode;
  final Color? tone;
  final ImageProvider? image;
  final String? badge;
  final bool add;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final focused = mode == NgProfileTileMode.focused;
    return SizedBox(
      width: 112,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedScale(
            scale: focused ? 1.06 : 1,
            duration: tokens.focusMove,
            curve: NgKit.ease,
            child: Stack(
              alignment: Alignment.center,
              children: [
                NgAvatar(
                  name: name,
                  size: avatarSize,
                  tone: tone,
                  image: image,
                  badge: badge,
                  add: add,
                  ring: focused,
                  dimmed: mode == NgProfileTileMode.dimmed,
                ),
                if (mode == NgProfileTileMode.loading) const NgSpinner(size: 28),
              ],
            ),
          ),
          SizedBox(height: focused ? 14 : 10),
          Text(
            name,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: NgKit.text(
              14,
              18,
              focused ? tokens.textPrimary : tokens.textSecondary,
              weight: focused ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty)
            Text(
              subtitle!,
              maxLines: 1,
              softWrap: false,
              style: NgKit.text(12, 16, focused ? tokens.textSecondary : tokens.textTertiary, weight: FontWeight.w500),
            ),
        ],
      ),
    );
  }
}

/// One box per character of a link code (S3-KIT §2.15): [boxSize] (76 x 92 on the page, 56 x 68 in the kit),
/// radius 12, field fill with a 1 dp line at .16, characters [fontSize]/700 tabular; [dim] after the code ran out.
class NgCodeBoxes extends StatelessWidget {
  const NgCodeBoxes({
    super.key,
    required this.code,
    this.boxSize = const Size(76, 92),
    this.gap = 10,
    this.fontSize = 60,
    this.dim = false,
  });

  final String code;
  final Size boxSize;
  final double gap;
  final double fontSize;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < code.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Container(
            width: boxSize.width,
            height: boxSize.height,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: NgKit.field,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0x29F6EFE7)),
              ),
            ),
            child: Text(
              code[i],
              style: NgKit.text(
                fontSize,
                fontSize * 1.2,
                dim ? const Color(0x73A9A39A) : tokens.textPrimary,
                weight: FontWeight.w700,
                tabular: true,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The QR tile (S3-KIT §2.15): cream, radius 12, the code in near-black with a quiet zone of 4 modules on every
/// side. No logo inside.
class NgQrTile extends StatelessWidget {
  const NgQrTile({super.key, required this.data, this.size = 252});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final qr = QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.L);
    final image = QrImage(qr);
    final unit = size / (qr.moduleCount + 8);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: NgKit.qrTile, borderRadius: BorderRadius.circular(12)),
      padding: EdgeInsets.all(unit * 4),
      child: CustomPaint(painter: _QrModules(image)),
    );
  }
}

class _QrModules extends CustomPainter {
  _QrModules(this.image);

  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final n = image.moduleCount;
    final unit = size.width / n;
    final paint = Paint()
      ..color = NgKit.qrInk
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (image.isDark(y, x)) {
          canvas.drawRect(Rect.fromLTWH(x * unit, y * unit, unit + 0.01, unit + 0.01), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrModules old) => !identical(old.image, image);
}

/// The tile that replaces an expired QR: field fill, radius 12, a bare 24 clock glyph in t3 and [label] ("Run
/// out"), so a dead code can't be scanned.
class NgQrExpiredTile extends StatelessWidget {
  const NgQrExpiredTile({super.key, this.label, this.size = 252});

  /// "Run out" when null.
  final String? label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: const Color(0x1AF6EFE7),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: tokens.innerLine),
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          NgGlyph('clock', size: 24, color: tokens.textTertiary),
          const SizedBox(height: 10),
          Text(label ?? t.ng.s3.kit.runOut, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
        ],
      ),
    );
  }
}
