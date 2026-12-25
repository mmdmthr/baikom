import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/ride/location_source.dart';
import 'package:hello_flutter/ride/ride_controller.dart';
import 'package:hello_flutter/ride/ride_stats.dart';
import 'package:hello_flutter/ride/ride_store.dart';

import 'helpers.dart';

void main() {
  group('RideStats', () {
    test('measures distance and average speed', () {
      final stats = RideStats();
      for (var s = 0; s <= 100; s++) {
        expect(stats.add(fix(s, s * 5.0)), isTrue);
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
      expect(stats.add(fix(1, 5, accuracy: 80)), isFalse);
      expect(stats.add(fix(0, 5)), isFalse);
      expect(stats.add(fix(1, 900)), isFalse);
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
