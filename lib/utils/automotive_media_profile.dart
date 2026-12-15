/// The independently packaged, host-rendered AAOS music distribution.
///
/// This constant is paired with Gradle's pleazyngAutomotiveMedia profile.
/// Ordinary Android/TV builds retain every video, game and reader subsystem.
const bool automotiveMediaOnly = bool.fromEnvironment('PLEAZYNG_AUTOMOTIVE_MEDIA');
