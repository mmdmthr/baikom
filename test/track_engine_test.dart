import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/activity/activity.dart';
import 'package:hello_flutter/ride/gps_fix.dart';
import 'package:hello_flutter/ride/track_engine.dart';

import 'helpers.dart';

/// Keeps what an engine reports, the way the database does.
class Recording {
  Recording(this.engine);

  final TrackEngine engine;
  final points = <int, ActivityPoint>{};
  final events = <PauseEvent>[];

  void add(GpsFix fix) {
    final update = engine.add(fix);
    for (final point in update.points) {
      points[point.seq] = point;
    }
    events.addAll(update.events);
  }

  List<PointStatus> get statuses => [for (final p in points.values) p.status];
}

void main() {
  test('measures distance and speed', () {
    final ride = Recording(TrackEngine());
    for (var s = 0; s <= 100; s++) {
      ride.add(fix(s, s * 5.0, speed: s == 50 ? 9 : 5));
    }
    final summary = ride.engine.summary(at(100))!;
    expect(summary.distance, closeTo(500, 0.5));
    expect(summary.averageSpeed, closeTo(5, 0.01));
    expect(summary.maxSpeed, 9);
    expect(summary.elapsedTime, const Duration(seconds: 100));
    expect(summary.movingTime, const Duration(seconds: 100));
    expect(ride.points[20]!.distance, closeTo(100, 0.1));
  });

  test('has no totals before the first usable fix', () {
    final ride = Recording(TrackEngine())..add(fix(0, 0, accuracy: 50));
    expect(ride.engine.summary(at(5)), isNull);
    ride.add(fix(10, 0));
    expect(ride.engine.start, at(10));
  });

  test('keeps rejected fixes without using them', () {
    final ride = Recording(TrackEngine())
      ..add(fix(0, 0))
      ..add(fix(1, 5, accuracy: 21))
      ..add(fix(0, 5))
      ..add(fix(1, 26))
      ..add(fix(2, 10, accuracy: 20));
    expect(ride.statuses, [
      PointStatus.accepted,
      PointStatus.inaccurate,
      PointStatus.outOfOrder,
      PointStatus.jump,
      PointStatus.accepted,
    ]);
    expect(ride.engine.distance, closeTo(10, 0.1));
  });

  test('derives speed when the phone does not report it', () {
    final ride = Recording(TrackEngine());
    for (var s = 0; s <= 10; s++) {
      ride.add(fix(s, s * 6.0, speed: null));
    }
    expect(ride.engine.distance, closeTo(60, 0.1));
    expect(ride.engine.maxSpeed, closeTo(6, 0.01));
    expect(ride.engine.paused, isFalse);
  });

  test('leaves a pause out of distance and moving time', () {
    final ride = Recording(TrackEngine());
    for (var s = 0; s <= 10; s++) {
      ride.add(fix(s, s * 4.0, speed: 4));
    }
    // Stops at 11 s, which is only certain at 21 s. The position drifts.
    for (var s = 11; s <= 60; s++) {
      ride.add(fix(s, 40 + (s - 11) % 3, speed: 0));
    }
    expect(ride.engine.paused, isTrue);
    expect(ride.engine.distance, closeTo(40, 0.1));
    expect(
      ride.engine.summary(at(60))!.movingTime,
      const Duration(seconds: 11),
    );
    expect(ride.points[11]!.status, PointStatus.accepted);
    expect(ride.points[12]!.status, PointStatus.paused);
    expect(ride.points[13]!.distance, ride.points[11]!.distance);

    // Pushed the bike 20 m while paused, then rode another 40 m.
    for (var s = 61; s <= 71; s++) {
      ride.add(fix(s, 60 + (s - 61) * 4.0, speed: 4));
    }
    expect(ride.points[60]!.status, PointStatus.paused);
    expect(ride.points[61]!.status, PointStatus.accepted);
    expect(ride.points[61]!.distance, ride.points[11]!.distance);
    expect(ride.engine.distance, closeTo(80, 0.1));
    final summary = ride.engine.summary(at(71))!;
    expect(summary.movingTime, const Duration(seconds: 21));
    expect(summary.elapsedTime, const Duration(seconds: 71));
    expect(
      [for (final e in ride.events) (e.time, e.paused)],
      [(at(11), true), (at(61), false)],
    );
  });

  test('a pause by the rider only ends when the rider resumes', () {
    final ride = Recording(TrackEngine());
    for (var s = 0; s <= 10; s++) {
      ride.add(fix(s, s * 5.0));
    }
    ride.events.addAll(ride.engine.pause(at(10)));
    // Pushes the bike 100 m to a shop, and waits there.
    for (var s = 11; s <= 60; s++) {
      ride.add(fix(s, 50 + (s < 30 ? (s - 10) * 5.0 : 100)));
    }
    expect(ride.engine.paused, isTrue);
    expect(ride.engine.distance, closeTo(50, 0.1));
    expect(ride.points[30]!.status, PointStatus.paused);

    ride.events.addAll(ride.engine.resume(at(60)));
    expect(ride.engine.paused, isFalse);
    for (var s = 61; s <= 70; s++) {
      ride.add(fix(s, 150 + (s - 61) * 5.0));
    }
    expect(ride.engine.distance, closeTo(95, 0.1));
    expect(
      ride.engine.summary(at(70))!.movingTime,
      const Duration(seconds: 20),
    );
    expect(
      [for (final e in ride.events) (e.time, e.paused)],
      [(at(10), true), (at(60), false)],
    );
  });

  test('the rider can take over an automatic pause, or end it', () {
    for (final hold in [true, false]) {
      final ride = Recording(TrackEngine());
      for (var s = 0; s <= 30; s++) {
        ride.add(fix(s, 0, speed: s < 10 ? 5 : 0));
      }
      expect(ride.engine.paused, isTrue);
      expect(ride.engine.heldByRider, isFalse);
      if (hold) {
        expect(ride.engine.pause(at(30)), isEmpty);
      } else {
        expect(ride.engine.resume(at(30)).single.time, at(30));
      }
      for (var s = 31; s <= 35; s++) {
        ride.add(fix(s, (s - 31) * 5.0));
      }
      expect(ride.engine.paused, hold);
      expect(ride.engine.distance, closeTo(hold ? 0 : 20, 0.1));
    }
  });

  test('can be paused before the first fix', () {
    final ride = Recording(TrackEngine());
    expect(ride.engine.pause(at(0)), isEmpty);
    ride.add(fix(1, 0));
    expect(ride.engine.summary(at(1)), isNull);
    expect(ride.engine.resume(at(2)), isEmpty);
    ride
      ..add(fix(3, 20))
      ..add(fix(4, 25));
    expect(ride.engine.start, at(3));
    expect(ride.engine.distance, closeTo(5, 0.1));
  });

  test('turning auto-pause off ends the pause', () {
    final ride = Recording(TrackEngine());
    for (var s = 0; s <= 10; s++) {
      ride.add(fix(s, 0, speed: 0));
    }
    expect(ride.engine.paused, isTrue);
    ride.engine.autoPause = false;
    ride.add(fix(11, 0, speed: 0));
    expect(ride.engine.paused, isFalse);
    expect(ride.events.last.time, at(11));
    expect(ride.points[11]!.status, PointStatus.accepted);
  });

  for (final pausedBefore in [false, true]) {
    test('continues a ride interrupted while '
        '${pausedBefore ? 'paused' : 'riding'}', () {
      final before = Recording(TrackEngine());
      for (var s = 0; s <= 10; s++) {
        before.add(fix(s, s * 5.0));
      }
      if (pausedBefore) {
        for (var s = 11; s <= 25; s++) {
          before.add(fix(s, 50, speed: 0));
        }
      }
      final ride =
          Recording(
              TrackEngine.restore([...before.points.values], before.events),
            )
            ..points.addAll(before.points)
            ..events.addAll(before.events);
      expect(ride.engine.distance, before.engine.distance);
      expect(ride.engine.maxSpeed, before.engine.maxSpeed);
      ride.events.addAll(ride.engine.interrupt());
      expect(ride.engine.paused, isTrue);

      // The rider moved 1 km in the meantime.
      for (var s = 100; s <= 110; s++) {
        ride.add(fix(s, 1000 + (s - 100) * 5.0));
      }
      expect(ride.engine.distance, closeTo(100, 0.1));
      expect(
        ride.engine.summary(at(110))!.movingTime,
        Duration(seconds: pausedBefore ? 21 : 20),
      );
      expect(ride.events.map((e) => e.paused), [true, false]);
      expect(ride.points, hasLength(pausedBefore ? 37 : 22));
    });
  }
}
