import 'dart:convert';

import '../ride/gps_fix.dart';
import '../route/planned_route.dart';

/// Names of the sources that are drawn on top of the map.
const routeSource = 'route';
const waypointSource = 'waypoints';
const positionSource = 'position';

const _empty = {'type': 'FeatureCollection', 'features': <Object>[]};

/// Completes the bundled [style] with the map file at [mapPath], and with layers
/// for the route and the rider's position. Without a map file these are drawn on
/// a plain background.
String offlineStyle(String style, String? mapPath) {
  final json = jsonDecode(style) as Map<String, dynamic>;
  final sources = json['sources'] as Map<String, dynamic>;
  final layers = json['layers'] as List;
  if (mapPath != null) {
    (sources['protomaps'] as Map)['url'] = 'pmtiles://file://$mapPath';
  } else {
    sources.clear();
    layers.removeWhere((layer) => (layer as Map)['source'] != null);
  }

  for (final source in [routeSource, waypointSource, positionSource]) {
    sources[source] = {'type': 'geojson', 'data': _empty};
  }
  Map<String, Object> line(String id, String color, double width) => {
    'id': id,
    'type': 'line',
    'source': routeSource,
    'layout': {'line-cap': 'round', 'line-join': 'round'},
    'paint': {'line-color': color, 'line-width': width},
  };
  Map<String, Object> circle(
    String source,
    String color,
    double radius,
    double border,
  ) => {
    'id': source,
    'type': 'circle',
    'source': source,
    'paint': {
      'circle-color': color,
      'circle-radius': radius,
      'circle-stroke-color': '#ffffff',
      'circle-stroke-width': border,
    },
  };
  // The route goes below the labels, so that street names stay readable.
  final firstLabel = layers.indexWhere((l) => (l as Map)['type'] == 'symbol');
  layers.insertAll(firstLabel < 0 ? layers.length : firstLabel, [
    line('route-border', '#ffffff', 9),
    line('route', '#c2185b', 5),
  ]);
  layers.addAll([
    circle(waypointSource, '#c2185b', 6, 2),
    {
      'id': 'waypoint-names',
      'type': 'symbol',
      'source': waypointSource,
      'layout': {
        'text-field': ['get', 'name'],
        'text-font': ['noto-medium'],
        'text-size': 14,
        'text-anchor': 'top',
        'text-offset': [0, 0.7],
      },
      'paint': {
        'text-color': '#880e4f',
        'text-halo-color': '#ffffff',
        'text-halo-width': 2,
      },
    },
    circle(positionSource, '#1565c0', 9, 3),
  ]);
  return jsonEncode(json);
}

Map<String, dynamic> routeGeoJson(PlannedRoute? route) => {
  'type': 'FeatureCollection',
  'features': [
    // One line for each segment, so that they aren't connected.
    for (final segment in route?.segments ?? const <List<RoutePoint>>[])
      if (segment.length > 1)
        {
          'type': 'Feature',
          'properties': <String, Object>{},
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              for (final p in segment) [p.longitude, p.latitude],
            ],
          },
        },
  ],
};

Map<String, dynamic> waypointGeoJson(PlannedRoute? route) => {
  'type': 'FeatureCollection',
  'features': [
    for (final p in route?.waypoints ?? const <Waypoint>[])
      _point(p.latitude, p.longitude, {'name': p.name ?? ''}),
  ],
};

Map<String, dynamic> positionGeoJson(GpsFix? fix) => {
  'type': 'FeatureCollection',
  'features': [if (fix != null) _point(fix.latitude, fix.longitude, {})],
};

Map<String, dynamic> _point(
  double latitude,
  double longitude,
  Map<String, Object> properties,
) => {
  'type': 'Feature',
  'properties': properties,
  'geometry': {
    'type': 'Point',
    'coordinates': [longitude, latitude],
  },
};
