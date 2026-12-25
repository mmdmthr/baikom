import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/ride/auto_pause.dart';
import 'package:hello_flutter/ride/location_source.dart';
import 'package:hello_flutter/ride/ride_controller.dart';
import 'package:hello_flutter/ride/ride_stats.dart';
import 'package:hello_flutter/ride/ride_store.dart';
import 'package:xml/xml.dart';

import 'helpers.dart';

void main() {
  group('RideStats', () {
    test('measures distance and average speed', () {
      final stats = RideStats();
      for (var s = 0; s <= 100; s++) {
        expect(stats.add(fix(s, s * 5.0)), hasLength(1));
      }
      expect(stats.distanceMeters, closeTo(500, 6));
      expect(stats.averageSpeed, closeTo(5, 0.1));
    });

    test('ignores drift and time while standing still', () {
      final stats = RideStats();
      for (var s = 0; s <= 60; s++) {
        stats.add(fix(s, s.isEven ? 0 : 8, speed: 0.1));
      }
      expect(stats.distanceMeters, 0);
      expect(stats.movingTime, Duration.zero);
    });

    test('rejects inaccurate, repeated and jumping fixes', () {
      final stats = RideStats()..add(fix(0, 0));
      expect(stats.add(fix(1, 5, accuracy: 80)), isEmpty);
      expect(stats.add(fix(0, 5)), isEmpty);
      expect(stats.add(fix(1, 900)), isEmpty);
      expect(stats.distanceMeters, 0);
    });

    test('derives speed when the device does not report it', () {
      final stats = RideStats();
      for (var s = 0; s <= 10; s++) {
        stats.add(fix(s, s * 6.0, speed: 0, speedAccuracy: 0));
      }
      expect(stats.distanceMeters, closeTo(60, 1));
    });
  });

  group('auto-pause', () {
    /// Feeds one speed (km/h) per second and returns when it was paused.
    List<bool> run(List<double> speeds) {
      final pause = AutoPause();
      return [
        for (final (s, kmh) in speeds.indexed)
          () {
            pause.add(t0.add(Duration(seconds: s)), kmh / 3.6);
            return pause.paused;
          }(),
      ];
    }

    test('pauses after 3 seconds and resumes on the second fast reading', () {
      expect(run([20, 0, 0, 0, 0, 0, 5, 5, 20]), [
        ...[false, false, false, false],
        ...[true, true, true],
        ...[false, false],
      ]);
    });

    test('keeps going on slow climbs and brief stops', () {
      expect(run(List.filled(30, 4)), everyElement(isFalse));
      expect(run([10, 0, 0, 3, 0, 0, 3, 10]), everyElement(isFalse));
    });

    test('stays paused through drift and single spikes', () {
      final paused = run([0, 0, 0, 0, 3, 3.5, 1, 6, 0, 3, 6, 1]);
      expect(paused.skip(3), everyElement(isTrue));
    });

    test('does not pause because the signal was lost', () {
      final pause = AutoPause()..add(t0, 0);
      pause.add(t0.add(const Duration(minutes: 1)), 0);
      expect(pause.paused, isFalse);
      // A sparse signal must still be able to end a pause.
      pause.add(t0.add(const Duration(seconds: 63)), 0);
      expect(pause.paused, isTrue);
      pause.add(t0.add(const Duration(seconds: 80)), 5);
      pause.add(t0.add(const Duration(seconds: 90)), 5);
      expect(pause.paused, isFalse);
    });

    test('leaves the stop out of distance and moving time', () {
      final stats = RideStats(autoPause: true);
      for (var s = 0; s <= 10; s++) {
        stats.add(fix(s, s * 4.0, speed: 4));
      }
      for (var s = 11; s <= 60; s++) {
        stats.add(fix(s, 40 + (s % 3), speed: 0));
      }
      expect(stats.paused, isTrue);
      expect(stats.distanceMeters, closeTo(40, 0.5));

      // Rolled the bike 30 m while paused, then rode another 40 m.
      expect(stats.add(fix(61, 70, speed: 4)), isEmpty);
      expect(stats.add(fix(62, 74, speed: 4)), hasLength(2));
      for (var s = 63; s <= 71; s++) {
        stats.add(fix(s, 70 + (s - 61) * 4.0, speed: 4));
      }
      expect(stats.distanceMeters, closeTo(80, 0.5));
      expect(stats.movingTime, const Duration(seconds: 20));
      expect(stats.averageSpeed, closeTo(4, 0.05));
    });

    test('turning it off ends the pause', () {
      final stats = RideStats(autoPause: true);
      for (var s = 0; s <= 10; s++) {
        stats.add(fix(s, 0, speed: 0));
      }
      expect(stats.paused, isTrue);
      stats.autoPause = false;
      expect(stats.add(fix(11, 0, speed: 0)), hasLength(1));
      expect(stats.paused, isFalse);
    });
  });

  group('storage', () {
    late Directory dir;
    late RideStore store;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('baikom');
      store = RideStore(Directory('${dir.path}/rides'));
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('writes a GPX file', () {
      final file =
          (store.create(t0)
                ..add(fix(0, 0))
                ..add(fix(1, 5, altitude: 0)))
              .finish()!;
      final gpx = file.readAsStringSync();
      expect(
        gpx,
        contains(
          '<trkpt lat="-6.2000000" lon="106.8000000"><ele>120.0</ele>'
          '<time>2026-01-01T08:00:00.000Z</time></trkpt>',
        ),
      );
      expect('<ele>'.allMatches(gpx), hasLength(1));
      expect(gpx, endsWith('</trkseg></trk></gpx>\n'));
      expect(store.list().single.path, file.path);
    });

    test('recovers an interrupted ride, dropping a half-written point', () {
      store.create(t0).add(fix(0, 0));
      final part = store.directory.listSync().single as File;
      part.writeAsStringSync('<trkpt lat="-6.', mode: FileMode.append);
      expect(store.list(), isEmpty);

      store.recover();
      final gpx = store.list().single.readAsStringSync();
      expect('<trkpt'.allMatches(gpx), hasLength(1));
      expect(gpx, endsWith('</trkpt>\n</trkseg></trk></gpx>\n'));
    });

    test('controller records only between start and stop', () async {
      final location = FakeLocation();
      final ride = RideController(location: location, store: store);
      addTearDown(ride.dispose);
      await ride.init();
      location.emit(fix(0, 0));
      expect(ride.speedKmh, 18);
      expect(ride.altitude, 120);

      await ride.start();
      for (var s = 1; s <= 11; s++) {
        location.emit(fix(s, s * 5.0));
      }
      // Going to the background must not interrupt a recording.
      await ride.setForeground(false);
      expect(location.active, 1);
      final file = await ride.stop();

      expect('<trkpt'.allMatches(file!.readAsStringSync()), hasLength(11));
      expect(ride.stats.distanceMeters, closeTo(50, 1));
      expect(location.subscriptions, [false, true]);
      expect(location.active, 0);
      await ride.setForeground(true);
      expect(location.subscriptions, [false, true, false]);
      expect(location.active, 1);
    });

    test('controller pauses the clock and splits the track', () async {
      var clock = DateTime(2026, 1, 1, 15);
      final location = FakeLocation();
      final ride = RideController(
        location: location,
        store: store,
        now: () => clock,
      );
      addTearDown(ride.dispose);
      await ride.start();
      final startedAt = clock;
      void at(int second, double north, double speed) {
        clock = startedAt.add(Duration(seconds: second));
        location.emit(fix(second, north, speed: speed));
      }

      for (var s = 0; s <= 10; s++) {
        at(s, s * 5.0, 5);
      }
      for (var s = 11; s <= 40; s++) {
        at(s, 50, 0);
      }
      expect(ride.isPaused, isTrue);
      // The stop began at 11 s although it was detected at 14 s.
      expect(ride.rideTime, const Duration(seconds: 11));
      expect(ride.totalTime, const Duration(seconds: 40));

      // Killed while paused: the ride so far must be recoverable.
      final part = store.directory.listSync().single as File;
      final copy = RideStore(Directory('${dir.path}/copy'))
        ..directory.createSync();
      part.copySync('${copy.directory.path}/a.gpx.part');
      copy.recover();
      expect(
        XmlDocument.parse(
          copy.list().single.readAsStringSync(),
        ).findAllElements('trkpt'),
        hasLength(14),
      );

      for (var s = 41; s <= 50; s++) {
        at(s, 50 + (s - 41) * 5.0, 5);
      }
      expect(ride.isPaused, isFalse);
      expect(ride.rideTime, const Duration(seconds: 20));
      final gpx = XmlDocument.parse((await ride.stop())!.readAsStringSync());
      expect(gpx.findAllElements('trkseg').map((e) => e.childElements.length), [
        14,
        10,
      ]);
      expect(ride.rideTime, const Duration(seconds: 20));
      expect(ride.totalTime, const Duration(seconds: 50));
    });

    test('does not record without permission or without a fix', () async {
      final location = FakeLocation()..result = LocationProblem.denied;
      final ride = RideController(location: location, store: store);
      addTearDown(ride.dispose);
      await ride.start();
      expect(ride.isRecording, isFalse);
      expect(ride.problem, LocationProblem.denied);

      // Dismissing the permission dialog resumes the app.
      await ride.setForeground(true);
      expect(location.prompts, 1);

      location.result = null;
      await ride.start();
      expect(ride.isRecording, isTrue);
      expect(await ride.stop(), isNull);
      expect(store.directory.listSync(), isEmpty);
    });
  });
}
