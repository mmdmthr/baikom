import 'dart:async';

import 'package:flutter/foundation.dart';

import '../activity/activity.dart';
import '../activity/activity_store.dart';
import '../device.dart';
import 'gps_fix.dart';
import 'location_source.dart';
import 'track_engine.dart';

/// Live GPS readings and the ride being recorded.
class RideController extends ChangeNotifier {
  RideController({
    required this.location,
    required this.store,
    required this.device,
    this._autoPause = true,
    this._keepScreenOn = false,
    this.saveAutoPause,
    this.saveKeepScreenOn,
    this.now = DateTime.now,
  });

  final LocationSource location;
  final ActivityStore store;
  final Device device;

  /// Remember a changed setting.
  final Future<void> Function(bool)? saveAutoPause;
  final Future<void> Function(bool)? saveKeepScreenOn;

  final DateTime Function() now;

  /// A fix older than this no longer describes the current speed.
  static const staleAfter = Duration(seconds: 5);

  /// Below this speed (m/s) a reading is noise, and 0 is shown.
  static const _minShownSpeed = 0.5;

  LocationProblem? problem;
  String? error;

  /// Whether a ride was interrupted, and can be resumed or finished.
  bool get hasUnfinished => _unfinished != null;
  int? _unfinished;

  bool _autoPause;
  bool _keepScreenOn;

  /// The ride being recorded, and afterwards the totals of the last one.
  TrackEngine? _engine;
  int? _activity;
  ActivitySummary? _finished;

  GpsFix? _fix;
  DateTime? _fixReceivedAt;
  StreamSubscription<GpsFix>? _subscription;
  Timer? _ticker;
  Future<void> _pending = Future.value();
  bool _foreground = true;
  bool _disposed = false;

  bool get isRecording => _activity != null;

  bool get isPaused => _engine?.paused ?? false;

  /// Whether the rider paused the ride, rather than auto-pause.
  bool get isPausedByRider => _engine?.heldByRider ?? false;

  /// Whether the ride pauses by itself while the rider is stopped.
  bool get autoPause => _autoPause;

  set autoPause(bool value) {
    _autoPause = value;
    _engine?.autoPause = value;
    _saveSetting(saveAutoPause, value);
  }

  /// Whether the screen stays on during a ride.
  bool get keepScreenOn => _keepScreenOn;

  set keepScreenOn(bool value) {
    _keepScreenOn = value;
    _saveSetting(saveKeepScreenOn, value);
    _updateScreen();
  }

  void _saveSetting(Future<void> Function(bool)? save, bool value) {
    _notify();
    save?.call(value).catchError((Object e) {
      error = 'Could not save the setting: $e';
      _notify();
    });
  }

  bool get hasFix =>
      _fixReceivedAt != null && now().difference(_fixReceivedAt!) < staleAfter;

  /// The last known position, which can be old; see [hasFix].
  GpsFix? get lastFix => _fix;

  /// Current speed in km/h.
  double get speedKmh {
    final speed = hasFix ? _fix!.speed ?? 0 : 0.0;
    return speed < _minShownSpeed ? 0 : speed * 3.6;
  }

  double? get altitude => hasFix ? _fix!.altitude : null;

  /// Totals of the current ride, or else of the last one. Null before the first
  /// GPS point.
  ActivitySummary? get summary => _engine?.summary(_gpsNow) ?? _finished;

  /// The current time by the GPS clock, which the phone's can differ from.
  DateTime get _gpsNow {
    final fix = _fix;
    if (fix == null) return now();
    final since = now().difference(_fixReceivedAt!);
    return since.isNegative ? fix.time : fix.time.add(since);
  }

  /// Starts showing live readings.
  Future<void> init() {
    // Keeps the clock and ride time going, and clears stale speeds.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _notify());
    _enqueue(() async {
      for (final id in await store.unfinished()) {
        // There can only be more than one if finishing the older one failed.
        await _finishUnfinished();
        _unfinished = id;
      }
    });
    return requestAccess();
  }

  /// Asks for location permission if needed and starts live readings.
  Future<void> requestAccess() => _enqueue(() => _listen(ask: true));

  /// Stops using GPS in the background, unless a ride is being recorded.
  Future<void> setForeground(bool foreground) {
    _foreground = foreground;
    return _enqueue(() async {
      if (_foreground) {
        // Closing the permission dialog also brings the app to the foreground,
        // so asking here would prompt again right after a denial.
        if (_subscription == null || problem != null) await _listen();
      } else if (!isRecording) {
        await _cancel();
      }
    });
  }

