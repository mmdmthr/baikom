import 'package:geolocator/geolocator.dart';

import 'auto_pause.dart';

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

  RideStats({this.autoPause = false});

  /// Whether to pause while the rider is stopped. Turning this off during a
  /// pause ends the pause at the next fix.
  bool autoPause;

  double distanceMeters = 0;
  Duration movingTime = Duration.zero;

  final _pause = AutoPause();
  Position? _last;
  Position? _lastMoving;
  Position? _anchor;

  bool get paused => _pause.paused;

  /// GPS time at which the ride was last paused or resumed.
  DateTime? get pauseChangedAt => _pause.changedAt;

  /// Average speed over the time spent moving, in m/s.
  double get averageSpeed {
    final seconds = movingTime.inMilliseconds / 1000;
    return seconds == 0 ? 0 : distanceMeters / seconds;
  }

  /// Adds a fix. Returns the fixes that belong in the recorded track: none if
  /// this one is unreliable or the ride is paused, and also the previous one if
  /// the ride resumed there.
  List<Position> add(Position fix) {
    if (fix.accuracy > maxAccuracy) return const [];

    final last = _last;
    if (last == null) {
      _last = _lastMoving = _anchor = fix;
      return [fix];
    }

    var elapsed = fix.timestamp.difference(last.timestamp);
    if (elapsed <= Duration.zero) return const [];
    final seconds = elapsed.inMilliseconds / 1000;
    final fromLast = _distance(last, fix);
    if (fromLast / seconds > maxPlausibleSpeed) return const [];
    _last = fix;

    // Some devices don't report speed; derive it from the position instead.
    final hasSpeed = fix.speed > 0 || fix.speedAccuracy > 0;
    final speed = hasSpeed ? fix.speed : fromLast / seconds;

    final changed = autoPause
        ? _pause.add(fix.timestamp, speed)
        : _pause.resume(fix.timestamp);
    if (paused) {
      // Count the last few metres before the stop.
      if (changed) distanceMeters += _distance(_anchor!, _lastMoving!);
      return const [];
    }

    var track = [fix];
    if (changed) {
      // Continue from where the rider set off, not from where they stopped.
      final from = pauseChangedAt == fix.timestamp ? fix : last;
      if (from != fix) track = [from, fix];
      _anchor = _lastMoving = from;
      elapsed = fix.timestamp.difference(from.timestamp);
    }
    if (speed < minMovingSpeed) return track;

    movingTime += elapsed;
    _lastMoving = fix;
    final step = _distance(_anchor!, fix);
    if (step >= minStep) {
      distanceMeters += step;
      _anchor = fix;
    }
    return track;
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
