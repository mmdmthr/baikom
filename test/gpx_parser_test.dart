import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/route/gpx_parser.dart';

String gpx(String content, {String attributes = ''}) =>
    '<?xml version="1.0"?>\n'
    '<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1" $attributes>'
    '$content</gpx>';

void main() {
  test('reads tracks, segments, waypoints and metadata', () {
    final route = parseGpx(
      gpx('''
        <metadata><name>Kaliurang</name><desc>Uphill</desc></metadata>
        <wpt lat="-7.6" lon="110.42"><ele>860</ele><name>Warung</name></wpt>
        <rte><rtept lat="1" lon="1"/></rte>
        <trk><name>Track</name>
          <trkseg>
            <trkpt lat="-7.8" lon="110.3"><ele>113.5</ele>
              <time>2026-12-27T00:00:00Z</time></trkpt>
            <trkpt lat="-7.7" lon="110.4"/>
          </trkseg>
          <trkseg/>
          <trkseg><trkpt lat="-7.6" lon="110.5"/></trkseg>
        </trk>
        <trk><trkseg><trkpt lat="-7.5" lon="110.5"/></trkseg></trk>'''),
    );
    expect(route.name, 'Kaliurang');
    expect(route.description, 'Uphill');
    expect(route.segments.map((s) => s.length), [2, 1, 1]);
    final [first, second] = route.segments.first;
    expect((first.latitude, first.longitude), (-7.8, 110.3));
    expect(first.elevation, 113.5);
    expect(first.time, DateTime.utc(2026, 12, 27));
    expect(second.elevation, isNull);
    expect(second.time, isNull);
    final waypoint = route.waypoints.single;
    expect((waypoint.name, waypoint.elevation), ('Warung', 860));
  });

  test('uses route points when there is no track', () {
    final route = parseGpx(
      gpx('''
        <rte><name>A</name><rtept lat="1" lon="2"/><rtept lat="3" lon="4"/></rte>
        <rte><rtept lat="5" lon="6"/></rte>'''),
    );
    expect(route.name, 'A');
    expect(route.segments.map((s) => s.length), [2, 1]);
  });

  test('accepts a byte order mark and namespace prefixes', () {
    final route = parseGpx(
      '\uFEFF<?xml version="1.0"?>'
      '<g:gpx xmlns:g="http://www.topografix.com/GPX/1/0"><g:name>Old</g:name>'
      '<g:trk><g:trkseg><g:trkpt lat="1" lon="2"/></g:trkseg></g:trk></g:gpx>',
    );
    expect(route.name, 'Old');
    expect(route.segments.single, hasLength(1));
  });

  test('rejects files it cannot use', () {
    for (final content in [
      'hello',
      '',
      '<kml/>',
      gpx(''),
      gpx('<wpt lat="1" lon="2"/>'),
      gpx('<trk><trkseg><trkpt lat="1"/></trkseg></trk>'),
      gpx('<trk><trkseg><trkpt lat="91" lon="1"/></trkseg></trk>'),
      gpx('<trk>').replaceAll('</gpx>', ''),
    ]) {
      expect(() => parseGpx(content), throwsFormatException, reason: content);
    }
  });
}
