import 'dart:async';

import 'package:flutter/material.dart';

import '../ride/location_source.dart';
import '../ride/ride_controller.dart';
import '../widgets/speed_gauge.dart';
import 'rides_screen.dart';

class SpeedometerScreen extends StatefulWidget {
  const SpeedometerScreen({
    super.key,
    required this.controller,
    required this.readBattery,
  });

  final RideController controller;

  /// Returns the battery level in percent.
  final Future<int> Function() readBattery;

  @override
  State<SpeedometerScreen> createState() => _SpeedometerScreenState();
}

class _SpeedometerScreenState extends State<SpeedometerScreen>
    with WidgetsBindingObserver {
  int? _battery;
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

  Future<void> _toggleRide() async {
    if (!_ride.isRecording) return _ride.start();

    final file = await _ride.stop();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (file != null) {
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Ride saved'),
          action: SnackBarAction(
            label: 'SHARE GPX',
            onPressed: () {
              if (mounted) shareRide(context, file);
            },
          ),
        ),
      );
    } else if (_ride.error == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Nothing saved: no GPS signal')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _ride,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('Baikom'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: _ride.isRecording
                    ? Colors.red
                    : Theme.of(context).colorScheme.primary,
              ),
              iconSize: 32,
              icon: Icon(_ride.isRecording ? Icons.stop : Icons.play_arrow),
              tooltip: _ride.isRecording ? 'Stop ride' : 'Start ride',
              onPressed: _toggleRide,
            ),
          ),
        ],
      ),
      drawer: _buildMenu(),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final landscape = constraints.maxWidth > constraints.maxHeight;
            return Column(
              children: [
                ?_buildStatus(),
                if (_ride.isPaused)
                  Container(
                    width: double.infinity,
                    color: Colors.orange,
                    padding: const EdgeInsets.all(6),
                    child: const Text(
                      'PAUSED',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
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
    ),
  );

  Widget _buildMenu() => Drawer(
    child: SafeArea(
      child: Builder(
        builder: (context) => ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.directions_bike),
              title: const Text('Saved rides'),
              onTap: () {
                Navigator.of(context)
                  ..pop()
                  ..push(
                    MaterialPageRoute<void>(
                      builder: (_) => RidesScreen(store: _ride.store),
                    ),
                  );
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.pause_circle_outline),
              title: const Text('Auto-pause'),
              subtitle: const Text('Pause the ride while you are stopped'),
              value: _ride.autoPause,
              onChanged: (value) => _ride.autoPause = value,
            ),
          ],
        ),
      ),
    ),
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
              _Number(
                (_ride.stats.distanceMeters / 1000).toStringAsFixed(2),
                size: 44,
              ),
              const Text('km', style: _unitStyle),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGrid() {
    final average = _ride.stats.averageSpeed * 3.6;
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
          _Tile('AVG. SPEED', average.toStringAsFixed(1), 'km/h'),
          _Tile('BATTERY', _battery?.toString() ?? '-', '%'),
        ),
        row(
          _Tile(
            'RIDE TIME',
            _formatDuration(_ride.rideTime),
            'total ${_formatDuration(_ride.totalTime)}',
          ),
          _Tile('ALTITUDE', _ride.altitude?.round().toString() ?? '-', 'm'),
        ),
      ],
    );
  }
}

String _formatDuration(Duration time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.inHours}:${two(time.inMinutes % 60)}'
      ':${two(time.inSeconds % 60)}';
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
    padding: const EdgeInsets.all(6),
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
