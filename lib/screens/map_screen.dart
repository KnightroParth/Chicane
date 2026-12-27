import 'dart:math';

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
  CameraPosition _lastCamera = _defaultCamera;
  GlassRenderMode _glassMode = GlassRenderMode.liveBlur;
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
    AppLogger.instance.info('map', 'MapLibre controller ready');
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

  void _handleThemeToggle() {
    final current = _mapController?.cameraPosition;
    if (current != null) {
      _lastCamera = current;
    }
    HapticFeedback.selectionClick();
    widget.onToggleTheme();
  }

  void _toggleGlassMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _glassMode = _glassMode == GlassRenderMode.liveBlur
          ? GlassRenderMode.frosted
          : GlassRenderMode.liveBlur;
    });
    AppLogger.instance.info('ui', 'Glass mode switched to ${_glassMode.name}');
  }

  void _openLogs() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LogsScreen(isDark: widget.isDark),
      ),
    );
  }

  void _showAttributionDialog() {
    final isDark = widget.isDark;
    final ink = isDark ? ChicaneColors.bone : ChicaneColors.carbon;
    final muted = isDark ? ChicaneColors.mutedDark : ChicaneColors.mutedLight;

    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(
            'Map Attribution',
            style: TextStyle(
              color: ink,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Vector tiles and base Liberty style by OpenFreeMap (OpenMapTiles schema).',
                style: TextStyle(color: ink, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 8),
              Text(
                'Map data copyright OpenStreetMap contributors (ODbL).',
                style: TextStyle(color: muted, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 12),
              Text(
                'Elevation hillshading from AWS Open Data Terrain Tiles (Terrarium format, Tilezen and contributors).',
                style: TextStyle(color: muted, fontSize: 12, height: 1.4),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'CLOSE',
                style: ChicaneTheme.monoReadout(color: ink),
              ),
            ),
          ],
        );
      },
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
      statusLabel = 'CORE ${_coreStatus!.version} ${_coreStatus!.arch.toUpperCase()}';
    } else if (_coreError != null) {
      statusLabel = 'CORE ERR';
    } else {
      statusLabel = 'CORE ...';
    }

    final glassLabel = _glassMode == GlassRenderMode.liveBlur ? 'BLUR' : 'FROST';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        body: Stack(
          children: [
            MapLibreMap(
              key: ValueKey<bool>(isDark),
              styleString: isDark ? _darkStyleAsset : _dayStyleAsset,
              initialCameraPosition: _lastCamera,
              trackCameraPosition: true,
              myLocationEnabled: false,
              compassEnabled: false,
              rotateGesturesEnabled: true,
              tiltGesturesEnabled: true,
              attributionButtonPosition: AttributionButtonPosition.bottomRight,
              attributionButtonMargins: const Point<num>(16, 224),
              onMapCreated: _onMapCreated,
              onStyleLoadedCallback: _onStyleLoaded,
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(ChicaneMetrics.edgePadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Glass top bar: wordmark, Rust bridge status, and logs trigger.
                    Row(
                      children: [
                        GlassPanel(
                          isDark: isDark,
                          mode: _glassMode,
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
                          mode: _glassMode,
                          child: Text(
                            statusLabel,
                            style: ChicaneTheme.monoReadout(
                              color: _coreError != null ? ChicaneColors.vermilion : muted,
                              size: 11,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _GlassIconButton(
                          isDark: isDark,
                          mode: _glassMode,
                          iconColor: ink,
                          icon: Icons.article_outlined,
                          tooltip: 'Open diagnostic logs',
                          onTap: _openLogs,
                        ),
                      ],
                    ),
                    const Spacer(),
                    // Bottom dock: solid high-contrast speed sample + glass map controls.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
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
                            const SizedBox(height: 8),
                            GestureDetector(
                              onTap: _showAttributionDialog,
                              behavior: HitTestBehavior.opaque,
                              child: GlassPanel(
                                isDark: isDark,
                                mode: _glassMode,
                                borderRadius: 6,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                child: Text(
                                  'OSM / OpenFreeMap / AWS Terrain',
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Live prototype toggle: BackdropFilter vs frosted fallback.
                            _GlassLabeledButton(
                              isDark: isDark,
                              mode: _glassMode,
                              ink: ink,
                              label: glassLabel,
                              tooltip: 'Toggle glass rendering mode',
                              onTap: _toggleGlassMode,
                            ),
                            const SizedBox(height: 10),
                            _GlassIconButton(
                              isDark: isDark,
                              mode: _glassMode,
                              iconColor: ink,
                              icon: isDark ? Icons.wb_sunny_outlined : Icons.dark_mode_outlined,
                              tooltip: isDark ? 'Switch to daylight map' : 'Switch to dark map',
                              onTap: _handleThemeToggle,
                            ),
                            const SizedBox(height: 10),
                            _GlassIconButton(
                              isDark: isDark,
                              mode: _glassMode,
                              iconColor: ink,
                              icon: Icons.my_location_outlined,
                              tooltip: 'Center on Tamhini Ghat',
                              onTap: _recenter,
                            ),
                          ],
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

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.isDark,
    required this.mode,
    required this.iconColor,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final bool isDark;
  final GlassRenderMode mode;
  final Color iconColor;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: GlassPanel(
          isDark: isDark,
          mode: mode,
          padding: EdgeInsets.zero,
          child: SizedBox(
            width: ChicaneMetrics.gloveTarget,
            height: ChicaneMetrics.gloveTarget,
            child: Icon(icon, color: iconColor, size: 22),
          ),
        ),
      ),
    );
  }
}

class _GlassLabeledButton extends StatelessWidget {
  const _GlassLabeledButton({
    required this.isDark,
    required this.mode,
    required this.ink,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final bool isDark;
  final GlassRenderMode mode;
  final Color ink;
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: GlassPanel(
          isDark: isDark,
          mode: mode,
          padding: EdgeInsets.zero,
          child: SizedBox(
            width: ChicaneMetrics.gloveTarget,
            height: ChicaneMetrics.gloveTarget,
            child: Center(
              child: Text(
                label,
                style: ChicaneTheme.monoReadout(
                  color: ink,
                  size: 10.5,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
