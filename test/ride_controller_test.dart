import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/activity/activity.dart';
import 'package:hello_flutter/activity/activity_store.dart';
import 'package:hello_flutter/ride/location_source.dart';
import 'package:hello_flutter/ride/ride_controller.dart';

import 'helpers.dart';

void main() {
  late ActivityStore store;
  late FakeLocation location;
  late FakeDevice device;
  setUp(() async {
    store = await openStore();
    location = FakeLocation();
    device = FakeDevice();
  });

  RideController controller({
    DateTime Function() now = DateTime.now,
    bool keepScreenOn = false,
  }) {
    final ride = RideController(
      location: location,
      store: store,
      device: device,
      keepScreenOn: keepScreenOn,
      now: now,
    );
    addTearDown(ride.dispose);
    return ride;
  }

  test('records only between start and stop', () async {
    var clock = 0;
    // The phone's clock is an hour ahead of the GPS clock.
    final ride = controller(now: () => at(3600 + clock));
    void emit(int second) {
      clock = second;
      location.emit(fix(second, second * 5.0));
    }

    await ride.init();
    emit(0);
    expect(ride.speedKmh, 18);
    expect(ride.altitude, 120);

    await ride.start();
    for (var s = 1; s <= 11; s++) {
      emit(s);
    }
    // Going to the background must not interrupt a recording.
    await ride.setForeground(false);
    expect(location.active, 1);
    clock = 13;
    expect(ride.summary!.elapsedTime, const Duration(seconds: 12));
    expect(await ride.stop(), isTrue);

    final activity = (await store.finished()).single;
    expect(activity.summary.start, at(1));
    expect(activity.summary.end, at(13));
    expect(activity.summary.distance, closeTo(50, 0.1));
    expect(ride.summary!.distance, activity.summary.distance);
    final points = await store.points(activity.id);
    expect(points, hasLength(11));
    expect(points.first.time, at(1));
    expect(points.first.altitude, 120);
    expect(points.last.distance, closeTo(50, 0.1));

    expect(location.subscriptions, [false, true]);
    expect(location.active, 0);
    await ride.setForeground(true);
    expect(location.subscriptions, [false, true, false]);
    expect(location.active, 1);
  });

  test(
    'saves pauses, also for points saved before they were certain',
    () async {
      var clock = 0;
      final ride = controller(now: () => at(clock));
      await ride.start();
      for (var s = 0; s <= 40; s++) {
        clock = s;
        final stopped = s > 10 && s < 31;
        location.emit(fix(s, s <= 10 ? s * 5.0 : 50, speed: stopped ? 0 : 5));
        if (s == 25) expect(ride.isPaused, isTrue);
      }
      expect(ride.isPaused, isFalse);
      await ride.stop();

      final activity = (await store.finished()).single;
      expect(activity.summary.movingTime, const Duration(seconds: 20));
      expect(activity.summary.elapsedTime, const Duration(seconds: 40));
      final events = await store.events(activity.id);
      expect(
        [for (final e in events) (e.time, e.paused)],
        [(at(11), true), (at(31), false)],
      );
      final points = await store.points(activity.id);
      expect(points, hasLength(41));
      expect(
        [
          for (final p in points)
            if (p.status == PointStatus.paused) p.seq,
        ],
        [for (var s = 12; s <= 30; s++) s],
      );
    },
  );

  group('after an interruption', () {
    setUp(() async {
      final ride = controller();
      await ride.start();
      for (var s = 0; s <= 10; s++) {
        location.emit(fix(s, s * 5.0));
      }
      // Killed: nothing is stopped or finished.
      await store.unfinished();
      location = FakeLocation();
    });

    test('a ride can be resumed', () async {
      final ride = controller(now: () => at(110));
      await ride.init();
      expect(ride.hasUnfinished, isTrue);
      expect(ride.isRecording, isFalse);
      expect(await store.finished(), isEmpty);

      await ride.resumeUnfinished();
      expect(ride.hasUnfinished, isFalse);
      expect(ride.isRecording, isTrue);
      for (var s = 100; s <= 110; s++) {
        location.emit(fix(s, 500 + (s - 100) * 5.0));
      }
      await ride.stop();
      final summary = (await store.finished()).single.summary;
      expect(summary.start, t0);
      expect(summary.distance, closeTo(100, 0.1));
      expect(summary.elapsedTime, const Duration(seconds: 110));
      expect(summary.movingTime, const Duration(seconds: 20));
    });

    test('a ride can be finished', () async {
      final ride = controller();
      await ride.init();
      await ride.finishUnfinished();
      expect(ride.hasUnfinished, isFalse);
      final summary = (await store.finished()).single.summary;
      expect(summary.end, at(10));
      expect(summary.distance, closeTo(50, 0.1));
    });

    test('starting a new ride finishes the old one', () async {
      final ride = controller();
      await ride.init();
      await ride.start();
      expect(await store.finished(), hasLength(1));
      expect(ride.isRecording, isTrue);
      expect(ride.summary, isNull);
    });
  });

  test('does not record without permission or without a fix', () async {
    location.result = LocationProblem.denied;
    final ride = controller();
    await ride.start();
    expect(ride.isRecording, isFalse);
    expect(ride.problem, LocationProblem.denied);

    // Dismissing the permission dialog resumes the app.
    await ride.setForeground(true);
    expect(location.prompts, 1);

    location.result = null;
    await ride.start();
    expect(ride.isRecording, isTrue);
    expect(await ride.stop(), isFalse);
    expect(ride.error, isNull);
    expect(await store.finished(), isEmpty);
    expect(await store.unfinished(), isEmpty);
  });

  test('keeps the screen on only during a ride', () async {
    final ride = controller(keepScreenOn: true);
    await ride.start();
    expect(device.screen.last, isTrue);
    ride.keepScreenOn = false;
    expect(device.screen.last, isFalse);
    ride.keepScreenOn = true;
    await ride.stop();
    expect(device.screen.last, isFalse);
  });

  test('deletes a ride with its points', () async {
    final ride = controller();
    await ride.start();
    location.emit(fix(0, 0));
    await ride.stop();
    final id = (await store.finished()).single.id;
    await store.delete(id);
    expect(await store.finished(), isEmpty);
    expect(await store.points(id), isEmpty);
  });
}
