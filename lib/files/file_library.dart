import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../device.dart';

/// Files of one kind that were imported into the app's own storage, of which
/// one can be in use.
class FileLibrary<T> extends ChangeNotifier {
  FileLibrary({
    required this.directory,
    required this.extension,
    required this.load,
    required this.device,
    required this.saveSelected,
  });

  final Directory directory;

  /// Without the dot.
  final String extension;

  /// Reads a file. Throws a [FormatException] if the file can't be used.
  final Future<T> Function(File) load;

  final Device device;

  /// Remembers the name of the selected file.
  final Future<void> Function(String?) saveSelected;

  List<File> files = const [];
  File? selected;

  /// The content of the [selected] file.
  T? value;

  /// Progress of a running import from 0 to 1.
  double? progress;
  String? error;

  static String nameOf(File file) => file.uri.pathSegments.last;

  Future<void> init(String? selectedName) async {
    await directory.create(recursive: true);
    // Leftovers of an import that was interrupted.
    final partial = _partial;
    if (partial.existsSync()) partial.deleteSync();
    _list();
    final file = files.where((f) => nameOf(f) == selectedName).firstOrNull;
    if (file != null) await _use(file);
    notifyListeners();
  }

  /// Lets the user pick a file, copies it into the library and selects it.
  Future<void> import() async {
    if (progress != null) return;
    progress = 0;
    error = null;
    notifyListeners();
    final partial = _partial;
    try {
      final name = await device.importFile(
        partial.path,
        onProgress: (value) {
          progress = value;
          notifyListeners();
        },
      );
      if (name != null) {
        await load(partial);
        final file = partial.renameSync(_newPath(name));
        _list();
        await _use(file);
        await saveSelected(selected == null ? null : nameOf(file));
      }
    } on FormatException catch (e) {
      error = e.message;
    } on PlatformException catch (e) {
      error = e.message ?? 'Could not import the file.';
    } on MissingPluginException {
      error = 'Importing files only works on Android.';
    } on FileSystemException catch (e) {
      error = 'Could not import the file: ${e.message}';
    }
    if (partial.existsSync()) partial.deleteSync();
    progress = null;
    notifyListeners();
  }

  /// Uses [file], or none.
  Future<void> select(File? file) async {
    error = null;
    selected = null;
    value = null;
    if (file != null) await _use(file);
    notifyListeners();
    await saveSelected(selected == null ? null : nameOf(selected!));
  }

  Future<void> delete(File file) async {
    if (file.path == selected?.path) await select(null);
    file.deleteSync();
    _list();
    notifyListeners();
  }

  File get _partial => File('${directory.path}/import.part');

  Future<void> _use(File file) async {
    try {
      value = await load(file);
      selected = file;
    } on FormatException catch (e) {
      error = e.message;
    } on FileSystemException catch (e) {
      error = 'Could not open ${nameOf(file)}: ${e.message}';
    }
  }

  void _list() {
    files =
        directory
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.$extension'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
  }

  /// A path for an imported file that doesn't replace an earlier one. Limited to
  /// characters that are safe in the URL that the map is opened with.
  String _newPath(String name) {
    final dot = name.lastIndexOf('.');
    var base = (dot > 0 ? name.substring(0, dot) : name).replaceAll(
      RegExp('[^A-Za-z0-9_-]+'),
      '-',
    );
    if (base.length > 80) base = base.substring(0, 80);
    var path = '${directory.path}/$base.$extension';
    for (var n = 2; File(path).existsSync(); n++) {
      path = '${directory.path}/$base-$n.$extension';
    }
    return path;
  }
}
