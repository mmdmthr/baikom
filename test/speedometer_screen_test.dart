import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/main.dart';
import 'package:hello_flutter/ride/location_source.dart';
import 'package:hello_flutter/ride/ride_controller.dart';
import 'package:hello_flutter/ride/ride_store.dart';

import 'helpers.dart';

/// Stream cancellation completes outside the fake clock, so let it run.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final size in const [Size(360, 740), Size(740, 360), Size(320, 480)]) {
    testWidgets('shows live values and records at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final dir = Directory.systemTemp.createTempSync('baikom');
      addTearDown(() => dir.deleteSync(recursive: true));
      final location = FakeLocation();
      final ride = RideController(location: location, store: RideStore(dir));

      await tester.pumpWidget(
        BaikomApp(controller: ride, readBattery: () async => 39),
      );
      await ride.init();
      await tester.pump();
      expect(find.text('39'), findsOneWidget);
      expect(find.text('-'), findsOneWidget);
      expect(find.text('Waiting for GPS signal…'), findsOneWidget);

      location.emit(fix(0, 0, speed: 6.834));
      await tester.pump();
      expect(find.text('24.6'), findsOneWidget);
      expect(find.text('120'), findsOneWidget);
      expect(find.text('Waiting for GPS signal…'), findsNothing);

      await tester.tap(find.byIcon(Icons.play_arrow));
      await settle(tester);
      for (var s = 1; s <= 21; s++) {
        location.emit(fix(s, s * 6.0, speed: 6));
      }
      await tester.pump();
      expect(find.text('0.12'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.stop));
      await settle(tester);
      expect(find.text('Ride saved'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.textContaining('ride-2'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      ride.dispose();
    });
  }

  testWidgets('explains missing permission', (tester) async {
    final dir = Directory.systemTemp.createTempSync('baikom');
    addTearDown(() => dir.deleteSync(recursive: true));
    final location = FakeLocation()..result = LocationProblem.denied;
    final ride = RideController(location: location, store: RideStore(dir));
    await tester.pumpWidget(
      BaikomApp(controller: ride, readBattery: () async => 39),
    );
    await ride.init();
    await tester.pump();
    expect(find.textContaining('needs location access'), findsOneWidget);

    location.result = null;
    await tester.tap(find.text('ALLOW'));
    await tester.pump();
    expect(find.textContaining('needs location access'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    ride.dispose();
  });
}
