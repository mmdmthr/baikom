import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/activity/activity_store.dart';
import 'package:hello_flutter/files/file_library.dart';
import 'package:hello_flutter/main.dart';
import 'package:hello_flutter/map/pmtiles.dart';
import 'package:hello_flutter/ride/location_source.dart';
import 'package:hello_flutter/ride/ride_controller.dart';
import 'package:hello_flutter/route/planned_route.dart';

import 'helpers.dart';

/// The database and stream cancellation complete outside the fake clock, and what
/// follows them within it, so let both run in turns.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// The app with files in a temporary folder.
class TestApp {
  TestApp(this.store, {Future<void> Function(bool)? saveAutoPause}) {
    ride = RideController(
      location: location,
      store: store,
      device: device,
      saveAutoPause: saveAutoPause,
    );
  }

  final ActivityStore store;
  final location = FakeLocation();
  final device = FakeDevice();
  final directory = tempDirectory();
  late final RideController ride;

  FileLibrary<T> _library<T>(String name) => FileLibrary<T>(
    directory: directory,
    extension: name,
    load: (_) async => throw const FormatException('Not used here'),
    device: device,
    saveSelected: (_) async {},
  );

  late final widget = BaikomApp(
    controller: ride,
    maps: _library<PmtilesInfo>('pmtiles'),
    routes: _library<PlannedRoute>('gpx'),
    oldRides: directory,
    readBattery: () async => 39,
  );
}

Future<TestApp> createApp(
  WidgetTester tester, {
  Future<void> Function(bool)? saveAutoPause,
}) async {
  final store = await tester.runAsync(openStore);
  return TestApp(store!, saveAutoPause: saveAutoPause);
}

void main() {
  for (final size in const [Size(360, 740), Size(740, 360), Size(320, 480)]) {
    testWidgets('shows live values and records at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final app = await createApp(tester);
      final TestApp(:ride, :location) = app;

      await tester.pumpWidget(app.widget);
      await tester.runAsync(ride.init);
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

      expect(find.textContaining('PAUSED'), findsNothing);
      expect(find.text('STOP'), findsNothing);
      for (var s = 22; s <= 40; s++) {
        location.emit(fix(s, 126, speed: 0));
      }
      await tester.pump();
      expect(find.text('AUTO-PAUSED'), findsOneWidget);
      expect(find.textContaining('total 0:00:'), findsOneWidget);

      // The rider resumes and pauses by hand.
      await tester.tap(find.byTooltip('Resume ride'));
      await settle(tester);
      expect(find.text('STOP'), findsNothing);
      await tester.tap(find.byTooltip('Pause ride'));
      await settle(tester);
      expect(find.text('PAUSED'), findsOneWidget);
      await tester.tap(find.text('STOP'));
      await settle(tester);
      expect(find.text('Ride saved'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saved rides'));
      await tester.pumpAndSettle();
      await settle(tester);
      expect(find.textContaining('· 0.12 km'), findsOneWidget);
      await tester.tap(find.byTooltip('Export or delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save FIT file'));
      await settle(tester);
      expect(
        app.device.saved.keys.single,
        matches(RegExp(r'^Baikom-.*\.fit$')),
      );

      await tester.pumpWidget(const SizedBox());
      ride.dispose();
    });
  }

  testWidgets('auto-pause can be switched off', (tester) async {
    final saved = <bool>[];
    final app = await createApp(
      tester,
      saveAutoPause: (value) async => saved.add(value),
    );
    final ride = app.ride;
    await tester.pumpWidget(app.widget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto-pause'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
    expect(saved, [false]);
    await tester.pumpWidget(const SizedBox());
    ride.dispose();
  });

  testWidgets('explains missing permission', (tester) async {
    final app = await createApp(tester);
    final TestApp(:ride, :location) = app;
    location.result = LocationProblem.denied;
    await tester.pumpWidget(app.widget);
    await tester.runAsync(ride.init);
    await tester.pump();
    expect(find.textContaining('needs location access'), findsOneWidget);

    location.result = null;
    await tester.tap(find.text('ALLOW'));
    await settle(tester);
    expect(find.textContaining('needs location access'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    ride.dispose();
  });

  testWidgets('offers to resume an interrupted ride', (tester) async {
    final app = await createApp(tester);
    final TestApp(:ride, :location, :store) = app;
    await tester.runAsync(() => store.create(t0));
    await tester.pumpWidget(app.widget);
    await tester.runAsync(ride.init);
    await tester.pump();
    expect(find.textContaining('interrupted'), findsOneWidget);
    await tester.tap(find.text('RESUME'));
    await settle(tester);
    expect(find.textContaining('interrupted'), findsNothing);
    expect(ride.isRecording, isTrue);
    location.emit(fix(0, 0));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    ride.dispose();
  });
}
