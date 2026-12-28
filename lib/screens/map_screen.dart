import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/ride_record.dart';
import '../services/app_logger.dart';
import '../services/ride_recorder_service.dart';
import '../src/rust/api/health.dart';
import '../theme/chicane_glass.dart';
import '../theme/chicane_theme.dart';
import 'logs_screen.dart';
import 'ride_detail_screen.dart';
import 'rides_screen.dart';
import 'route_planner_screen.dart';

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

  static const CameraPosition _fallbackCamera = CameraPosition(
    target: LatLng(18.4455, 73.4282),
    zoom: 11.4,
    tilt: 24.0,
    bearing: 0.0,
  );

  static const List<String> _hazardKinds = [
    'Pothole',
    'Gravel',
    'Water',
    'Oil',
    'Bump',
  ];

  MapLibreMapController? _mapController;
  StreamSubscription<Position>? _positionSub;
  final ValueNotifier<int> _speedKmh = ValueNotifier<int>(0);
  final RideRecorderService _recorder = RideRecorderService.instance;

  LatLng? _lastLocation;
  bool _locationGranted = false;
  bool _centeredOnce = false;
  bool _showHazardStrip = false;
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
    } catch (err, stack) {
      AppLogger.instance.error('rust', err, stack);
      if (!mounted) return;
      setState(() {
        _coreError = err.toString();
      });
    }
  }

  Future<void> _initLocation({bool forRecording = false}) async {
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

      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) {
        _onPositionUpdate(lastKnown);
      }

      _positionSub?.cancel();
      _positionSub = Geolocator.getPositionStream(
        locationSettings: _recorder.buildForegroundLocationSettings(
          recording: forRecording,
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
    _recorder.onGpsPosition(pos);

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
      await _initLocation(forRecording: _recorder.isRecording.value);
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

  Future<void> _handleRecordButton() async {
    HapticFeedback.mediumImpact();
    if (!_recorder.isRecording.value) {
      await _initLocation(forRecording: true);
      await _recorder.start();
      return;
    }
    await _showStopSheet();
  }

  Future<void> _showStopSheet() async {
    final isDark = widget.isDark;
    final bg = isDark ? ChicaneColors.slate : ChicaneColors.paper;
    final ink = isDark ? ChicaneColors.bone : ChicaneColors.carbon;
    final muted = isDark ? ChicaneColors.mutedDark : ChicaneColors.mutedLight;

    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'END RIDE?',
                style: ChicaneTheme.monoReadout(color: muted, size: 11, letterSpacing: 1.4),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: ChicaneMetrics.gloveTarget,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop('save'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ink,
                    foregroundColor: bg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                    ),
                  ),
                  child: Text(
                    'SAVE RIDE',
                    style: ChicaneTheme.monoReadout(color: bg, size: 13, weight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: ChicaneMetrics.gloveTarget,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop('keep'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ink,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                    ),
                  ),
                  child: Text(
                    'KEEP RECORDING',
                    style: ChicaneTheme.monoReadout(color: ink, size: 12.5, weight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.of(context).pop('discard'),
                child: Text(
                  'DISCARD',
                  style: ChicaneTheme.monoReadout(color: ChicaneColors.vermilion, size: 11.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (action == 'save') {
      setState(() => _showHazardStrip = false);
      final saved = await _recorder.stopAndSave();
      await _initLocation(forRecording: false);
      if (saved != null && mounted) {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => RideDetailScreen(ride: saved, isDark: widget.isDark),
          ),
        );
      }
    } else if (action == 'discard') {
      setState(() => _showHazardStrip = false);
      await _recorder.discard();
      await _initLocation(forRecording: false);
    }
  }

  void _markHazard(String kind) {
    HapticFeedback.heavyImpact();
    final ok = _recorder.markHazard(kind);
    setState(() => _showHazardStrip = false);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(milliseconds: 1400),
        content: Text(ok ? 'Marked $kind.' : 'Waiting for GPS fix.'),
      ),
    );
  }

  void _openPlanner() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoutePlannerScreen(
          isDark: widget.isDark,
          initialOrigin: _lastLocation,
          onStartRide: () {
            if (!_recorder.isRecording.value) {
              unawaited(_handleRecordButton());
            }
          },
        ),
      ),
    );
  }

  void _openRides() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RidesScreen(isDark: widget.isDark),
      ),
    );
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
                      // Top row: strictly 2 compact Liquid Glass pills.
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
                          GlassPanel(
                            isDark: isDark,
                            borderRadius: 18,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TactilePress(
                                  onTap: _openPlanner,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.alt_route_outlined, color: ink, size: 16),
                                        const SizedBox(width: 4),
                                        Text(
                                          'PLAN',
                                          style: ChicaneTheme.monoReadout(color: ink, size: 10.5),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 0.6,
                                  height: 16,
                                  margin: const EdgeInsets.symmetric(horizontal: 4),
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.16)
                                      : Colors.black.withValues(alpha: 0.12),
                                ),
                                TactilePress(
                                  onTap: _openRides,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.route_outlined, color: ink, size: 16),
                                        const SizedBox(width: 4),
                                        Text(
                                          'RIDES',
                                          style: ChicaneTheme.monoReadout(color: ink, size: 10.5),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 0.6,
                                  height: 16,
                                  margin: const EdgeInsets.symmetric(horizontal: 4),
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.16)
                                      : Colors.black.withValues(alpha: 0.12),
                                ),
                                TactilePress(
                                  onTap: _openLogs,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                    child: Icon(
                                      Icons.article_outlined,
                                      color: _coreError != null ? ChicaneColors.vermilion : ink,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      // Quick one-tap hazard bar (solid high contrast, only visible when toggled).
                      if (_showHazardStrip)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: _hazardKinds.map((kind) {
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: TactilePress(
                                    onTap: () => _markHazard(kind),
                                    child: Container(
                                      height: 48,
                                      padding: const EdgeInsets.symmetric(horizontal: 16),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: solidBg,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: ChicaneColors.vermilion,
                                          width: 1.4,
                                        ),
                                      ),
                                      child: Text(
                                        kind.toUpperCase(),
                                        style: ChicaneTheme.monoReadout(
                                          color: ink,
                                          size: 11.5,
                                          weight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      // Bottom dock: solid high-contrast speed/ride card + glove controls.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          RepaintBoundary(
                            child: ValueListenableBuilder<bool>(
                              valueListenable: _recorder.isRecording,
                              builder: (_, recording, _) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                                  decoration: BoxDecoration(
                                    color: solidBg,
                                    borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                                    border: Border.all(
                                      color: recording ? ChicaneColors.vermilion : solidBorder,
                                      width: 1.2,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (recording) ...[
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 7,
                                              height: 7,
                                              decoration: const BoxDecoration(
                                                color: ChicaneColors.vermilion,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            ValueListenableBuilder<double>(
                                              valueListenable: _recorder.elapsedS,
                                              builder: (_, secs, _) => Text(
                                                formatDurationShort(secs),
                                                style: ChicaneTheme.monoReadout(color: ink, size: 11),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            ValueListenableBuilder<double>(
                                              valueListenable: _recorder.distanceKm,
                                              builder: (_, km, _) => Text(
                                                '${km.toStringAsFixed(1)} km',
                                                style: ChicaneTheme.monoReadout(color: muted, size: 11),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                      ],
                                      Row(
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
                                          if (recording) ...[
                                            const SizedBox(width: 12),
                                            Padding(
                                              padding: const EdgeInsets.only(bottom: 2),
                                              child: ValueListenableBuilder<int>(
                                                valueListenable: _recorder.leanDeg,
                                                builder: (_, deg, _) {
                                                  final side = deg == 0
                                                      ? ''
                                                      : (deg > 0 ? 'R ' : 'L ');
                                                  return Text(
                                                    '$side${deg.abs()}°',
                                                    style: ChicaneTheme.monoReadout(
                                                      color: ink,
                                                      size: 14,
                                                      weight: FontWeight.w700,
                                                    ).copyWith(height: 1.0),
                                                  );
                                                },
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                          const Spacer(),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              GlassPanel(
                                isDark: isDark,
                                borderRadius: 20,
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _CapsuleButton(
                                      icon: isDark
                                          ? Icons.wb_sunny_outlined
                                          : Icons.dark_mode_outlined,
                                      iconColor: ink,
                                      tooltip: isDark
                                          ? 'Switch to daylight map'
                                          : 'Switch to dark map',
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
                              const SizedBox(height: 10),
                              ValueListenableBuilder<bool>(
                                valueListenable: _recorder.isRecording,
                                builder: (_, recording, _) {
                                  return Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (recording) ...[
                                        Semantics(
                                          button: true,
                                          label: 'Mark road hazard',
                                          child: TactilePress(
                                            onTap: () {
                                              HapticFeedback.selectionClick();
                                              setState(() => _showHazardStrip = !_showHazardStrip);
                                            },
                                            child: Container(
                                              width: ChicaneMetrics.gloveTarget,
                                              height: ChicaneMetrics.gloveTarget,
                                              decoration: BoxDecoration(
                                                color: solidBg,
                                                borderRadius: BorderRadius.circular(16),
                                                border: Border.all(
                                                  color: ChicaneColors.vermilion,
                                                  width: 1.5,
                                                ),
                                              ),
                                              child: const Icon(
                                                Icons.warning_amber_rounded,
                                                color: ChicaneColors.vermilion,
                                                size: 24,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                      ],
                                      Semantics(
                                        button: true,
                                        label: recording ? 'Stop recording ride' : 'Start recording ride',
                                        child: TactilePress(
                                          onTap: _handleRecordButton,
                                          child: Container(
                                            width: ChicaneMetrics.gloveTarget,
                                            height: ChicaneMetrics.gloveTarget,
                                            decoration: BoxDecoration(
                                              color: recording ? ChicaneColors.vermilion : solidBg,
                                              borderRadius: BorderRadius.circular(16),
                                              border: Border.all(
                                                color: recording
                                                    ? ChicaneColors.vermilion
                                                    : solidBorder,
                                                width: 1.4,
                                              ),
                                            ),
                                            child: Center(
                                              child: recording
                                                  ? Container(
                                                      width: 18,
                                                      height: 18,
                                                      decoration: BoxDecoration(
                                                        color: ChicaneColors.bone,
                                                        borderRadius: BorderRadius.circular(4),
                                                      ),
                                                    )
                                                  : Container(
                                                      width: 18,
                                                      height: 18,
                                                      decoration: const BoxDecoration(
                                                        color: ChicaneColors.vermilion,
                                                        shape: BoxShape.circle,
                                                      ),
                                                    ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ],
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
