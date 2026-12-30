import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'gps_fix.dart';

enum LocationProblem { serviceDisabled, denied, deniedForever }

/// Wraps geolocator so the rest of the app can be tested without a device.
class LocationSource {
  const LocationSource();

  /// Returns null when location is usable. With [ask] set, requests permission
  /// if it is missing.
  Future<LocationProblem?> prepare({required bool ask}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationProblem.serviceDisabled;
    }
    var permission = await Geolocator.checkPermission();
    if (ask && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return switch (permission) {
      LocationPermission.denied => LocationProblem.denied,
      LocationPermission.deniedForever => LocationProblem.deniedForever,
      _ => null,
    };
  }

  Future<void> openSettings(LocationProblem problem) async {
    if (problem == LocationProblem.serviceDisabled) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  /// Emits about one fix per second. With [background] set, fixes keep coming
  /// while the screen is off or another app is open.
  Stream<GpsFix> positions({required bool background}) =>
      Geolocator.getPositionStream(
        locationSettings: switch (defaultTargetPlatform) {
          TargetPlatform.android => AndroidSettings(
            accuracy: LocationAccuracy.best,
            intervalDuration: const Duration(seconds: 1),
            // Otherwise Android reports height above the ellipsoid, which can
            // be tens of metres away from the altitude on a map.
            useMSLAltitude: true,
            foregroundNotificationConfig: background
                ? const ForegroundNotificationConfig(
                    notificationTitle: 'Recording ride',
                    notificationText: 'Baikom is recording your GPS track.',
                    notificationChannelName: 'Ride recording',
                    enableWakeLock: true,
                    setOngoing: true,
                  )
                : null,
          ),
          TargetPlatform.iOS => AppleSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            activityType: ActivityType.fitness,
            pauseLocationUpdatesAutomatically: false,
            allowBackgroundLocationUpdates: background,
            showBackgroundLocationIndicator: background,
          ),
          _ => const LocationSettings(accuracy: LocationAccuracy.best),
        },
      ).map(fixFromPosition);
}

/// Geolocator reports a missing value as 0, with an accuracy of 0.
GpsFix fixFromPosition(Position p) => GpsFix(
  time: p.timestamp,
  latitude: p.latitude,
  longitude: p.longitude,
  accuracy: p.accuracy,
  speed: p.speed > 0 || p.speedAccuracy > 0 ? p.speed : null,
  altitude: p.altitude == 0 && p.altitudeAccuracy <= 0 ? null : p.altitude,
);
