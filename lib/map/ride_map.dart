import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../files/file_library.dart';
import '../ride/gps_fix.dart';
import '../ride/ride_controller.dart';
import '../route/planned_route.dart';
import 'map_style.dart';
import 'pmtiles.dart';

/// The offline map with the planned route and the rider's position.
class RideMap extends StatefulWidget {
  const RideMap({
    super.key,
    required this.ride,
    required this.maps,
    required this.routes,
  });

  final RideController ride;
  final FileLibrary<PmtilesInfo> maps;
  final FileLibrary<PlannedRoute> routes;

  @override
  State<RideMap> createState() => _RideMapState();
}

class _RideMapState extends State<RideMap> {
  static const _ridingZoom = 15.0;

  String? _bundledStyle;
  String? _style;
  String? _styleMap;
  MapLibreMapController? _map;
  bool _styleLoaded = false;

  /// Whether the map moves along with the rider.
  bool _follow = true;
  GpsFix? _shownFix;
  PlannedRoute? _shownRoute;

  @override
  void initState() {
    super.initState();
    widget.ride.addListener(_updatePosition);
    widget.maps.addListener(_updateMap);
    widget.routes.addListener(_updateRoute);
    rootBundle.loadString('assets/map/style.json').then((style) {
      if (!mounted) return;
      _bundledStyle = style;
      _updateMap(force: true);
    });
  }

  @override
  void dispose() {
    widget.ride.removeListener(_updatePosition);
    widget.maps.removeListener(_updateMap);
    widget.routes.removeListener(_updateRoute);
    super.dispose();
  }

  void _updateMap({bool force = false}) {
    final style = _bundledStyle;
    final path = widget.maps.value?.path;
    if (style == null || (path == _styleMap && !force)) return;
    setState(() {
      _styleMap = path;
      _styleLoaded = false;
      _style = offlineStyle(style, path);
    });
  }

  Future<void> _onStyleLoaded() async {
    if (!mounted) return;
    _styleLoaded = true;
    _shownFix = null;
    _shownRoute = null;
    _updateRoute();
    _updatePosition();
  }

  void _updateRoute() {
    final route = widget.routes.value;
    if (!_styleLoaded || identical(route, _shownRoute)) return;
    _shownRoute = route;
    _set(routeSource, routeGeoJson(route));
    _set(waypointSource, waypointGeoJson(route));
  }

  void _updatePosition() {
    final fix = widget.ride.lastFix;
    if (!_styleLoaded || fix == null || identical(fix, _shownFix)) return;
    final isFirst = _shownFix == null;
    _shownFix = fix;
    _set(positionSource, positionGeoJson(fix));
    if (_follow) _moveToRider(fix, zoom: isFirst);
  }

  void _set(String source, Map<String, dynamic> data) {
    _ignoreErrors(_map?.setGeoJsonSource(source, data));
  }

  void _moveToRider(GpsFix fix, {required bool zoom}) {
    final target = LatLng(fix.latitude, fix.longitude);
    _ignoreErrors(
      _map?.animateCamera(
        zoom
            ? CameraUpdate.newLatLngZoom(target, _ridingZoom)
            : CameraUpdate.newLatLng(target),
      ),
    );
  }

  /// The style can be replaced, or the map closed, during a call. Everything is
  /// drawn again once a new style has loaded.
  void _ignoreErrors(Future<void>? call) =>
      call?.catchError((Object e) => debugPrint('Map: $e'));

  void _recenter() {
    setState(() => _follow = true);
    final fix = widget.ride.lastFix;
    if (fix != null) _moveToRider(fix, zoom: true);
  }

  void _showRoute() {
    final bounds = _bounds(widget.routes.value);
    if (bounds == null) return;
    setState(() => _follow = false);
    _ignoreErrors(
      _map?.animateCamera(
        CameraUpdate.newLatLngBounds(
          bounds,
          left: 40,
          top: 40,
          right: 40,
          bottom: 40,
        ),
      ),
    );
  }

  static LatLngBounds? _bounds(PlannedRoute? route) {
    if (route == null) return null;
    final points = route.segments.expand((s) => s);
    return LatLngBounds(
      southwest: LatLng(
        points.map((p) => p.latitude).reduce(math.min),
        points.map((p) => p.longitude).reduce(math.min),
      ),
      northeast: LatLng(
        points.map((p) => p.latitude).reduce(math.max),
        points.map((p) => p.longitude).reduce(math.max),
      ),
    );
  }

  CameraPosition _initialCamera() {
    final fix = widget.ride.lastFix;
    if (fix != null) {
      return CameraPosition(
        target: LatLng(fix.latitude, fix.longitude),
        zoom: _ridingZoom,
      );
    }
    final start = widget.routes.value?.segments.first.first;
    if (start != null) {
      return CameraPosition(
        target: LatLng(start.latitude, start.longitude),
        zoom: 13,
      );
    }
    final map = widget.maps.value;
    return CameraPosition(
      target: map == null
          ? const LatLng(-7.8, 110.4)
          : LatLng((map.south + map.north) / 2, (map.west + map.east) / 2),
      zoom: 11,
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = _style;
    if (style == null) return const SizedBox.expand();
    return Stack(
      children: [
        MapLibreMap(
          styleString: style,
          initialCameraPosition: _initialCamera(),
          minMaxZoomPreference: const MinMaxZoomPreference(4, 19),
          // The credit below is always visible instead.
          attributionEnabled: false,
          tiltGesturesEnabled: false,
          onMapCreated: (controller) => _map = controller,
          onStyleLoadedCallback: _onStyleLoaded,
          onCameraMoveStarted: (reason) {
            if (reason == CameraMoveReason.gesture && _follow) {
              setState(() => _follow = false);
            }
          },
        ),
        Positioned(
          left: 0,
          bottom: 0,
          child: Container(
            color: Colors.white70,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: const Text(
              '© OpenStreetMap contributors · Protomaps',
              style: TextStyle(fontSize: 11, color: Colors.black87),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 12,
          child: Column(
            spacing: 12,
            children: [
              ListenableBuilder(
                listenable: widget.routes,
                builder: (context, _) => widget.routes.value == null
                    ? const SizedBox()
                    : FloatingActionButton(
                        heroTag: 'route',
                        tooltip: 'Show the whole route',
                        onPressed: _showRoute,
                        child: const Icon(Icons.route),
                      ),
              ),
              FloatingActionButton(
                heroTag: 'position',
                tooltip: 'Go to my position',
                onPressed: _recenter,
                child: Icon(_follow ? Icons.gps_fixed : Icons.gps_not_fixed),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
