import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../ride/ride_store.dart';

Future<void> shareRide(BuildContext context, File ride) async {
  // iPads need to know where to anchor the share sheet.
  final box = context.findRenderObject() as RenderBox?;
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(ride.path, mimeType: 'application/gpx+xml')],
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}

/// Lists recorded rides so their GPX files can be shared.
class RidesScreen extends StatelessWidget {
  const RidesScreen({super.key, required this.store});

  final RideStore store;

  @override
  Widget build(BuildContext context) {
    final rides = store.list();
    return Scaffold(
      appBar: AppBar(title: const Text('Saved rides')),
      body: rides.isEmpty
          ? const Center(child: Text('No rides recorded yet'))
          : ListView(
              children: [
                for (final ride in rides)
                  Builder(
                    builder: (context) => ListTile(
                      leading: const Icon(Icons.directions_bike),
                      title: Text(ride.uri.pathSegments.last),
                      subtitle: Text('${(ride.lengthSync() / 1024).ceil()} KB'),
                      trailing: const Icon(Icons.share),
                      onTap: () => shareRide(context, ride),
                    ),
                  ),
              ],
            ),
    );
  }
}
