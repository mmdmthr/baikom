import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'activity/activity_store.dart';
import 'device.dart';
import 'files/file_library.dart';
import 'map/pmtiles.dart';
import 'ride/location_source.dart';
import 'ride/ride_controller.dart';
import 'route/gpx_parser.dart';
import 'route/planned_route.dart';
import 'screens/speedometer_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = await getApplicationDocumentsDirectory();
  final files = await getApplicationSupportDirectory();
  final preferences = SharedPreferencesAsync();
  final device = Device();

  Future<bool?> readSetting(String key) => preferences.getBool(key);
  Future<void> Function(bool) saveSetting(String key) =>
      (value) => preferences.setBool(key, value);
  Future<void> Function(String?) saveName(String key) =>
      (name) => name == null
      ? preferences.remove(key)
      : preferences.setString(key, name);

  final controller = RideController(
    location: const LocationSource(),
    store: await ActivityStore.open('${documents.path}/activities.db'),
    device: device,
    autoPause: await readSetting('auto_pause') ?? true,
    saveAutoPause: saveSetting('auto_pause'),
    keepScreenOn: await readSetting('keep_screen_on') ?? false,
    saveKeepScreenOn: saveSetting('keep_screen_on'),
  );
  final maps = FileLibrary<PmtilesInfo>(
    directory: Directory('${files.path}/maps'),
    extension: 'pmtiles',
    load: PmtilesInfo.read,
    device: device,
    saveSelected: saveName('map'),
  );
  final routes = FileLibrary<PlannedRoute>(
    directory: Directory('${files.path}/routes'),
    extension: 'gpx',
    load: _readRoute,
    device: device,
    saveSelected: saveName('route'),
  );
  runApp(
    BaikomApp(
      controller: controller,
      maps: maps,
      routes: routes,
      oldRides: Directory('${documents.path}/rides'),
      readBattery: () => Battery().batteryLevel,
    ),
  );
  await maps.init(await preferences.getString('map'));
  await routes.init(await preferences.getString('route'));
  await controller.init();
}

/// Long routes take a while to read, so that happens in the background.
Future<PlannedRoute> _readRoute(File file) {
  final path = file.path;
  return Isolate.run(
    () => parseGpx(
      utf8.decode(File(path).readAsBytesSync(), allowMalformed: true),
    ),
  );
}

class BaikomApp extends StatelessWidget {
  const BaikomApp({
    super.key,
    required this.controller,
    required this.maps,
    required this.routes,
    required this.oldRides,
    required this.readBattery,
  });

  final RideController controller;
  final FileLibrary<PmtilesInfo> maps;
  final FileLibrary<PlannedRoute> routes;
  final Directory oldRides;
  final Future<int> Function() readBattery;

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF3F72AF);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Baikom',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: blue, primary: blue),
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: const AppBarTheme(
          backgroundColor: blue,
          foregroundColor: Colors.white,
          centerTitle: true,
        ),
      ),
      home: SpeedometerScreen(
        controller: controller,
        maps: maps,
        routes: routes,
        oldRides: oldRides,
        readBattery: readBattery,
      ),
    );
  }
}
