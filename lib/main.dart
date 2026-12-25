import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'ride/location_source.dart';
import 'ride/ride_controller.dart';
import 'ride/ride_store.dart';
import 'screens/speedometer_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = await getApplicationDocumentsDirectory();
  final controller = RideController(
    location: const LocationSource(),
    store: RideStore(Directory('${documents.path}/rides')),
  );
  runApp(
    BaikomApp(
      controller: controller,
      readBattery: () => Battery().batteryLevel,
    ),
  );
  await controller.init();
}

class BaikomApp extends StatelessWidget {
  const BaikomApp({
    super.key,
    required this.controller,
    required this.readBattery,
  });

  final RideController controller;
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
      home: SpeedometerScreen(controller: controller, readBattery: readBattery),
    );
  }
}
