import '../../../services/device_performance.dart';

/// The performance tier of lib/ng: one place that reads the app's existing reduced-performance switch
/// ([DevicePerformance.isReduced], auto on 2 GB / 32-bit / low-RAM devices or forced in settings). Effects that cost
/// GPU time on a weak chipset (live blurs, large shadows, per-card veils, long motion) check [reduced].
abstract final class NgPerf {
  /// Tests can force the tier.
  static bool? debugReduced;

  static bool get reduced => debugReduced ?? DevicePerformance.isReduced;

  /// [full] on a capable device, zero on the reduced tier (cross-fades become cuts).
  static Duration motion(Duration full) => reduced ? Duration.zero : full;

  /// A shadow blur radius capped at 16 on the reduced tier.
  static double blur(double radius) => reduced && radius > 16 ? 16 : radius;
}
