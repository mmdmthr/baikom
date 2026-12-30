/// One GPS reading, independent of the location package.
class GpsFix {
  const GpsFix({
    required this.time,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.speed,
    this.altitude,
  });

  final DateTime time;
  final double latitude;
  final double longitude;

  /// Metres.
  final double accuracy;

  /// Metres per second, or null if the phone didn't report it.
  final double? speed;

  /// Metres above sea level, or null if the phone didn't report it.
  final double? altitude;
}
