/// What the track engine decided about a recorded GPS point.
enum PointStatus {
  /// Part of the ride.
  accepted,

  /// Received while the ride was paused.
  paused,

  /// Rejected: the reported accuracy is too poor.
  inaccurate,

  /// Rejected: impossibly far from the previous point.
  jump,

  /// Rejected: not newer than the previous point.
  outOfOrder;

  /// Whether the point says where the rider really was.
  bool get usable => this == accepted || this == paused;
}

/// A raw GPS point of an activity. Rejected points are kept too, so that a ride
/// can be recalculated with other rules later.
class ActivityPoint {
  const ActivityPoint({
    required this.seq,
    required this.time,
    required this.latitude,
    required this.longitude,
    required this.speed,
    required this.distance,
    required this.accuracy,
    required this.status,
    this.altitude,
    this.heartRate,
  });

  /// Position in the order of arrival, unique within the activity.
  final int seq;
  final DateTime time;
  final double latitude;
  final double longitude;

  /// Speed in m/s, derived from the positions if the phone reported none.
  final double speed;

  /// Metres ridden from the start of the activity up to this point.
  final double distance;

  /// Radius in metres that holds the true position with 68% confidence.
  final double accuracy;
  final PointStatus status;

  /// Altitude in metres from the phone's GPS. A backup that isn't exported.
  final double? altitude;

  /// Beats per minute. Always null until a sensor is supported.
  final int? heartRate;

  ActivityPoint copyWith({PointStatus? status, double? distance}) =>
      ActivityPoint(
        seq: seq,
        time: time,
        latitude: latitude,
        longitude: longitude,
        speed: speed,
        distance: distance ?? this.distance,
        accuracy: accuracy,
        status: status ?? this.status,
        altitude: altitude,
        heartRate: heartRate,
      );
}

/// The moment a ride was paused, or resumed.
class PauseEvent {
  const PauseEvent(this.time, {required this.paused});

  final DateTime time;

  /// True for a pause, false for a resume.
  final bool paused;
}

/// Totals of a finished activity.
class ActivitySummary {
  const ActivitySummary({
    required this.start,
    required this.end,
    required this.distance,
    required this.movingTime,
    required this.maxSpeed,
  });

  final DateTime start;
  final DateTime end;

  /// Metres.
  final double distance;

  /// Excludes pauses.
  final Duration movingTime;

  /// Metres per second.
  final double maxSpeed;

  /// Includes pauses.
  Duration get elapsedTime => end.difference(start);

  /// Metres per second over the moving time.
  double get averageSpeed => movingTime <= Duration.zero
      ? 0
      : distance / (movingTime.inMilliseconds / 1000);
}
