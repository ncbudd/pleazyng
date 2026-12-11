import 'package:flutter/widgets.dart';

import '../../../navigation/ui_hooks.dart';
import 'ng_music_home.dart';

/// The Music pages the new TV UI draws: home now, the album and artist pages as they ship.
const MusicScreenHooks ngMusicScreens = MusicScreenHooks(home: _home);

Widget? _home(BuildContext context) => const NgMusicHomeScreen();
