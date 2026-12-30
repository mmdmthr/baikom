import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../files/file_library.dart';
import '../map/pmtiles.dart';
import '../map/ride_map.dart';
import '../ride/location_source.dart';
import '../ride/ride_controller.dart';
import '../route/planned_route.dart';
import '../widgets/speed_gauge.dart';
import 'format.dart';
import 'library_screen.dart';
import 'rides_screen.dart';

class SpeedometerScreen extends StatefulWidget {
  const SpeedometerScreen({
    super.key,
    required this.controller,
    required this.maps,
    required this.routes,
    required this.oldRides,
    required this.readBattery,
  });

  final RideController controller;
  final FileLibrary<PmtilesInfo> maps;
  final FileLibrary<PlannedRoute> routes;

  /// Holds GPX files of rides from before there was a database.
  final Directory oldRides;

  /// Returns the battery level in percent.
  final Future<int> Function() readBattery;

  @override
  State<SpeedometerScreen> createState() => _SpeedometerScreenState();
}

class _SpeedometerScreenState extends State<SpeedometerScreen>
    with WidgetsBindingObserver {
  int? _battery;
  bool _showMap = false;
  late final Timer _batteryTimer;

  RideController get _ride => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updateBattery();
    _batteryTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _updateBattery(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _batteryTimer.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _ride.setForeground(true);
      _updateBattery();
    } else if (state == AppLifecycleState.paused) {
      _ride.setForeground(false);
    }
  }

  Future<void> _updateBattery() async {
    int? level;
    try {
      level = await widget.readBattery();
    } catch (_) {
      // No battery, e.g. on a desktop: shown as "-".
    }
    if (mounted) setState(() => _battery = level);
  }

  void _toggleRide() {
    if (!_ride.isRecording) {
      _ride.start();
    } else if (_ride.isPaused) {
      _ride.resume();
    } else {
      _ride.pause();
    }
  }

  Future<void> _stopRide() async {
    final saved = await _ride.stop();
    if (!mounted) return;
    if (saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Ride saved'),
          action: SnackBarAction(
            label: 'EXPORT',
            onPressed: () {
              if (mounted) _open(_ridesScreen());
            },
          ),
        ),
      );
    } else if (_ride.error == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nothing saved: no GPS signal')),
      );
    }
  }

  void _open(Widget screen) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));

  Widget _ridesScreen() => RidesScreen(
    store: _ride.store,
    device: _ride.device,
    oldRides: widget.oldRides,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _ride,
    builder: (context, _) =>
        _buildScaffold(context, riding: _ride.isRecording && !_ride.isPaused),
  );

  Widget _buildScaffold(
    BuildContext context, {
    required bool riding,
  }) => Scaffold(
    appBar: AppBar(
      title: const Text('Baikom'),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: IconButton.filled(
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Theme.of(context).colorScheme.primary,
            ),
            iconSize: 32,
            icon: Icon(riding ? Icons.pause : Icons.play_arrow),
            tooltip: riding
                ? 'Pause ride'
                : _ride.isRecording
                ? 'Resume ride'
                : 'Start ride',
            onPressed: _toggleRide,
          ),
        ),
      ],
    ),
    drawer: _buildMenu(),
    bottomNavigationBar: NavigationBar(
      height: 64,
      selectedIndex: _showMap ? 1 : 0,
      onDestinationSelected: (index) => setState(() => _showMap = index == 1),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.speed), label: 'Speedometer'),
        NavigationDestination(icon: Icon(Icons.map), label: 'Map'),
      ],
    ),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final landscape = constraints.maxWidth > constraints.maxHeight;
          return Column(
            children: [
              ?_buildStatus(),
              if (_ride.isPaused) _buildPaused(),
              if (_showMap) ...[
                Expanded(
                  child: RideMap(
                    ride: _ride,
                    maps: widget.maps,
                    routes: widget.routes,
                  ),
                ),
                SizedBox(height: 84, child: _buildStrip()),
              ] else
                Expanded(
                  child: Flex(
                    direction: landscape ? Axis.horizontal : Axis.vertical,
                    children: [
                      Flexible(
                        flex: landscape ? 1 : 3,
                        child: Center(child: _buildGauge()),
                      ),
                      Expanded(flex: landscape ? 1 : 2, child: _buildGrid()),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );

  /// Shown during a pause. This is the only place to stop the ride, far from the
  /// other buttons, so that it can't be stopped by accident.
  Widget _buildPaused() => Container(
    color: Colors.orange,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.red.shade800),
          onPressed: _stopRide,
          icon: const Icon(Icons.stop),
          label: const Text('STOP'),
        ),
        Expanded(
          child: Text(
            _ride.isPausedByRider ? 'PAUSED' : 'AUTO-PAUSED',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );

  Widget _buildMenu() => Drawer(
    child: SafeArea(
      child: Builder(
        builder: (context) => ListView(
          children: [
            for (final (icon, title, screen) in [
              (Icons.directions_bike, 'Saved rides', _ridesScreen),
              (Icons.route, 'Routes', _routesScreen),
              (Icons.map, 'Maps', _mapsScreen),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(title),
                onTap: () {
                  Navigator.pop(context);
                  _open(screen());
                },
              ),
            SwitchListTile(
              secondary: const Icon(Icons.pause_circle_outline),
              title: const Text('Auto-pause'),
              subtitle: const Text('Pause the ride while you are stopped'),
              value: _ride.autoPause,
              onChanged: (value) => _ride.autoPause = value,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.light_mode_outlined),
              title: const Text('Keep screen on'),
              subtitle: const Text('Uses more battery during a ride'),
              value: _ride.keepScreenOn,
              onChanged: (value) => _ride.keepScreenOn = value,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _routesScreen() => LibraryScreen(
    title: 'Routes',
    hint:
        'No routes yet. Copy a GPX file to the phone and import it here to see '
        'the route on the map.',
    library: widget.routes,
  );

  Widget _mapsScreen() => LibraryScreen(
    title: 'Maps',
    hint:
        'No maps yet. Copy a PMTiles file to the phone and import it here to '
        'use the map offline.',
    library: widget.maps,
  );

  Widget? _buildStatus() {
    final problem = _ride.problem;
    if (problem != null) {
      return MaterialBanner(
        content: Text(switch (problem) {
          LocationProblem.serviceDisabled => 'Location is turned off.',
          _ => 'Baikom needs location access to measure your ride.',
        }),
        actions: [
          TextButton(
            // After a plain denial the system still lets us ask again.
            onPressed: () => problem == LocationProblem.denied
                ? _ride.requestAccess()
                : _ride.location.openSettings(problem),
            child: Text(
              problem == LocationProblem.denied ? 'ALLOW' : 'SETTINGS',
            ),
          ),
        ],
      );
    }
    if (_ride.hasUnfinished) {
      return MaterialBanner(
        content: const Text('Your last ride was interrupted.'),
        actions: [
          TextButton(
            onPressed: _ride.finishUnfinished,
            child: const Text('FINISH'),
          ),
          TextButton(
            onPressed: _ride.resumeUnfinished,
            child: const Text('RESUME'),
          ),
        ],
      );
    }
    final message =
        _ride.error ?? (_ride.hasFix ? null : 'Waiting for GPS signal…');
    if (message == null) return null;
    return Padding(padding: const EdgeInsets.all(4), child: Text(message));
  }

  Widget _buildGauge() {
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.now(),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return SpeedGauge(
      speedKmh: _ride.speedKmh,
      child: FractionallySizedBox(
        widthFactor: 0.5,
        heightFactor: 0.75,
        alignment: const Alignment(0, 0.9),
        child: FittedBox(
          child: Column(
            children: [
              Text(time, style: const TextStyle(fontSize: 30)),
              _Number(_ride.speedKmh.toStringAsFixed(1), size: 84),
              const Text('km/h', style: _unitStyle),
              _Number(_distance, size: 44),
              const Text('km', style: _unitStyle),
            ],
          ),
        ),
      ),
    );
  }

  String get _distance =>
      ((_ride.summary?.distance ?? 0) / 1000).toStringAsFixed(2);

  String get _movingTime =>
      formatDuration(_ride.summary?.movingTime ?? Duration.zero);

  /// The most important values, shown below the map.
  Widget _buildStrip() => Row(
    children: [
      for (final tile in [
        _Tile('SPEED', _ride.speedKmh.toStringAsFixed(1), 'km/h'),
        _Tile('DISTANCE', _distance, 'km'),
        _Tile('RIDE TIME', _movingTime, ''),
      ])
        Expanded(child: tile),
    ],
  );

  Widget _buildGrid() {
    final summary = _ride.summary;
    String kmh(double? speed) => ((speed ?? 0) * 3.6).toStringAsFixed(1);
    const line = BorderSide(color: Colors.grey, width: 0.5);
    Widget row(Widget a, Widget b) => Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final tile in [a, b])
            Expanded(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  border: Border(top: line, right: line),
                ),
                child: tile,
              ),
            ),
        ],
      ),
    );
    return Column(
      children: [
        row(
          _Tile(
            'AVG. SPEED',
            kmh(summary?.averageSpeed),
            'max. ${kmh(summary?.maxSpeed)} km/h',
          ),
          _Tile('BATTERY', _battery?.toString() ?? '-', '%'),
        ),
        row(
          _Tile(
            'RIDE TIME',
            _movingTime,
            'total ${formatDuration(summary?.elapsedTime ?? Duration.zero)}',
          ),
          _Tile('ALTITUDE', _ride.altitude?.round().toString() ?? '-', 'm'),
        ),
      ],
    );
  }
}

const _unitStyle = TextStyle(fontSize: 18, color: Colors.grey);

/// A number with smaller decimals.
class _Number extends StatelessWidget {
  const _Number(this.value, {required this.size});

  final String value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dot = value.indexOf('.');
    final split = dot < 0 ? value.length : dot;
    return Text.rich(
      TextSpan(
        text: value.substring(0, split),
        children: [
          TextSpan(
            text: value.substring(split),
            style: TextStyle(fontSize: size * 0.72),
          ),
        ],
      ),
      style: TextStyle(fontSize: size, height: 1.1),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, this.unit);

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        Expanded(child: FittedBox(child: _Number(value, size: 44))),
        Text(
          unit,
          textAlign: TextAlign.end,
          style: const TextStyle(fontSize: 13, color: Colors.grey),
        ),
      ],
    ),
  );
}
