import 'package:xml/xml.dart';

import 'planned_route.dart';

/// Reads the track of a GPX file, or its route points (`rte`) if it has no
/// track. Throws a [FormatException] if there is neither.
PlannedRoute parseGpx(String content) {
  final XmlElement gpx;
  try {
    // Some programs write a byte order mark, which isn't valid XML.
    gpx = XmlDocument.parse(content.replaceFirst('\uFEFF', '')).rootElement;
  } on XmlException {
    throw const FormatException('This is not a valid GPX file.');
  }
  if (gpx.localName != 'gpx') {
    throw const FormatException('This is not a GPX file.');
  }

  final tracks = _children(gpx, 'trk').toList();
  final routes = _children(gpx, 'rte').toList();
  List<List<RoutePoint>> lines(Iterable<XmlElement> parents, String point) => [
    for (final parent in parents)
      if (_children(parent, point).map(_point).toList() case final line
          when line.isNotEmpty)
        line,
  ];
  var source = tracks;
  var segments = lines(tracks.expand((t) => _children(t, 'trkseg')), 'trkpt');
  if (segments.isEmpty) {
    source = routes;
    segments = lines(routes, 'rtept');
  }
  if (segments.isEmpty) {
    throw const FormatException('This GPX file has no track or route.');
  }

  // GPX 1.0 has the name directly in the root element.
  final described = [..._children(gpx, 'metadata'), gpx, ...source];
  String? first(String name) =>
      described.map((e) => _text(e, name)).nonNulls.firstOrNull;
  return PlannedRoute(
    name: first('name'),
    description: first('desc'),
    segments: segments,
    waypoints: [
      for (final element in _children(gpx, 'wpt'))
        if (_point(element) case final p)
          Waypoint(
            p.latitude,
            p.longitude,
            elevation: p.elevation,
            time: p.time,
            name: _text(element, 'name'),
          ),
    ],
  );
}

/// Matches by local name, because files use different namespace prefixes.
Iterable<XmlElement> _children(XmlElement parent, String name) =>
    parent.childElements.where((e) => e.localName == name);

String? _text(XmlElement parent, String name) {
  final text = _children(parent, name).firstOrNull?.innerText.trim();
  return text == null || text.isEmpty ? null : text;
}

RoutePoint _point(XmlElement element) {
  double? coordinate(String name, double limit) {
    final value = double.tryParse(element.getAttribute(name) ?? '');
    return value != null && value.abs() <= limit ? value : null;
  }

  final latitude = coordinate('lat', 90);
  final longitude = coordinate('lon', 180);
  if (latitude == null || longitude == null) {
    throw const FormatException('This GPX file has a point with no position.');
  }
  final elevation = double.tryParse(_text(element, 'ele') ?? '');
  return RoutePoint(
    latitude,
    longitude,
    elevation: elevation != null && elevation.isFinite ? elevation : null,
    time: DateTime.tryParse(_text(element, 'time') ?? ''),
  );
}
