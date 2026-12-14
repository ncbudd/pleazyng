import 'package:flutter/material.dart';

import '../../../screens/games/games_screen.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_classic_theme.dart';
import '../theme/ng_tokens.dart';

/// Native S5 Obsidian Cinema host for GamesScreen inside NgTvShell:
/// applies the S5 obsidian canvas, collapsed-rail left clearance (104 dp),
/// top-right NgClock, and S5 platinum Material theme while keeping 100% of
/// Steam, RomM, and Moonlight game streaming logic intact.
class NgGamesHost extends StatelessWidget {
  const NgGamesHost({super.key, this.gamesKey});

  final Key? gamesKey;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final classic = ngClassicTheme(context);

    return ColoredBox(
      color: tokens.base,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: EdgeInsets.only(left: tokens.contentLeft - 16),
            child: Theme(
              data: classic.copyWith(
                scaffoldBackgroundColor: tokens.base,
                canvasColor: tokens.base,
                appBarTheme: classic.appBarTheme.copyWith(
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                ),
              ),
              child: GamesScreen(key: gamesKey),
            ),
          ),
          const Positioned(top: 24, right: 36, child: NgClock()),
        ],
      ),
    );
  }
}
