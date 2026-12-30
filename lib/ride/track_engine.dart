import 'dart:math' as math;

import '../activity/activity.dart';
import '../geo.dart';
import 'auto_pause.dart';
import 'gps_fix.dart';

/// What changed after adding a GPS fix, to be saved.
typedef TrackUpdate = ({List<ActivityPoint> points, List<PauseEvent> events});

/// Turns GPS fixes into the points, pauses and totals of a ride.
///
/// Uses GPS time only, because the phone's clock can differ from it.
class TrackEngine {
  TrackEngine({this.autoPause = true});

  /// Continues a ride from its saved points and events. The time since the last
  /// point counts as a pause, because nothing was recorded.
  factory TrackEngine.restore(
    List<ActivityPoint> points,
    List<PauseEvent> events, {
    bool autoPause = true,
  }) {
    final engine = TrackEngine(autoPause: autoPause);
    for (final point in points) {
      engine._nextSeq = point.seq + 1;
      if (!point.status.usable) continue;
      engine._last = point;
      engine.distance = point.distance;
      if (point.status == PointStatus.accepted) {
        engine._start ??= point.time;
        engine._updateMaxSpeed(point.speed);
      }
    }
    for (final event in events) {
      event.paused
          ? engine._pausedAt = event.time
          : engine._endPause(event.time);
    }
    return engine;
  }

  /// Fixes less accurate than this (in metres) are rejected.
  static const maxAccuracy = 20.0;

  /// Faster than this (m/s) between two fixes is a GPS jump, not a bicycle.
  static const maxPlausibleSpeed = 90 / 3.6;

  /// Whether to pause while the rider is stopped. Turning this off during a
  /// pause ends the pause at the next fix.
  bool autoPause;

  /// Metres.
  double distance = 0;

  /// Metres per second.
  double maxSpeed = 0;

  AutoPause _pause = AutoPause();
  int _nextSeq = 0;
  DateTime? _start;
  DateTime? _pausedAt;
  Duration _pausedTime = Duration.zero;

  /// Whether the way to the next point must not be added.
  bool _interrupted = false;
  bool _heldByRider = false;

  /// The last point that wasn't rejected.
  ActivityPoint? _last;

  /// Points since the rider may have stopped or set off. A pause or resume is
  /// only certain a few seconds after it happened, so these can still change.
  List<ActivityPoint> _undecided = [];

  bool get paused => _heldByRider || _pausedAt != null;

  /// Whether the rider paused the ride, so that only the rider can resume it.
  bool get heldByRider => _heldByRider;

  /// Time of the first point of the ride, or null if there is none yet.
  DateTime? get start => _start;

  /// Time of the last point that wasn't rejected.
  DateTime? get lastTime => _last?.time;

  /// The totals if the ride ended at [end], or null if it has no points.
  ActivitySummary? summary(DateTime end) {
    final start = _start;
    if (start == null) return null;
    final moving = (_pausedAt ?? end).difference(start) - _pausedTime;
    return ActivitySummary(
      start: start,
      end: end,
      distance: distance,
      movingTime: moving,
      maxSpeed: maxSpeed,
    );
  }

  /// Pauses at [time] until [resume], even if the rider moves. Returns the
  /// events to save.
  List<PauseEvent> pause(DateTime time) {
    if (_heldByRider) return const [];
    _heldByRider = true;
    _pause = AutoPause();
    _undecided = [];
    final last = _last;
    if (_start == null || last == null || _pausedAt != null) return const [];
    final at = time.isBefore(last.time) ? last.time : time;
    _pausedAt = at;
    return [PauseEvent(at, paused: true)];
  }

  /// Ends any pause at [time]. Returns the events to save.
  List<PauseEvent> resume(DateTime time) {
    if (!paused) return const [];
    _heldByRider = false;
    _pause = AutoPause();
    _undecided = [];
    _interrupted = true;
    final pausedAt = _pausedAt;
    if (pausedAt == null) return const [];
    final at = time.isBefore(pausedAt) ? pausedAt : time;
    _endPause(at);
    return [PauseEvent(at, paused: false)];
  }

