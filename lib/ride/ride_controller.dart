import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'location_source.dart';
import 'ride_stats.dart';
import 'ride_store.dart';

/// Live GPS readings and the ride being recorded.
class RideController extends ChangeNotifier {
  RideController({
    required this.location,
    required this.store,
    this._autoPause = true,
    this.saveAutoPause,
    this.now = DateTime.now,
  });

  final LocationSource location;
  final RideStore store;

  /// Remembers a changed [autoPause] setting.
  final Future<void> Function(bool)? saveAutoPause;

  final DateTime Function() now;

  /// A fix older than this no longer describes the current speed.
  static const staleAfter = Duration(seconds: 5);

  LocationProblem? problem;
  String? error;
  RideStats stats = RideStats();
  DateTime? _startedAt;
  DateTime? _pausedAt;
  Duration _pausedTime = Duration.zero;
  Duration _finishedTime = Duration.zero;
  Duration _finishedTotalTime = Duration.zero;
  bool _autoPause;

  RideFile? _file;
  Position? _fix;
  DateTime? _fixReceivedAt;
  StreamSubscription<Position>? _subscription;
  Timer? _ticker;
  Future<void> _pending = Future.value();
  bool _foreground = true;
  bool _disposed = false;

  bool get isRecording => _file != null;

  bool get isPaused => isRecording && stats.paused;

  /// Whether the ride pauses by itself while the rider is stopped.
  bool get autoPause => _autoPause;

  set autoPause(bool value) {
    _autoPause = stats.autoPause = value;
    _notify();
    saveAutoPause?.call(value).catchError((Object e) {
      error = 'Could not save the setting: $e';
      _notify();
    });
  }

  bool get hasFix =>
      _fixReceivedAt != null && now().difference(_fixReceivedAt!) < staleAfter;

  /// Current speed in km/h.
  double get speedKmh {
    final speed = hasFix ? _fix!.speed : 0.0;
    return speed < RideStats.minMovingSpeed ? 0 : speed * 3.6;
  }

  double? get altitude => hasFix ? altitudeOf(_fix!) : null;

  /// Time since the ride was started, excluding pauses.
  Duration get rideTime => _startedAt == null
      ? _finishedTime
      : (_pausedAt ?? now()).difference(_startedAt!) - _pausedTime;

  /// Time since the ride was started, including pauses.
  Duration get totalTime =>
      _startedAt == null ? _finishedTotalTime : now().difference(_startedAt!);

  /// Starts showing live readings.
  Future<void> init() {
    try {
      store.recover();
    } on FileSystemException catch (e) {
      error = 'Could not recover the last ride: ${e.message}';
    }
    // Keeps the clock and ride time going, and clears stale speeds.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _notify());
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

  Future<void> start() => _enqueue(() async {
    if (isRecording) return;
    problem = await location.prepare(ask: true);
    if (problem != null) return;
    final startedAt = now();
    try {
      _file = store.create(startedAt);
    } on FileSystemException catch (e) {
      error = 'Could not save the ride: ${e.message}';
      return;
    }
    error = null;
    stats = RideStats(autoPause: _autoPause);
    _startedAt = startedAt;
    _pausedAt = null;
    _pausedTime = Duration.zero;
    await _listen();
  });

  /// Stops recording. Returns the GPX file, or null if there was no GPS fix.
  Future<File?> stop() async {
    File? result;
    await _enqueue(() async {
      final file = _file;
      if (file == null) return;
      _finishedTime = rideTime;
      _finishedTotalTime = totalTime;
      _startedAt = null;
      _file = null;
      try {
        result = file.finish();
      } on FileSystemException catch (e) {
        error = 'Could not save the ride: ${e.message}';
      }
      await _cancel();
      if (_foreground) await _listen();
    });
    return result;
  }

  /// Runs [action] after earlier ones, so subscriptions never overlap.
  Future<void> _enqueue(Future<void> Function() action) =>
      _pending = _pending.then((_) async {
        if (_disposed) return;
        try {
          await action();
        } catch (e) {
          error = 'GPS error: $e';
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
            if (e is LocationServiceDisabledException) {
              problem = LocationProblem.serviceDisabled;
            } else {
              error = 'GPS error: $e';
            }
            _notify();
          },
        );
  }

  Future<void> _cancel() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }

  void _onFix(Position fix) {
    _fix = fix;
    _fixReceivedAt = now();
    problem = null;
    final file = _file;
    if (file != null) {
      final wasPaused = stats.paused;
      final track = stats.add(fix);
      if (stats.paused != wasPaused) _onPauseChanged(fix);
      try {
        if (wasPaused && !stats.paused) file.startSegment();
        track.forEach(file.add);
      } on FileSystemException catch (e) {
        error = 'Could not save the ride: ${e.message}';
      }
    }
    _notify();
  }

  void _onPauseChanged(Position fix) {
    // The GPS and phone clocks can differ, so only use the GPS clock to see how
    // long ago the change happened.
    final at = now().subtract(fix.timestamp.difference(stats.pauseChangedAt!));
    final pausedAt = _pausedAt;
    if (stats.paused) {
      _pausedAt = at.isBefore(_startedAt!) ? _startedAt : at;
    } else if (pausedAt != null) {
      if (at.isAfter(pausedAt)) _pausedTime += at.difference(pausedAt);
      _pausedAt = null;
    }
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
