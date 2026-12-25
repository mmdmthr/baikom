import 'package:geolocator/geolocator.dart';

/// Accumulates distance and moving time from GPS fixes, ignoring GPS noise.
class RideStats {
  /// Fixes less accurate than this (in metres) are ignored.
  static const maxAccuracy = 25.0;

  /// Below this speed (m/s) the rider counts as stopped, so that GPS drift
  /// while standing still doesn't add distance.
  static const minMovingSpeed = 0.5;

  /// Faster than this (m/s) between two fixes is a GPS jump, not a bicycle.
  static const maxPlausibleSpeed = 35.0;

  /// Distance is added in steps of at least this many metres.
  static const minStep = 5.0;

  double distanceMeters = 0;
  Duration movingTime = Duration.zero;

  Position? _last;
  Position? _anchor;

  /// Average speed over the time spent moving, in m/s.
  double get averageSpeed {
    final seconds = movingTime.inMilliseconds / 1000;
    return seconds == 0 ? 0 : distanceMeters / seconds;
  }

  /// Adds a fix. Returns false if it was rejected as unreliable.
  bool add(Position fix) {
    if (fix.accuracy > maxAccuracy) return false;

    final last = _last;
    final anchor = _anchor;
    if (last == null || anchor == null) {
      _last = _anchor = fix;
      return true;
    }

    final elapsed = fix.timestamp.difference(last.timestamp);
    if (elapsed <= Duration.zero) return false;
    final seconds = elapsed.inMilliseconds / 1000;
    final fromLast = _distance(last, fix);
    if (fromLast / seconds > maxPlausibleSpeed) return false;
    _last = fix;

    // Some devices don't report speed; derive it from the position instead.
    final hasSpeed = fix.speed > 0 || fix.speedAccuracy > 0;
    final speed = hasSpeed ? fix.speed : fromLast / seconds;
    if (speed < minMovingSpeed) return true;

    movingTime += elapsed;
    final step = _distance(anchor, fix);
    if (step >= minStep) {
      distanceMeters += step;
      _anchor = fix;
    }
    return true;
  }

  static double _distance(Position a, Position b) => Geolocator.distanceBetween(
    a.latitude,
    a.longitude,
    b.latitude,
    b.longitude,
  );
}

/// Altitude in metres, or null when the fix has none (reported as exactly 0).
double? altitudeOf(Position fix) =>
    fix.altitude == 0 && fix.altitudeAccuracy <= 0 ? null : fix.altitude;
