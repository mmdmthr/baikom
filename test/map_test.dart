import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/map/map_style.dart';
import 'package:hello_flutter/map/pmtiles.dart';
import 'package:hello_flutter/route/planned_route.dart';

import 'helpers.dart';

Uint8List pmtiles({
  List<String> layers = const ['earth', 'roads', 'places'],
  int tileType = 1,
}) {
  final metadata = gzip.encode(
    utf8.encode(
      jsonEncode({
        'vector_layers': [
          for (final id in layers) {'id': id},
        ],
      }),
    ),
  );
  final header = ByteData(127);
  for (final (i, c) in latin1.encode('PMTiles').indexed) {
    header.setUint8(i, c);
  }
  header
    ..setUint8(7, 3)
    ..setUint64(24, 127, Endian.little)
    ..setUint64(32, metadata.length, Endian.little)
    ..setUint64(56, 127 + metadata.length, Endian.little)
    ..setUint64(64, 10, Endian.little)
    ..setUint8(97, 2)
    ..setUint8(99, tileType)
    ..setInt32(102, 1102500000, Endian.little)
    ..setInt32(106, -79500000, Endian.little)
    ..setInt32(110, 1105500000, Endian.little)
    ..setInt32(114, -75500000, Endian.little);
  return Uint8List.fromList([
    ...header.buffer.asUint8List(),
    ...metadata,
    ...List.filled(10, 0),
  ]);
}

void main() {
  group('PMTiles', () {
    Future<PmtilesInfo> read(List<int> bytes) => PmtilesInfo.read(
      File('${tempDirectory().path}/a')..writeAsBytesSync(bytes),
    );

    test('reads the area of the map', () async {
      final info = await read(pmtiles());
      expect(
        (info.west, info.south, info.east, info.north),
        (110.25, -7.95, 110.55, -7.55),
      );
    });

    test('rejects files that would show a blank map', () {
      final good = pmtiles();
      for (final (bytes, message) in [
        (<int>[], 'not a PMTiles'),
        (List.filled(200, 1), 'not a PMTiles'),
        (good.sublist(0, good.length - 1), 'incomplete'),
        (pmtiles(tileType: 2), 'different type'),
        (pmtiles(layers: ['transportation', 'water']), 'different type'),
      ]) {
        expect(
          read(bytes),
          throwsA(
            isFormatException.having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );
      }
    });
  });

  group('style', () {
    final bundled = File('assets/map/style.json').readAsStringSync();
    Map<String, dynamic> build(String? path) =>
        jsonDecode(offlineStyle(bundled, path)) as Map<String, dynamic>;

    test('uses only local files', () {
      final style = offlineStyle(bundled, '/data/maps/a.pmtiles');
      expect(style, isNot(matches(RegExp('https?://'))));
      expect(
        (jsonDecode(style) as Map)['sources']['protomaps']['url'],
        'pmtiles://file:///data/maps/a.pmtiles',
      );
    });

    test('names fonts in lists, without which there are no labels', () {
      for (final layer in build('/a')['layers'] as List) {
        final layout = (layer as Map)['layout'] as Map?;
        if (layout?['text-font'] case final font?) {
          expect(font, isList, reason: '${layer['id']}');
        }
      }
    });

    test('has the fonts and icons that it refers to', () {
      const root = 'asset://flutter_assets/';
      final style = build('/a');
      final fonts = RegExp(
        r'"(noto-[a-z]+)"',
      ).allMatches(jsonEncode(style['layers'])).map((m) => m[1]!).toSet();
      expect(fonts, contains('noto-regular'));
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final font in fonts) {
        final folder = (style['glyphs'] as String)
            .replaceFirst(root, '')
            .replaceFirst('/{fontstack}/{range}.pbf', '/$font');
        // Labels are missing if a file is, so all 256 have to be there. Links
        // that lead nowhere aren't listed as files.
        final glyphs = Directory(folder).listSync().whereType<File>();
        expect(glyphs, hasLength(256), reason: folder);
        expect(pubspec, contains('- $folder/\n'));
      }
      final sprite = (style['sprite'] as String).replaceFirst(root, '');
      for (final suffix in ['.json', '.png', '@2x.json', '@2x.png']) {
        expect(File('$sprite$suffix').existsSync(), isTrue);
      }
    });

    test('draws the route below the labels and the position on top', () {
      final layers = [
        for (final layer in build('/a')['layers'] as List)
          (layer as Map)['id'] as String,
      ];
      expect(
        layers.indexOf('route'),
        greaterThan(layers.indexOf('roads_major')),
      );
      expect(
        layers.indexOf('route'),
        lessThan(layers.indexOf('roads_labels_major')),
      );
      expect(layers.last, positionSource);
    });

    test('works without a map file', () {
      final style = build(null);
      expect((style['sources'] as Map).keys, [
        routeSource,
        waypointSource,
        positionSource,
      ]);
      expect(
        [for (final l in (style['layers'] as List).take(3)) (l as Map)['id']],
        ['background', 'route-border', 'route'],
      );
    });
  });

  test('keeps the segments of a route separate', () {
    const route = PlannedRoute(
      segments: [
        [RoutePoint(-7, 110), RoutePoint(-7.1, 110.1)],
        [RoutePoint(-8, 111), RoutePoint(-8.1, 111.1)],
      ],
      waypoints: [Waypoint(-7, 110, name: 'Warung')],
    );
    final features = routeGeoJson(route)['features'] as List;
    expect(features, hasLength(2));
    expect(((features.first as Map)['geometry'] as Map)['coordinates'], [
      [110, -7],
      [110.1, -7.1],
    ]);
    expect(waypointGeoJson(route)['features'], hasLength(1));
    expect(routeGeoJson(null)['features'], isEmpty);
  });
}
