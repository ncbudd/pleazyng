import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_person.dart';
import '../detail/ng_detail_parts.dart';
import '../home/ng_home_cards.dart';
import '../library/ng_library_grid.dart';
import '../focus/ng_focus_key.dart';
import '../theme/ng_tokens.dart';

/// A person of the search results: a round photo, the name and the credit (Actor, Director) under it. Focused, the
/// photo grows a little and takes the focus ring. Opens the person's page.
class NgPersonCard extends StatelessWidget {
  const NgPersonCard({
    super.key,
    required this.person,
    required this.focusKey,
    required this.onKey,
    this.onFocused,
    this.artwork,
  });

  /// Card width; the photo is [photo] across.
  static const double width = 120;
  // R5: the cast-row scale (72 dp), not a poster-sized circle.
  static const double photo = 72;

  /// Room under the photo for two lines of name and the credit.
  static const double captionRoom = 54;
  static const double height = photo + captionRoom;

  final MediaPerson person;
  final NgFocusKey focusKey;
  final bool Function(NgCardKey key) onKey;
  final VoidCallback? onFocused;

  /// Replaces the network photo (tests).
  final Widget? artwork;

  /// The credit's words, null when the server does not say.
  static String? creditLabel(MediaPerson person) => switch (person.credit) {
    PersonCredit.actor => t.explore.creditRole.actor,
    PersonCredit.director => t.explore.creditRole.director,
    null => null,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final credit = creditLabel(person);
    return NgFocusableBuilder(
      focusKey: focusKey,
      onKey: onKey,
      onFocused: onFocused,
      builder: (context, focused) {
        final focus = tokens.focus;
        return SizedBox(
          width: width,
          height: height,
          child: Column(
            // R12 G9: circle and labels left-aligned like Cast & crew.
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedScale(
                scale: focused ? focus.buttonScale : 1,
                duration: tokens.focusMove,
                child: Container(
                  width: photo,
                  height: photo,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tokens.placeholder,
                    border: focused ? Border.fromBorderSide(focus.outsideRing) : Border.all(color: tokens.innerLine),
                  ),
                  child: ClipOval(
                    child:
                        artwork ??
                        NgPersonAvatar(
                          name: person.name,
                          path: person.thumbPath,
                          serverId: person.serverId,
                          size: photo,
                        ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                person.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.start,
                style: tokens.text(
                  13,
                  16,
                  focused ? tokens.textPrimary : tokens.textSecondary,
                  weight: FontWeight.w600,
                ),
              ),
              if (credit != null)
                Text(
                  credit,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.text(11, 14, tokens.textTertiary, weight: FontWeight.w500),
                ),
            ],
          ),
        );
      },
    );
  }
}
