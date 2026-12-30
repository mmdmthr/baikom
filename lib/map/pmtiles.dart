import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// What Baikom needs to know about a PMTiles map file.
class PmtilesInfo {
  const PmtilesInfo({
    required this.path,
    required this.west,
    required this.south,
    required this.east,
    required this.north,
  });

  final String path;
  final double west;
  final double south;
  final double east;
  final double north;

  /// Reads the header of [file]. Throws a [FormatException] if the file is
  /// incomplete, or doesn't fit the map style and would show a blank map.
  static Future<PmtilesInfo> read(File file) async {
    final handle = await file.open();
    try {
      final bytes = await handle.read(127);
      if (bytes.length < 127 ||
          latin1.decode(bytes.sublist(0, 7)) != 'PMTiles' ||
          bytes[7] != 3) {
        throw const FormatException('This is not a PMTiles map (version 3).');
      }
      final header = ByteData.sublistView(bytes);
      int uint64(int offset) => header.getUint64(offset, Endian.little);
      double degrees(int offset) =>
          header.getInt32(offset, Endian.little) / 1e7;

      // Offset and length of the root directory, metadata, leaf directories and
      // tiles.
      final length = await handle.length();
      for (final part in [8, 24, 40, 56]) {
        final start = uint64(part), size = uint64(part + 8);
        if (start < 0 || size < 0 || start + size > length) {
          throw const FormatException(
            'This map file is incomplete. Copy it to the phone again.',
          );
        }
      }

      await handle.setPosition(uint64(24));
      final layers = _layers(await handle.read(uint64(32)), gzipped: bytes[97]);
      if (bytes[99] != 1 || !layers.containsAll(['earth', 'roads', 'places'])) {
        throw const FormatException(
          'This map has a different type of data. Baikom needs a map cut out '
          'of a Protomaps build.',
        );
      }
      return PmtilesInfo(
        path: file.path,
        west: degrees(102),
        south: degrees(106),
        east: degrees(110),
        north: degrees(114),
      );
    } finally {
      await handle.close();
    }
  }

  /// Names of the map layers. [gzipped] is the header's compression type.
  static Set<String> _layers(Uint8List metadata, {required int gzipped}) {
    try {
      final json = jsonDecode(
        utf8.decode(gzipped == 2 ? gzip.decode(metadata) : metadata),
      );
      return {
        for (final layer in (json as Map)['vector_layers'] as List)
          (layer as Map)['id'] as String,
      };
    } on FormatException {
      return {};
    } on TypeError {
      return {};
    }
  }
}
