import 'main.dart' as application;
import 'utils/automotive_media_profile.dart';

/// Dedicated entry point for the AAOS media package. The existing account,
/// profile/PIN, source and download bootstrap is shared with the full app.
void main([List<String> args = const []]) {
  if (!automotiveMediaOnly) {
    throw StateError('Build this entry point with scripts/build_automotive_music.sh');
  }
  application.main([...args, '--pleazyng-car-host']);
}
