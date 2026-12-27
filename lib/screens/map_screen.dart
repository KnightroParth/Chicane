import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  // Tamhini Ghat, Western Ghats (Pune region) showcases hillshading and curvy roads.
  static const CameraPosition _defaultCamera = CameraPosition(
    target: LatLng(18.4455, 73.4282),
    zoom: 11.4,
    tilt: 32.0,
    bearing: 280.0,
  );

  MapLibreMapController? _mapController;
  CoreStatus? _coreStatus;
  String? _coreError;

  @override
  void initState() {
    super.initState();
    _loadRustStatus();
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

  void _onMapCreated(MapLibreMapController controller) {
    _mapController = controller;
    AppLogger.instance.info('map', 'MapLibre controller ready (textureView)');
  }

  void _onStyleLoaded() {
    AppLogger.instance.info(
      'map',
      'Style loaded (${widget.isDark ? "chicane_dark" : "chicane_daylight"})',
    );
  }

  void _recenter() {
    HapticFeedback.selectionClick();
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(_defaultCamera),
    );
  }

  Future<void> _handleThemeToggle() async {
    HapticFeedback.selectionClick();
    final nextDark = !widget.isDark;
    widget.onToggleTheme();
    // Swap styles in place so the native map view is never torn down or recreated.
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
            // TextureView keeps MapLibre inside Flutter's GPU texture composition
            // for instant touch response and true Liquid Glass shader refraction.
            RepaintBoundary(
              child: MapLibreMap(
                styleString: _darkStyleAsset,
                initialCameraPosition: _defaultCamera,
                androidView: const AndroidMapView(
                  surface: AndroidMapSurface.textureView,
                ),
                // Disabled per-frame platform channel sync to eliminate touch pan lag.
                trackCameraPosition: false,
                myLocationEnabled: false,
                compassEnabled: false,
                attributionEnabled: false,
                rotateGesturesEnabled: true,
                tiltGesturesEnabled: true,
                onMapCreated: _onMapCreated,
                onStyleLoadedCallback: _onStyleLoaded,
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(ChicaneMetrics.edgePadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Minimal top bar: two compact Liquid Glass pills (kept low-count for smooth FPS).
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
                          child: GestureDetector(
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
                    // Bottom dock: solid high-contrast speed readout + single grouped Liquid Glass rail.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Solid high-contrast readout card (never glass, per design rules).
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: solidBg,
                            borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                            border: Border.all(color: solidBorder, width: 1.2),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '00',
                                style: ChicaneTheme.monoReadout(
                                  color: ink,
                                  size: 28,
                                  weight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'KM/H',
                                style: ChicaneTheme.monoReadout(
                                  color: muted,
                                  size: 10,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // One shared Liquid Glass capsule housing both glove-sized map buttons.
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
                                tooltip: 'Center on Tamhini Ghat',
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
      child: InkWell(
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
