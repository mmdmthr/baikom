import 'dart:io';

import 'package:fit_sdk/fit_sdk.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/activity/activity.dart';
import 'package:hello_flutter/fit/fit_exporter.dart';
import 'package:hello_flutter/ride/track_engine.dart';

import 'helpers.dart';

int fitTime(int seconds) =>
    at(seconds).millisecondsSinceEpoch ~/ 1000 - 631065600;

void main() {
  // Rides from 0 to 20 s, stops until 60 s and rides on until 80 s.
  final engine = TrackEngine();
  final points = <int, ActivityPoint>{};
  final events = <PauseEvent>[];
  for (var s = 0; s <= 80; s++) {
    final riding = s <= 20 || s >= 60;
    final update = engine.add(
      fix(
        s,
        s <= 20 ? s * 5.0 : (s < 60 ? 100 : 100 + (s - 60) * 5.0),
        speed: riding ? 5 : 0,
        accuracy: s == 5 ? 50 : 5,
      ),
    );
    for (final point in update.points) {
      points[point.seq] = point;
    }
    events.addAll(update.events);
  }
  final summary = engine.summary(at(80))!;
  final bytes = encodeFit(summary, [...points.values], events);
  // For checking the file with another decoder.
  if (Platform.environment['BAIKOM_FIT_OUTPUT'] case final path?) {
    File(path).writeAsBytesSync(bytes);
  }

  final messages = <Mesg>[];
  (Decode()..onMesg = messages.add).read(bytes);
  Iterable<Mesg> all(int num) => messages.where((m) => m.num == num);

  test('has every message in the right order', () {
    expect(messages.first.num, MesgNum.fileId);
    expect(messages.skip(messages.length - 3).map((m) => m.num), [
      MesgNum.lap,
      MesgNum.session,
      MesgNum.activity,
    ]);
    expect(all(MesgNum.deviceInfo), hasLength(1));
    expect(messages.first.getFieldValue(FileIdMesg.fieldManufacturer), 255);
  });

  test('has timer events around the pause', () {
    expect(
      [
        for (final e in all(MesgNum.event))
          (
            e.getFieldValue(EventMesg.fieldTimestamp),
            e.getFieldValue(EventMesg.fieldEventType),
          ),
      ],
      [
        (fitTime(0), EventType.start),
        (fitTime(21), EventType.stopAll),
        (fitTime(60), EventType.start),
        (fitTime(80), EventType.stopAll),
      ],
    );
    // The stop comes after the last point before it.
    final stop = messages.indexWhere(
      (m) =>
          m.num == MesgNum.event &&
          m.getFieldValue(EventMesg.fieldEventType) == EventType.stopAll,
    );
    expect(messages[stop - 1].getFieldValue(253), fitTime(21));
    expect(messages[stop + 1].num, MesgNum.event);
    expect(messages[stop + 2].getFieldValue(253), fitTime(60));
  });

  test('has only the ridden points, with the right values', () {
    final records = all(MesgNum.record).toList();
    // 0 to 21 without the rejected one, and 60 to 80.
    expect(records, hasLength(21 + 21));
    final r = records[10];
    final p = points[11]!;
    num value(int field) => r.getFieldValue(field)! as num;
    expect(value(RecordMesg.fieldTimestamp), fitTime(11));
    expect(
      value(RecordMesg.fieldPositionLat) * 180 / (1 << 31),
      closeTo(p.latitude, 1e-6),
    );
    expect(
      value(RecordMesg.fieldPositionLong) * 180 / (1 << 31),
      closeTo(p.longitude, 1e-6),
    );
    expect(value(RecordMesg.fieldDistance), closeTo(55, 0.05));
    expect(value(RecordMesg.fieldSpeed), 5);
    expect(value(RecordMesg.fieldEnhancedSpeed), 5);
    for (final field in [
      RecordMesg.fieldAltitude,
      RecordMesg.fieldEnhancedAltitude,
      RecordMesg.fieldHeartRate,
      RecordMesg.fieldCadence,
    ]) {
      expect(r.getField(field), isNull);
    }
  });

  test('has the totals', () {
    final session = all(MesgNum.session).single;
    num value(int field) => session.getFieldValue(field)! as num;
    expect(value(SessionMesg.fieldSport), Sport.cycling);
    expect(value(SessionMesg.fieldStartTime), fitTime(0));
    expect(value(SessionMesg.fieldTotalElapsedTime), 80);
    expect(value(SessionMesg.fieldTotalTimerTime), 41);
    expect(
      value(SessionMesg.fieldTotalDistance),
      closeTo(summary.distance, 0.01),
    );
    expect(value(SessionMesg.fieldAvgSpeed), closeTo(200 / 41, 0.01));
    expect(value(SessionMesg.fieldMaxSpeed), 5);
    final lap = all(MesgNum.lap).single;
    expect(lap.getFieldValue(LapMesg.fieldTotalTimerTime), 41);
  });

  test('includes heart rate only where there is one', () {
    final [a, b, ...] = [...points.values];
    final messages = <Mesg>[];
    final withHeartRate = ActivityPoint(
      seq: b.seq,
      time: b.time,
      latitude: b.latitude,
      longitude: b.longitude,
      speed: b.speed,
      distance: b.distance,
      accuracy: b.accuracy,
      status: b.status,
      heartRate: 140,
    );
    (Decode()..onMesg = messages.add).read(
      encodeFit(summary, [a, withHeartRate], const []),
    );
    expect(
      [
        for (final m in messages)
          if (m.num == MesgNum.record)
            m.getFieldValue(RecordMesg.fieldHeartRate),
      ],
      [null, 140],
    );
  });
}
