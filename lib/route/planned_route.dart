class RoutePoint {
  const RoutePoint(this.latitude, this.longitude, {this.elevation, this.time});

  final double latitude;
  final double longitude;

  /// Metres, or null if the file has none.
  final double? elevation;
  final DateTime? time;
}

class Waypoint extends RoutePoint {
  const Waypoint(
    super.latitude,
    super.longitude, {
    super.elevation,
    super.time,
    this.name,
  });

  final String? name;
}

/// A route that was planned beforehand, independent of file format and map.
class PlannedRoute {
  const PlannedRoute({
    required this.segments,
    this.waypoints = const [],
    this.name,
    this.description,
  });

  /// Separate lines. The end of one is not connected to the start of the next.
  final List<List<RoutePoint>> segments;
  final List<Waypoint> waypoints;
  final String? name;
  final String? description;
}