  /// Starts a new ride.
  Future<void> start() => _enqueue(() async {
    if (isRecording) return;
    problem = await location.prepare(ask: true);
    if (problem != null) return;
    await _finishUnfinished();
    final id = await store.create(now());
    await _record(id, TrackEngine(autoPause: _autoPause));
  });

  /// Pauses the ride until [resume].
  void pause() => _saveEvents(_engine?.pause(_gpsNow));

  /// Ends a pause, also an automatic one.
  void resume() => _saveEvents(_engine?.resume(_gpsNow));

  void _saveEvents(List<PauseEvent>? events) {
    if (events != null) _save(const [], events);
    _notify();
  }

  /// Continues the interrupted ride.
  Future<void> resumeUnfinished() => _enqueue(() async {
    final id = _unfinished;
    if (id == null || isRecording) return;
    problem = await location.prepare(ask: true);
    if (problem != null) return;
    final engine = TrackEngine.restore(
      await store.points(id),
      await store.events(id),
      autoPause: _autoPause,
    );
    await store.save(id, const [], engine.interrupt());
    _unfinished = null;
    await _record(id, engine);
  });

  /// Saves the interrupted ride as it is.
  Future<void> finishUnfinished() => _enqueue(_finishUnfinished);

  Future<void> _finishUnfinished() async {
    final id = _unfinished;
    if (id == null) return;
    final engine = TrackEngine.restore(
      await store.points(id),
      await store.events(id),
    );
    await _finish(id, engine, engine.lastTime);
    _unfinished = null;
  }

  Future<void> _record(int id, TrackEngine engine) async {
    error = null;
    _finished = null;
    _engine = engine;
    _activity = id;
    _updateScreen();
    // The recording works without the notification being visible.
    unawaited(device.requestNotifications().catchError((_) {}));
    await _listen();
  }

  /// Stops recording. Returns false if there was nothing to save.
  Future<bool> stop() async {
    var saved = false;
    await _enqueue(() async {
      final id = _activity;
      final engine = _engine;
      if (id == null || engine == null) return;
      final end = _gpsNow;
      _finished = engine.summary(end);
      _activity = null;
      _engine = null;
      _updateScreen();
      await _cancel();
      if (_foreground) await _listen();
      saved = await _finish(id, engine, end);
    });
    return saved;
  }

  Future<bool> _finish(int id, TrackEngine engine, DateTime? end) async {
    final summary = end == null ? null : engine.summary(end);
    if (summary == null) {
      await store.delete(id);
      return false;
    }
    await store.finish(id, summary);
    return true;
  }

  /// Runs [action] after earlier ones, so subscriptions never overlap.
  Future<void> _enqueue(Future<void> Function() action) =>
      _pending = _pending.then((_) async {
        if (_disposed) return;
        try {
          await action();
        } catch (e) {
          error = 'Something went wrong: $e';
        }
        _notify();
      });

  Future<void> _listen({bool ask = false}) async {
    // geolocator reuses a running stream and its settings, so the old one has
    // to be cancelled first.
    await _cancel();
    problem = await location.prepare(ask: ask);
    if (problem != null || _disposed) return;
    _subscription = location
        .positions(background: isRecording)
        .listen(
          _onFix,
          onError: (Object e) {
            error = 'GPS error: $e';
            _notify();
            // Finds out whether location was turned off.
            _enqueue(() async => problem = await location.prepare(ask: false));
          },
        );
  }

  Future<void> _cancel() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }

  void _onFix(GpsFix fix) {
    _fix = fix;
    _fixReceivedAt = now();
    problem = null;
    final engine = _engine;
    if (engine != null) {
      final update = engine.add(fix);
      _save(update.points, update.events);
    }
    _notify();
  }

  void _save(List<ActivityPoint> points, List<PauseEvent> events) {
    final id = _activity;
    if (id == null || (points.isEmpty && events.isEmpty)) return;
    // The database runs these in order, and before anything done later.
    store.save(id, points, events).catchError((Object e) {
      error = 'Could not save the ride: $e';
      _notify();
    });
  }

  void _updateScreen() {
    unawaited(
      device.keepScreenOn(_keepScreenOn && isRecording).catchError((_) {}),
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _subscription?.cancel();
    super.dispose();
  }
}