  /// Marks a gap in the recording after the last point. The ride continues at
  /// the next usable fix. Returns the events to save.
  List<PauseEvent> interrupt() {
    final last = _last;
    if (last == null) return const [];
    _interrupted = true;
    if (paused) return const [];
    _pausedAt = last.time;
    return [PauseEvent(last.time, paused: true)];
  }

  TrackUpdate add(GpsFix fix) {
    final last = _last;
    final seconds = last == null
        ? 0.0
        : fix.time.difference(last.time).inMilliseconds / 1000;
    final step = last == null
        ? 0.0
        : distanceBetween(
            last.latitude,
            last.longitude,
            fix.latitude,
            fix.longitude,
          );
    final rejected = last != null && seconds <= 0
        ? PointStatus.outOfOrder
        : fix.accuracy > maxAccuracy
        ? PointStatus.inaccurate
        : last != null && step / seconds > maxPlausibleSpeed
        ? PointStatus.jump
        : null;
    final speed = fix.speed ?? (seconds > 0 ? step / seconds : 0.0);
    final point = ActivityPoint(
      seq: _nextSeq++,
      time: fix.time,
      latitude: fix.latitude,
      longitude: fix.longitude,
      altitude: fix.altitude,
      speed: speed,
      distance: distance,
      accuracy: fix.accuracy,
      status: rejected ?? PointStatus.paused,
    );
    if (rejected != null) return (points: [point], events: const []);

    if (_heldByRider) {
      return (points: _append([point], null), events: const []);
    }

    if (_start == null || _interrupted) {
      // Start from here, without adding the way from the last point.
      final events = [if (paused) PauseEvent(fix.time, paused: false)];
      _start ??= fix.time;
      _interrupted = false;
      _endPause(fix.time);
      if (autoPause) _pause.add(fix.time, speed);
      return (points: _append([point], null), events: events);
    }

    final changed = autoPause
        ? _pause.add(fix.time, speed)
        : _pause.resume(fix.time);
    if (!changed) {
      return (points: _append([point], paused ? null : last), events: const []);
    }

    // The change happened a few seconds ago, so correct the points since then.
    final at = _pause.changedAt!;
    final since = [..._undecided.where((p) => !p.time.isBefore(at)), point];
    if (_pause.paused) {
      // The rider stopped at the first of these points.
      final stop = since.removeAt(0);
      distance = stop.distance;
      _pausedAt = at;
    } else {
      _endPause(at);
    }
    return (
      points: _append(since, null),
      events: [PauseEvent(at, paused: _pause.paused)],
    );
  }

  /// Gives [points] their status and distance. The way from [from] to the first
  /// one counts, if given.
  List<ActivityPoint> _append(List<ActivityPoint> points, ActivityPoint? from) {
    final result = <ActivityPoint>[];
    for (final point in points) {
      if (!paused) {
        if (from != null) {
          distance += distanceBetween(
            from.latitude,
            from.longitude,
            point.latitude,
            point.longitude,
          );
        }
        _updateMaxSpeed(point.speed);
        from = point;
      }
      result.add(
        point.copyWith(
          status: paused ? PointStatus.paused : PointStatus.accepted,
          distance: distance,
        ),
      );
    }
    _last = result.last;
    final candidate = _pause.candidate;
    _undecided = candidate == null
        ? []
        : [
            for (final p in [..._undecided, _last!])
              if (!p.time.isBefore(candidate)) p,
          ];
    return result;
  }

  void _endPause(DateTime at) {
    final pausedAt = _pausedAt;
    if (pausedAt != null) _pausedTime += at.difference(pausedAt);
    _pausedAt = null;
  }

  void _updateMaxSpeed(double speed) {
    if (speed <= maxPlausibleSpeed) maxSpeed = math.max(maxSpeed, speed);
  }
}
