import 'dart:io';

import 'package:geolocator/geolocator.dart';

import 'ride_stats.dart';

/// Stores rides as GPX files in [directory].
///
/// Points are written to a `.part` file as they arrive, so a ride survives the
/// app being killed; [recover] turns leftovers into finished rides.
class RideStore {
  RideStore(this.directory);

  final Directory directory;

  static const _footer = '</trkseg></trk></gpx>\n';
  static const _pointEnd = '</trkpt>\n';

  RideFile create(DateTime start) {
    directory.createSync(recursive: true);
    final local = start.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final name =
        'ride-${local.year}-${two(local.month)}-${two(local.day)}'
        '-${two(local.hour)}${two(local.minute)}${two(local.second)}';
    final file = File('${directory.path}/$name.gpx.part');
    file.writeAsStringSync(
      '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<gpx version="1.1" creator="Baikom" '
      'xmlns="http://www.topografix.com/GPX/1/1">\n'
      '<metadata><time>${start.toUtc().toIso8601String()}</time></metadata>\n'
      '<trk><name>$name</name><type>cycling</type><trkseg>\n',
      flush: true,
    );
    return RideFile._(file);
  }

  /// Finished rides, newest first.
  List<File> list() {
    if (!directory.existsSync()) return [];
    return directory
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.gpx'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
  }

  /// Finishes rides that were interrupted before being stopped.
  void recover() {
    if (!directory.existsSync()) return;
    for (final file in directory.listSync().whereType<File>()) {
      if (file.path.endsWith('.gpx.part')) _finish(file);
    }
  }

  /// Closes the GPX document. Returns null, leaving no file, if it has no
  /// points.
  static File? _finish(File part) {
    final content = part.readAsStringSync();
    // A crash can leave a half-written last point, so cut after the last
    // complete one.
    final end = content.lastIndexOf(_pointEnd);
    if (end < 0) {
      part.deleteSync();
      return null;
    }
    part.writeAsStringSync(
      content.substring(0, end + _pointEnd.length) + _footer,
      flush: true,
    );
    return part.renameSync(
      part.path.substring(0, part.path.length - '.part'.length),
    );
  }
}

/// A ride being written.
class RideFile {
  RideFile._(this._file);

  final File _file;

  void add(Position fix) {
    final altitude = altitudeOf(fix);
    final ele = altitude == null
        ? ''
        : '<ele>${altitude.toStringAsFixed(1)}</ele>';
    _file.writeAsStringSync(
      '<trkpt lat="${fix.latitude.toStringAsFixed(7)}" '
      'lon="${fix.longitude.toStringAsFixed(7)}">$ele'
      '<time>${fix.timestamp.toUtc().toIso8601String()}</time>'
      '${RideStore._pointEnd}',
      mode: FileMode.append,
    );
  }

  /// Starts a new track segment, leaving a gap after the last point.
  void startSegment() =>
      _file.writeAsStringSync('</trkseg><trkseg>\n', mode: FileMode.append);

  /// Returns the finished GPX file, or null if no point was recorded.
  File? finish() => RideStore._finish(_file);
}
