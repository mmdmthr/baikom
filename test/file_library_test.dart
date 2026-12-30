import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/files/file_library.dart';

import 'helpers.dart';

void main() {
  late Directory phone;
  late Directory app;
  late FakeDevice device;
  late List<String?> remembered;

  FileLibrary<String> library() => FileLibrary<String>(
    directory: Directory('${app.path}/routes'),
    extension: 'gpx',
    load: (file) async {
      final content = file.readAsStringSync();
      if (content == 'bad') throw const FormatException('Bad file');
      return content;
    },
    device: device,
    saveSelected: (name) async => remembered.add(name),
  );

  void pick(String name, String content) =>
      device.picked = File('${phone.path}/$name')..writeAsStringSync(content);

  setUp(() {
    phone = tempDirectory();
    app = tempDirectory();
    device = FakeDevice();
    remembered = [];
  });

  test('imports, selects and remembers files', () async {
    final files = library();
    await files.init(null);
    final progress = <double?>[];
    files.addListener(() => progress.add(files.progress));

    pick('Jogja – Kaliurang (2).GPX', 'one');
    await files.import();
    expect(files.value, 'one');
    expect(progress, [0, 0.5, null]);
    expect(remembered, ['Jogja-Kaliurang-2-.gpx']);

    pick('Jogja – Kaliurang (2).GPX', 'two');
    await files.import();
    expect(files.value, 'two');
    expect(files.files, hasLength(2));

    final restarted = library();
    await restarted.init(remembered.first);
    expect(restarted.value, 'one');
    await restarted.delete(restarted.selected!);
    expect(restarted.value, isNull);
    expect(restarted.files, hasLength(1));
    expect(remembered.last, isNull);
  });

  test('keeps the current file when an import fails or is cancelled', () async {
    final files = library();
    await files.init(null);
    pick('good.gpx', 'good');
    await files.import();
    pick('bad.gpx', 'bad');
    await files.import();
    expect(files.error, 'Bad file');
    expect(files.value, 'good');
    device.picked = null;
    await files.import();
    expect(files.error, isNull);
    expect(files.value, 'good');
    expect(files.directory.listSync(), hasLength(1));
  });

  test('removes an interrupted import', () async {
    final files = library();
    files.directory.createSync();
    File('${files.directory.path}/import.part').createSync();
    await files.init('missing.gpx');
    expect(files.directory.listSync(), isEmpty);
    expect(files.selected, isNull);
  });
}
