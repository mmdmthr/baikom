import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:hello_flutter/ride/location_source.dart';

final t0 = DateTime.utc(2026, 1, 1, 8);

/// A fix [north] metres north of the start, [seconds] after [t0].
Position fix(
  int seconds,
  double north, {
  double speed = 5,
  double speedAccuracy = 0.5,
  double accuracy = 5,
  double altitude = 120,
}) => Position(
  latitude: -6.2 + north / 111319.49,
  longitude: 106.8,
  timestamp: t0.add(Duration(seconds: seconds)),
  accuracy: accuracy,
  altitude: altitude,
  altitudeAccuracy: altitude == 0 ? 0 : 3,
  heading: 0,
  headingAccuracy: 0,
  speed: speed,
  speedAccuracy: speedAccuracy,
);

class FakeLocation extends LocationSource {
  LocationProblem? result;
  int prompts = 0;

  /// The `background` value of each subscription, in order.
  final subscriptions = <bool>[];
  int active = 0;
  StreamController<Position>? _stream;

  @override
  Future<LocationProblem?> prepare({required bool ask}) async {
    if (ask) prompts++;
    return result;
  }

  @override
  Stream<Position> positions({required bool background}) {
    subscriptions.add(background);
    active++;
    return (_stream = StreamController<Position>(
      sync: true,
      onCancel: () => active--,
    )).stream;
  }

  void emit(Position position) => _stream!.add(position);
}
