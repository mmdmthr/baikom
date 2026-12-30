# Baikom

Baikom is a lightweight bicycle computer app designed to turn your smartphone into a reliable cycling companion. It provides essential ride metrics, GPS tracking, and offline mapping to help cyclists navigate and track their rides without relying on dedicated cycling hardware.

The name **Baikom** is a play on "Bike Computer" combined with the Indonesian word *baik*, meaning "good" — reflecting the goal of making cycling technology accessible, practical, and enjoyable.

## Preparing a map

Baikom reads maps from PMTiles files that you cut out of a [Protomaps](https://docs.protomaps.com/basemaps/downloads) build on a computer, using the [`pmtiles`](https://github.com/protomaps/go-pmtiles/releases) tool. Pick a recent build from <https://maps.protomaps.com/builds/>. For Yogyakarta (about 32 MB):

```sh
pmtiles extract https://build.protomaps.com/20261228.pmtiles yogyakarta.pmtiles \
  --bbox=110.25,-7.95,110.55,-7.55 --maxzoom=15
```

Copy the file to the phone, then import it in the app under **Menu › Maps**. Routes are GPX files and are imported under **Menu › Routes**.

The map style, fonts and icons are part of the app, in `assets/map`. They are made by `tool/build_map_assets.sh` and match version 4 of the Protomaps tiles.

## Code

| Folder | Contents |
|---|---|
| `lib/ride` | GPS readings, the track engine (distance, pauses, filters) and the recording of a ride |
| `lib/activity` | Recorded rides and their SQLite database |
| `lib/fit` | FIT export |
| `lib/route` | Planned routes and the GPX parser |
| `lib/map` | Offline map |
| `lib/files` | Imported map and route files |
| `lib/screens`, `lib/widgets` | User interface |

`flutter test` runs the tests. To also check the track engine against a real ride exported from Zepp, which isn't in this repository:

```sh
BAIKOM_REFERENCE_RIDE=/path/to/ride.fit flutter test test/reference_ride_test.dart
```

## Releasing

A release is signed with a key that isn't in this repository. Create `android/key.properties`, which Git ignores:

```properties
storeFile=/path/to/baikom-release.jks
keyAlias=baikom
storePassword=...
keyPassword=...
```

Then raise the version in `pubspec.yaml` and run `flutter build apk --release --target-platform android-arm64 --split-per-abi`. Without `key.properties` the build is signed with the debug key, which is only good for testing: Android doesn't install an update that has a different key.
