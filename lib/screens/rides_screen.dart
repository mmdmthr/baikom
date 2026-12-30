import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../activity/activity_store.dart';
import '../device.dart';
import '../fit/fit_exporter.dart';
import 'confirm.dart';
import 'format.dart';

/// Lists finished rides, to export them as FIT files.
class RidesScreen extends StatefulWidget {
  const RidesScreen({
    super.key,
    required this.store,
    required this.device,
    required this.oldRides,
  });

  final ActivityStore store;
  final Device device;

  /// Holds GPX files of rides that were recorded before there was a database.
  final Directory oldRides;

  @override
  State<RidesScreen> createState() => _RidesScreenState();
}

class _RidesScreenState extends State<RidesScreen> {
  List<StoredActivity>? _rides;
  List<File> _oldRides = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rides = await widget.store.finished();
    final directory = widget.oldRides;
    final old = [
      if (directory.existsSync())
        for (final file in directory.listSync().whereType<File>())
          if (file.path.endsWith('.gpx')) file,
    ]..sort((a, b) => b.path.compareTo(a.path));
    if (mounted) {
      setState(() {
        _rides = rides;
        _oldRides = old;
      });
    }
  }

  /// Runs [action] and shows what went wrong, if anything.
  Future<void> _try(Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not export the ride: $e')),
      );
    }
  }

  Future<Uint8List> _encode(StoredActivity ride) async => encodeFit(
    ride.summary,
    await widget.store.points(ride.id),
    await widget.store.events(ride.id),
  );

  static String _fileName(StoredActivity ride) =>
      'Baikom-${formatDate(ride.summary.start).replaceAll(':', '').replaceAll(' ', '-')}.fit';

  Future<void> _share(BuildContext context, StoredActivity ride) =>
      _try(() async {
        final origin = _originOf(context);
        final name = _fileName(ride);
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(
                await _encode(ride),
                mimeType: 'application/octet-stream',
              ),
            ],
            fileNameOverrides: [name],
            sharePositionOrigin: origin,
          ),
        );
      });

  Future<void> _save(StoredActivity ride) => _try(() async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await widget.device.saveFile(
      _fileName(ride),
      await _encode(ride),
    );
    if (saved) {
      messenger.showSnackBar(const SnackBar(content: Text('FIT file saved')));
    }
  });

  Future<void> _delete(StoredActivity ride) async {
    final date = formatDate(ride.summary.start);
    if (!await confirm(context, 'Delete the ride of $date?')) return;
    await widget.store.delete(ride.id);
    await _load();
  }

  Future<void> _shareOld(BuildContext context, File file) => _try(
    () => SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/gpx+xml')],
        sharePositionOrigin: _originOf(context),
      ),
    ),
  );

  /// iPads need to know where to anchor the share sheet.
  static Rect? _originOf(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final rides = _rides;
    return Scaffold(
      appBar: AppBar(title: const Text('Saved rides')),
      body: rides == null
          ? const Center(child: CircularProgressIndicator())
          : rides.isEmpty && _oldRides.isEmpty
          ? const Center(child: Text('No rides recorded yet'))
          : ListView(
              children: [
                for (final ride in rides)
                  Builder(builder: (context) => _tile(context, ride)),
                if (_oldRides.isNotEmpty)
                  const ListTile(title: Text('Older rides (GPX)')),
                for (final file in _oldRides)
                  Builder(
                    builder: (context) => ListTile(
                      leading: const Icon(Icons.directions_bike),
                      title: Text(file.uri.pathSegments.last),
                      trailing: const Icon(Icons.share),
                      onTap: () => _shareOld(context, file),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _tile(BuildContext context, StoredActivity ride) {
    final s = ride.summary;
    String kmh(double speed) => (speed * 3.6).toStringAsFixed(1);
    return ListTile(
      leading: const Icon(Icons.directions_bike),
      title: Text(
        '${formatDate(s.start)} · ${(s.distance / 1000).toStringAsFixed(2)} km',
      ),
      subtitle: Text(
        'moving ${formatDuration(s.movingTime)}, '
        'total ${formatDuration(s.elapsedTime)}\n'
        'avg. ${kmh(s.averageSpeed)}, max. ${kmh(s.maxSpeed)} km/h',
      ),
      isThreeLine: true,
      trailing: PopupMenuButton<void Function()>(
        tooltip: 'Export or delete',
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: () => _share(context, ride),
            child: const Text('Share FIT file'),
          ),
          PopupMenuItem(
            value: () => _save(ride),
            child: const Text('Save FIT file'),
          ),
          PopupMenuItem(
            value: () => _delete(ride),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
