import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/activity/activity_store.dart';
import 'package:hello_flutter/device.dart';
import 'package:hello_flutter/ride/gps_fix.dart';
import 'package:hello_flutter/ride/location_source.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final t0 = DateTime.utc(2026, 1, 1, 8);

DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

/// A fix [north] metres north of the start, [seconds] after [t0].
GpsFix fix(
  int seconds,
  double north, {
  double? speed = 5,
  double accuracy = 5,
  double? altitude = 120,
}) => GpsFix(
  time: at(seconds),
  latitude: -6.2 + north / 111195.08,
  longitude: 106.8,
  accuracy: accuracy,
  altitude: altitude,
  speed: speed,
);

/// A database that is closed after the test.
Future<ActivityStore> openStore([String path = inMemoryDatabasePath]) async {
  // Without an isolate, it also works within a widget test's fake clock.
  final store = await ActivityStore.open(
    path,
    factory: databaseFactoryFfiNoIsolate,
  );
  addTearDown(store.close);
  return store;
}

Directory tempDirectory() {
  final directory = Directory.systemTemp.createTempSync('baikom');
  addTearDown(() => directory.deleteSync(recursive: true));
  return directory;
}

class FakeLocation extends LocationSource {
  LocationProblem? result;
  int prompts = 0;

  /// The `background` value of each subscription, in order.
  final subscriptions = <bool>[];
  int active = 0;
  StreamController<GpsFix>? _stream;

  @override
  Future<LocationProblem?> prepare({required bool ask}) async {
    if (ask) prompts++;
    return result;
  }

  @override
  Stream<GpsFix> positions({required bool background}) {
    subscriptions.add(background);
    active++;
    return (_stream = StreamController<GpsFix>(
      sync: true,
      onCancel: () => active--,
    )).stream;
  }

  void emit(GpsFix fix) => _stream!.add(fix);
}

class FakeDevice implements Device {
  /// The file that the user will pick.
  File? picked;
  final screen = <bool>[];
  final saved = <String, Uint8List>{};

  @override
  Future<String?> importFile(
    String destination, {
    void Function(double)? onProgress,
  }) async {
    final file = picked;
    if (file == null) return null;
    onProgress?.call(0.5);
    file.copySync(destination);
    return file.uri.pathSegments.last;
  }

  @override
  Future<bool> saveFile(String name, Uint8List bytes) async {
    saved[name] = bytes;
    return true;
  }

  @override
  Future<void> keepScreenOn(bool on) async => screen.add(on);

  @override
  Future<void> requestNotifications() async {}
}
