/// Decides from speed readings whether the rider is riding or stopped.
class AutoPause {
  /// Riding turns into a pause after [pauseAfter] below this speed (m/s). The
  /// delay is long enough to leave out short waits, such as at an intersection.
  static const pauseBelow = 2 / 3.6;
  static const pauseAfter = Duration(seconds: 10);

  /// A pause ends after two readings in a row above this speed (m/s). It is
  /// higher than [pauseBelow] so the state doesn't flicker in between.
  static const resumeAbove = 4 / 3.6;

  /// After a longer gap in readings, such as in a tunnel, it is unknown
  /// whether the rider was stopped all along.
  static const maxGap = Duration(seconds: 5);

  bool _paused = false;
  DateTime? _changedAt;
  DateTime? _candidate;
  DateTime? _lastTime;

  bool get paused => _paused;

  /// When the current state really began, which is before it was detected.
  DateTime? get changedAt => _changedAt;

  /// First reading of a possible change that isn't certain yet.
  DateTime? get candidate => _candidate;

  /// Adds a reading. Returns true if it started or ended a pause.
  bool add(DateTime time, double speed) {
    final lastTime = _lastTime;
    _lastTime = time;
    if (_paused) {
      if (speed <= resumeAbove) {
        _candidate = null;
        return false;
      }
    } else if (speed >= pauseBelow) {
      _candidate = null;
      return false;
    }

    final gap = lastTime != null && time.difference(lastTime) > maxGap;
    final since = _candidate;
    if (since == null || (gap && !_paused)) {
      _candidate = time;
      return false;
    }
    if (!_paused && time.difference(since) < pauseAfter) return false;
    _change(!_paused, since);
    return true;
  }

  /// Ends a pause right away. Returns true if there was one.
  bool resume(DateTime time) {
    _candidate = null;
    if (!_paused) return false;
    _change(false, time);
    return true;
  }

  void _change(bool paused, DateTime at) {
    _paused = paused;
    _changedAt = at;
    _candidate = null;
  }
}
