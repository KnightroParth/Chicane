import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../services/app_logger.dart';
import '../src/rust/api/health.dart';
import '../theme/chicane_glass.dart';
import '../theme/chicane_theme.dart';
import 'logs_screen.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.isDark,
    required this.onToggleTheme,
  });

  final bool isDark;
  final VoidCallback onToggleTheme;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const String _darkStyleAsset = 'assets/map_styles/chicane_dark.json';
  static const String _dayStyleAsset = 'assets/map_styles/chicane_daylight.json';

  // Fallback view only when location permission is denied or before first GPS fix.
  static const CameraPosition _fallbackCamera = CameraPosition(
    target: LatLng(18.4455, 73.4282),
    zoom: 11.4,
    tilt: 24.0,
    bearing: 0.0,
  );

  MapLibreMapController? _mapController;
  StreamSubscription<Position>? _positionSub;
  final ValueNotifier<int> _speedKmh = ValueNotifier<int>(0);

  LatLng? _lastLocation;
  bool _locationGranted = false;
  bool _centeredOnce = false;
  CoreStatus? _coreStatus;
  String? _coreError;

  @override
  void initState() {
    super.initState();
    _loadRustStatus();
    _initLocation();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _speedKmh.dispose();
    super.dispose();
  }

  Future<void> _loadRustStatus() async {
    try {
      final status = await coreStatus();
      AppLogger.instance.info(
        'rust',
        'coreStatus ok: ${status.engine} ${status.version} (${status.arch})',
      );
      if (!mounted) return;
      setState(() {
        _coreStatus = status;
      });
    } catch (err, stack) {
      AppLogger.instance.error('rust', err, stack);
      if (!mounted) return;
      setState(() {
        _coreError = err.toString();
      });
    }
  }

  Future<void> _initLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        AppLogger.instance.warn('gps', 'Location services disabled on device');
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        AppLogger.instance.warn('gps', 'Location permission denied: $permission');
        return;
      }

      if (!mounted) return;
      setState(() {
        _locationGranted = true;
      });
      AppLogger.instance.info('gps', 'Location permission granted');

      // Jump straight to cached fix for instant lock while live GPS warms up.
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) {
        _onPositionUpdate(lastKnown);
      }

      _positionSub?.cancel();
      _positionSub = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
        ),
      ).listen(
        _onPositionUpdate,
        onError: (Object err) {
          AppLogger.instance.error('gps', 'Position stream error: $err');
        },
      );
    } catch (err, stack) {
      AppLogger.instance.error('gps', err, stack);
    }
  }

  void _onPositionUpdate(Position pos) {
    final target = LatLng(pos.latitude, pos.longitude);
    _lastLocation = target;

    // Convert m/s to km/h and clamp GPS idle jitter below 2 km/h to 0.
    final rawKmh = pos.speed.isFinite && pos.speed > 0 ? pos.speed * 3.6 : 0.0;
    final kmh = rawKmh < 2.0 ? 0 : rawKmh.round();
    if (_speedKmh.value != kmh) {
      _speedKmh.value = kmh;
    }

    if (!_centeredOnce && _mapController != null) {
      _centeredOnce = true;
      _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: target, zoom: 15.2, tilt: 28.0),
        ),
      );
      AppLogger.instance.info('gps', 'Initial GPS fix acquired');
    }
  }

  void _onMapCreated(MapLibreMapController controller) {
    _mapController = controller;
    AppLogger.instance.info('map', 'MapLibre controller ready');
    if (_lastLocation != null && !_centeredOnce) {
      _centeredOnce = true;
      controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: _lastLocation!, zoom: 15.2, tilt: 28.0),
        ),
      );
    }
  }

  void _onStyleLoaded() {
    AppLogger.instance.info(
      'map',
      'Style loaded (${widget.isDark ? "chicane_dark" : "chicane_daylight"})',
    );
  }

  Future<void> _recenter() async {
    HapticFeedback.selectionClick();
    if (!_locationGranted) {
      await _initLocation();
    }
    final target = _lastLocation;
    if (target != null) {
      _mapController?.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: target, zoom: 15.5, tilt: 28.0),
        ),
      );
      return;
    }
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(_fallbackCamera),
    );
  }

  Future<void> _handleThemeToggle() async {
    HapticFeedback.selectionClick();
    final nextDark = !widget.isDark;
    widget.onToggleTheme();
    await _mapController?.setStyle(nextDark ? _darkStyleAsset : _dayStyleAsset);
  }

  void _openLogs() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LogsScreen(isDark: widget.isDark),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final ink = isDark ? ChicaneColors.bone : ChicaneColors.carbon;
    final muted = isDark ? ChicaneColors.mutedDark : ChicaneColors.mutedLight;
    final solidBg = isDark ? ChicaneColors.asphalt : ChicaneColors.paper;
    final solidBorder = isDark ? ChicaneColors.hairlineDark : ChicaneColors.hairlineLight;
    final overlayStyle = isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

    final String statusLabel;
    if (_coreStatus != null && _coreStatus!.ready) {
      statusLabel = 'CORE ${_coreStatus!.version}';
    } else if (_coreError != null) {
      statusLabel = 'CORE ERR';
    } else {
      statusLabel = 'CORE ...';
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        body: Stack(
          children: [
            RepaintBoundary(
              child: MapLibreMap(
                styleString: _darkStyleAsset,
                initialCameraPosition: _fallbackCamera,
                androidView: const AndroidMapView(
                  surface: AndroidMapSurface.textureView,
                ),
                trackCameraPosition: false,
                myLocationEnabled: _locationGranted,
                myLocationRenderMode: MyLocationRenderMode.compass,
                myLocationTrackingMode: MyLocationTrackingMode.none,
                compassEnabled: false,
                attributionEnabled: false,
                rotateGesturesEnabled: true,
                tiltGesturesEnabled: true,
                onMapCreated: _onMapCreated,
                onStyleLoadedCallback: _onStyleLoaded,
              ),
            ),
            SafeArea(
              child: GlassBackdropScope(
                child: Padding(
                  padding: const EdgeInsets.all(ChicaneMetrics.edgePadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          GlassPanel(
                            isDark: isDark,
                            borderRadius: 18,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                            child: Text(
                              'CHICANE',
                              style: TextStyle(
                                color: ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 2.2,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Semantics(
                            button: true,
                            label: 'Open diagnostic logs',
                            child: TactilePress(
                              onTap: _openLogs,
                              child: GlassPanel(
                                isDark: isDark,
                                borderRadius: 18,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      statusLabel,
                                      style: ChicaneTheme.monoReadout(
                                        color: _coreError != null ? ChicaneColors.vermilion : muted,
                                        size: 11,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Icon(Icons.article_outlined, color: ink, size: 16),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Isolated live GPS speed card (solid high contrast, never rebuilds map).
                          RepaintBoundary(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                              decoration: BoxDecoration(
                                color: solidBg,
                                borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                                border: Border.all(color: solidBorder, width: 1.2),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  ValueListenableBuilder<int>(
                                    valueListenable: _speedKmh,
                                    builder: (_, kmh, _) {
                                      return Text(
                                        kmh.toString().padLeft(2, '0'),
                                        style: ChicaneTheme.monoReadout(
                                          color: ink,
                                          size: 28,
                                          weight: FontWeight.w700,
                                          letterSpacing: 0.2,
                                        ).copyWith(height: 1.0),
                                      );
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Text(
                                      'KM/H',
                                      style: ChicaneTheme.monoReadout(
                                        color: muted,
                                        size: 10,
                                        weight: FontWeight.w600,
                                      ).copyWith(height: 1.0),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          GlassPanel(
                            isDark: isDark,
                            borderRadius: 20,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _CapsuleButton(
                                  icon: isDark ? Icons.wb_sunny_outlined : Icons.dark_mode_outlined,
                                  iconColor: ink,
                                  tooltip: isDark ? 'Switch to daylight map' : 'Switch to dark map',
                                  onTap: _handleThemeToggle,
                                ),
                                Container(
                                  width: 28,
                                  height: 0.6,
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.16)
                                      : Colors.black.withValues(alpha: 0.12),
                                ),
                                _CapsuleButton(
                                  icon: Icons.my_location_outlined,
                                  iconColor: ink,
                                  tooltip: 'Center on current location',
                                  onTap: _recenter,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CapsuleButton extends StatelessWidget {
  const _CapsuleButton({
    required this.icon,
    required this.iconColor,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: TactilePress(
        onTap: onTap,
        child: SizedBox(
          width: ChicaneMetrics.gloveTarget,
          height: ChicaneMetrics.gloveTarget,
          child: Icon(icon, color: iconColor, size: 22),
        ),
      ),
    );
  }
}
