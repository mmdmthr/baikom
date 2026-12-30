import 'dart:math' as math;

/// Distance in metres between two positions in degrees.
double distanceBetween(double lat1, double lon1, double lat2, double lon2) {
  const earthRadius = 6371008.8;
  const radians = math.pi / 180;
  final a =
      math.pow(math.sin((lat2 - lat1) * radians / 2), 2) +
      math.cos(lat1 * radians) *
          math.cos(lat2 * radians) *
          math.pow(math.sin((lon2 - lon1) * radians / 2), 2);
  return 2 * earthRadius * math.asin(math.min(1, math.sqrt(a)));
}
