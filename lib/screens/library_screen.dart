import 'dart:io';

import 'package:flutter/material.dart';

import '../files/file_library.dart';
import 'confirm.dart';

/// Lists imported files, to pick the one in use or to import another.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({
    super.key,
    required this.title,
    required this.hint,
    required this.library,
  });

  final String title;

  /// Shown when there are no files yet.
  final String hint;
  final FileLibrary<Object?> library;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final error = library.error;
      final progress = library.progress;
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: progress == null ? library.import : null,
          icon: const Icon(Icons.file_open),
          label: Text(
            progress == null ? 'Import' : '${(progress * 100).round()}%',
          ),
        ),
        body: Column(
          children: [
            if (progress != null)
              // The size isn't always known, and then there is no progress.
              LinearProgressIndicator(value: progress == 0 ? null : progress),
            if (error != null)
              ListTile(
                leading: const Icon(Icons.error_outline, color: Colors.red),
                title: Text(error),
              ),
            Expanded(
              child: library.files.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(hint, textAlign: TextAlign.center),
                      ),
                    )
                  : ListView(
                      // Room for the button.
                      padding: const EdgeInsets.only(bottom: 88),
                      children: [
                        for (final file in library.files) _tile(context, file),
                      ],
                    ),
            ),
          ],
        ),
      );
    },
  );

  Widget _tile(BuildContext context, File file) {
    final name = FileLibrary.nameOf(file);
    final selected = file.path == library.selected?.path;
    final megabytes = file.lengthSync() / 1e6;
    return ListTile(
      leading: Icon(
        selected ? Icons.check_circle : Icons.circle_outlined,
        color: selected ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(name),
      subtitle: Text(
        '${megabytes.toStringAsFixed(megabytes < 10 ? 2 : 0)} MB'
        '${selected ? ' · in use, tap to hide' : ''}',
      ),
      onTap: () => library.select(selected ? null : file),
      trailing: IconButton(
        icon: const Icon(Icons.delete_outline),
        tooltip: 'Delete $name',
        onPressed: () async {
          if (await confirm(context, 'Delete $name?')) {
            await library.delete(file);
          }
        },
      ),
    );
  }
}
