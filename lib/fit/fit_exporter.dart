import 'dart:typed_data';

import 'package:fit_sdk/fit_sdk.dart';

import '../activity/activity.dart';

/// Writes a finished activity as a FIT activity file.
///
/// Rejected points and points during pauses are left out, and so is the phone's
/// altitude, which is too unreliable to export. This is the only file that
/// knows the FIT package.
Uint8List encodeFit(
  ActivitySummary summary,
  List<ActivityPoint> points,
  List<PauseEvent> events,
) {
  final writer = _Writer();
  final start = _seconds(summary.start);
  final end = _seconds(summary.end);
  final ridden = [
    for (final p in points)
      if (p.status == PointStatus.accepted) p,
  ];
  if (ridden.isEmpty) throw ArgumentError('The activity has no points');

  writer.add(FileIdMesg(), {
    FileIdMesg.fieldType: 4, // activity
    FileIdMesg.fieldManufacturer: _development,
    FileIdMesg.fieldProduct: 1,
    FileIdMesg.fieldSerialNumber: 1,
    FileIdMesg.fieldTimeCreated: start,
    FileIdMesg.fieldProductName: 'Baikom',
  });
  writer.add(DeviceInfoMesg(), {
    DeviceInfoMesg.fieldTimestamp: start,
    DeviceInfoMesg.fieldDeviceIndex: 0, // the device that made this file
    DeviceInfoMesg.fieldManufacturer: _development,
    DeviceInfoMesg.fieldSerialNumber: 1,
    DeviceInfoMesg.fieldProduct: 1,
    DeviceInfoMesg.fieldSoftwareVersion: 1.0,
    DeviceInfoMesg.fieldProductName: 'Baikom',
  });

  void timer(int time, {required bool running}) => writer.add(EventMesg(), {
    EventMesg.fieldTimestamp: time,
    EventMesg.fieldEvent: 0, // timer
    EventMesg.fieldEventType: running ? EventType.start : EventType.stopAll,
    EventMesg.fieldEventGroup: 0,
  });

  timer(start, running: true);
  final hasHeartRate = ridden.any((p) => p.heartRate != null);
  final pending = [...events];
  int? lastSecond;
  for (final point in ridden) {
    // A pause starts at the last point before it, and ends at the first after.
    while (pending.isNotEmpty &&
        (pending.first.paused
            ? pending.first.time.isBefore(point.time)
            : !pending.first.time.isAfter(point.time))) {
      final event = pending.removeAt(0);
      timer(_seconds(event.time), running: !event.paused);
    }
    // FIT times are whole seconds, so keep one point for each.
    final second = _seconds(point.time);
    if (second == lastSecond) continue;
    lastSecond = second;
    writer.add(RecordMesg(), {
      RecordMesg.fieldTimestamp: second,
      RecordMesg.fieldPositionLat: _semicircles(point.latitude),
      RecordMesg.fieldPositionLong: _semicircles(point.longitude),
      RecordMesg.fieldDistance: point.distance,
      RecordMesg.fieldSpeed: point.speed,
      RecordMesg.fieldEnhancedSpeed: point.speed,
      if (hasHeartRate) RecordMesg.fieldHeartRate: point.heartRate,
    });
  }
  for (final event in pending) {
    timer(_seconds(event.time), running: !event.paused);
  }
  // Ends the timer, also if the ride was finished during a pause.
  timer(end, running: false);

  final elapsed = summary.elapsedTime.inMilliseconds / 1000;
  final moving = summary.movingTime.inMilliseconds / 1000;
  writer.add(LapMesg(), {
    LapMesg.fieldMessageIndex: 0,
    LapMesg.fieldTimestamp: end,
    LapMesg.fieldEvent: 9, // lap
    LapMesg.fieldEventType: EventType.stop,
    LapMesg.fieldStartTime: start,
    LapMesg.fieldStartPositionLat: _semicircles(ridden.first.latitude),
    LapMesg.fieldStartPositionLong: _semicircles(ridden.first.longitude),
    LapMesg.fieldEndPositionLat: _semicircles(ridden.last.latitude),
    LapMesg.fieldEndPositionLong: _semicircles(ridden.last.longitude),
    LapMesg.fieldTotalElapsedTime: elapsed,
    LapMesg.fieldTotalTimerTime: moving,
    LapMesg.fieldTotalDistance: summary.distance,
    LapMesg.fieldAvgSpeed: summary.averageSpeed,
    LapMesg.fieldMaxSpeed: summary.maxSpeed,
    LapMesg.fieldLapTrigger: 7, // session end
    LapMesg.fieldSport: Sport.cycling,
    LapMesg.fieldEnhancedAvgSpeed: summary.averageSpeed,
    LapMesg.fieldEnhancedMaxSpeed: summary.maxSpeed,
  });
  writer.add(SessionMesg(), {
    SessionMesg.fieldMessageIndex: 0,
    SessionMesg.fieldTimestamp: end,
    SessionMesg.fieldEvent: 8, // session
    SessionMesg.fieldEventType: EventType.stop,
    SessionMesg.fieldStartTime: start,
    SessionMesg.fieldStartPositionLat: _semicircles(ridden.first.latitude),
    SessionMesg.fieldStartPositionLong: _semicircles(ridden.first.longitude),
    SessionMesg.fieldSport: Sport.cycling,
    SessionMesg.fieldSubSport: 0, // generic
    SessionMesg.fieldTotalElapsedTime: elapsed,
    SessionMesg.fieldTotalTimerTime: moving,
    SessionMesg.fieldTotalDistance: summary.distance,
    SessionMesg.fieldAvgSpeed: summary.averageSpeed,
    SessionMesg.fieldMaxSpeed: summary.maxSpeed,
    SessionMesg.fieldFirstLapIndex: 0,
    SessionMesg.fieldNumLaps: 1,
    SessionMesg.fieldTrigger: 0, // activity end
    SessionMesg.fieldEnhancedAvgSpeed: summary.averageSpeed,
    SessionMesg.fieldEnhancedMaxSpeed: summary.maxSpeed,
  });
  writer.add(ActivityMesg(), {
    ActivityMesg.fieldTimestamp: end,
    ActivityMesg.fieldTotalTimerTime: moving,
    ActivityMesg.fieldNumSessions: 1,
    ActivityMesg.fieldType: 0, // manual
    ActivityMesg.fieldEvent: 26, // activity
    ActivityMesg.fieldEventType: EventType.stop,
    ActivityMesg.fieldLocalTimestamp:
        end + summary.end.toLocal().timeZoneOffset.inSeconds,
  });
  return writer.close();
}

/// Manufacturer ID for apps without their own.
const _development = 255;

/// Seconds since the FIT epoch, 31 December 1989 UTC.
int _seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000 - 631065600;

int _semicircles(double degrees) => (degrees * (1 << 31) / 180).round();

class _Writer {
  final _encode = Encode()..open();
  final _localNumbers = <int, int>{};

  /// Writes [message] with [fields]. Every message of the same type must have
  /// the same fields, because the layout is only written once.
  void add(Mesg message, Map<int, Object?> fields) {
    final isNew = !_localNumbers.containsKey(message.num);
    message.localNum = _localNumbers.putIfAbsent(
      message.num,
      () => _localNumbers.length,
    );
    for (final MapEntry(:key, :value) in fields.entries) {
      message.setFieldValue(key, value);
    }
    if (isNew) {
      _encode.writeMesgDefinition(MesgDefinition.fromMesg(message));
    }
    _encode.writeMesg(message);
  }

  Uint8List close() => _encode.close();
}
