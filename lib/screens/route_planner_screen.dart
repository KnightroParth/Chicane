import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:share_plus/share_plus.dart';

import '../services/app_logger.dart';
import '../services/routing_provider.dart';
import '../theme/chicane_glass.dart';
import '../theme/chicane_theme.dart';

enum _PinTarget { destination, start }

class RoutePlannerScreen extends StatefulWidget {
  const RoutePlannerScreen({
    super.key,
    required this.isDark,
    this.initialOrigin,
    this.onStartRide,
  });

  final bool isDark;
  final LatLng? initialOrigin;
  final VoidCallback? onStartRide;

  @override
  State<RoutePlannerScreen> createState() => _RoutePlannerScreenState();
}

class _RoutePlannerScreenState extends State<RoutePlannerScreen> {
  static const String _darkStyleAsset = 'assets/map_styles/chicane_dark.json';
  static const String _dayStyleAsset = 'assets/map_styles/chicane_daylight.json';
  static const LatLng _defaultCenter = LatLng(18.4455, 73.4282);

  final RoutingProvider _provider = ValhallaRoutingProvider();

  MapLibreMapController? _controller;
  bool _styleReady = false;
  LatLng? _origin;
  LatLng? _destination;
  _PinTarget _pinTarget = _PinTarget.destination;
  RoutingOptions _options = const RoutingOptions();

  List<PlannedRoute> _routes = const [];
  int _selectedIdx = 0;
  bool _loading = false;
  String? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _origin = widget.initialOrigin;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onMapTap(math.Point<double> _, LatLng latLng) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_pinTarget == _PinTarget.start) {
        _origin = latLng;
        _pinTarget = _PinTarget.destination;
      } else {
        _destination = latLng;
      }
      _error = null;
    });
    _redrawOverlay();
    _scheduleRouteFetch();
  }

  void _scheduleRouteFetch() {
    _debounce?.cancel();
    if (_origin == null || _destination == null) return;
    _debounce = Timer(const Duration(milliseconds: 350), _fetchRoutes);
  }

  Future<void> _fetchRoutes() async {
    final o = _origin;
    final d = _destination;
    if (o == null || d == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await _provider.computeRoutes(
        origin: o,
        destination: d,
        options: _options,
      );
      if (!mounted) return;
      setState(() {
        _routes = result;
        _selectedIdx = 0;
        _loading = false;
      });
      await _redrawOverlay();
      await _fitSelectedRoute();
    } catch (err, stack) {
      AppLogger.instance.error('route', err, stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = err.toString().replaceFirst('HttpException: ', '');
      });
    }
  }

  Future<void> _redrawOverlay() async {
    final c = _controller;
    if (c == null || !_styleReady) return;

    await c.clearLines();
    await c.clearCircles();

    // Draw unselected alternates first so active route stays crisp on top.
    for (var i = 0; i < _routes.length; i++) {
      if (i == _selectedIdx) continue;
      final pts = _routes[i].points;
      if (pts.length >= 2) {
        await c.addLine(
          LineOptions(
            geometry: pts,
            lineColor: widget.isDark ? '#495261' : '#9E978B',
            lineWidth: 3.5,
            lineOpacity: 0.72,
          ),
        );
      }
    }

    if (_routes.isNotEmpty && _selectedIdx < _routes.length) {
      final active = _routes[_selectedIdx].points;
      if (active.length >= 2) {
        await c.addLine(
          LineOptions(
            geometry: active,
            lineColor: widget.isDark ? '#0B0D0F' : '#111315',
            lineWidth: 7.5,
            lineOpacity: 0.9,
          ),
        );
        await c.addLine(
          LineOptions(
            geometry: active,
            lineColor: widget.isDark ? '#F2F0EB' : '#F7EDD4',
            lineWidth: 4.5,
            lineOpacity: 0.98,
          ),
        );
      }
    }

    if (_origin != null) {
      await c.addCircle(
        CircleOptions(
          geometry: _origin!,
          circleRadius: 6.5,
          circleColor: widget.isDark ? '#F2F0EB' : '#111315',
          circleStrokeWidth: 2.2,
          circleStrokeColor: widget.isDark ? '#0B0D0F' : '#F4F2ED',
        ),
      );
    }

    if (_destination != null) {
      await c.addCircle(
        CircleOptions(
          geometry: _destination!,
          circleRadius: 7.0,
          circleColor: '#E8452C',
          circleStrokeWidth: 2.0,
          circleStrokeColor: '#F2F0EB',
        ),
      );
    }
  }

  Future<void> _fitSelectedRoute() async {
    final c = _controller;
    if (c == null || _routes.isEmpty || _selectedIdx >= _routes.length) return;
    final pts = _routes[_selectedIdx].points;
    if (pts.length < 2) return;

    var minLat = pts.first.latitude;
    var maxLat = pts.first.latitude;
    var minLon = pts.first.longitude;
    var maxLon = pts.first.longitude;
    for (final p in pts) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLon = math.min(minLon, p.longitude);
      maxLon = math.max(maxLon, p.longitude);
    }
    await c.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLon),
          northeast: LatLng(maxLat, maxLon),
        ),
        left: 44,
        right: 44,
        top: 100,
        bottom: 290,
      ),
    );
  }

  void _setOptions(RoutingOptions next) {
    HapticFeedback.selectionClick();
    setState(() => _options = next);
    _scheduleRouteFetch();
  }

  Future<void> _shareGpx() async {
    if (_routes.isEmpty || _selectedIdx >= _routes.length) return;
    HapticFeedback.selectionClick();
    final route = _routes[_selectedIdx];
    await SharePlus.instance.share(
      ShareParams(
        text: route.toGpx(),
        title: 'Chicane ${ _options.mode.name } route',
      ),
    );
  }

  void _startRiding() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop();
    widget.onStartRide?.call();
  }

  String _formatEta(double seconds) {
    final mins = (seconds / 60).round();
    if (mins < 60) return '$mins m';
    final h = mins ~/ 60;
    final m = mins % 60;
    return '${h}h ${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final bg = isDark ? ChicaneColors.asphalt : ChicaneColors.paper;
    final surface = isDark ? ChicaneColors.slate : ChicaneColors.cardLight;
    final border = isDark ? ChicaneColors.hairlineDark : ChicaneColors.hairlineLight;
    final ink = isDark ? ChicaneColors.bone : ChicaneColors.carbon;
    final muted = isDark ? ChicaneColors.mutedDark : ChicaneColors.mutedLight;

    final initialCenter = _origin ?? _defaultCenter;

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        children: [
          RepaintBoundary(
            child: MapLibreMap(
              styleString: isDark ? _darkStyleAsset : _dayStyleAsset,
              initialCameraPosition: CameraPosition(target: initialCenter, zoom: 11.2),
              androidView: const AndroidMapView(
                surface: AndroidMapSurface.textureView,
              ),
              trackCameraPosition: false,
              myLocationEnabled: widget.initialOrigin != null,
              compassEnabled: false,
              attributionEnabled: false,
              onMapClick: _onMapTap,
              onMapCreated: (c) => _controller = c,
              onStyleLoadedCallback: () {
                _styleReady = true;
                _redrawOverlay();
              },
            ),
          ),
          SafeArea(
            child: GlassBackdropScope(
              child: Padding(
                padding: const EdgeInsets.all(ChicaneMetrics.edgePadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Minimal top bar: back button + tap-pin selector.
                    Row(
                      children: [
                        TactilePress(
                          onTap: () => Navigator.of(context).pop(),
                          child: GlassPanel(
                            isDark: isDark,
                            borderRadius: 18,
                            padding: const EdgeInsets.all(10),
                            child: Icon(Icons.arrow_back, color: ink, size: 20),
                          ),
                        ),
                        const SizedBox(width: 10),
                        GlassPanel(
                          isDark: isDark,
                          borderRadius: 18,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _PinChip(
                                label: 'START',
                                active: _pinTarget == _PinTarget.start,
                                ink: ink,
                                muted: muted,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _pinTarget = _PinTarget.start);
                                },
                              ),
                              const SizedBox(width: 6),
                              _PinChip(
                                label: 'DEST',
                                active: _pinTarget == _PinTarget.destination,
                                ink: ink,
                                muted: muted,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _pinTarget = _PinTarget.destination);
                                },
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        if (_routes.isNotEmpty)
                          TactilePress(
                            onTap: _shareGpx,
                            child: GlassPanel(
                              isDark: isDark,
                              borderRadius: 18,
                              padding: const EdgeInsets.all(10),
                              child: Icon(Icons.ios_share_outlined, color: ink, size: 19),
                            ),
                          ),
                      ],
                    ),
                    const Spacer(),
                    // Solid high-contrast bottom planning panel.
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: border, width: 1.2),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Profile selector.
                          Row(
                            children: [
                              for (final mode in RoutingMode.values) ...[
                                if (mode != RoutingMode.fast) const SizedBox(width: 8),
                                Expanded(
                                  child: _ModeButton(
                                    label: mode.name.toUpperCase(),
                                    selected: _options.mode == mode,
                                    ink: ink,
                                    bg: bg,
                                    surface: surface,
                                    border: border,
                                    onTap: () => _setOptions(_options.copyWith(mode: mode)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          // Compact surface toggles.
                          Row(
                            children: [
                              _ToggleChip(
                                label: 'AVOID TOLLS',
                                active: _options.avoidTolls,
                                ink: ink,
                                muted: muted,
                                border: border,
                                onTap: () => _setOptions(
                                  _options.copyWith(avoidTolls: !_options.avoidTolls),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _ToggleChip(
                                label: 'UNPAVED OK',
                                active: _options.allowUnpaved,
                                ink: ink,
                                muted: muted,
                                border: border,
                                onTap: () => _setOptions(
                                  _options.copyWith(allowUnpaved: !_options.allowUnpaved),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (_loading)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(color: ink, strokeWidth: 2),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    'Scoring curves...',
                                    style: ChicaneTheme.monoReadout(color: muted, size: 11.5),
                                  ),
                                ],
                              ),
                            )
                          else if (_error != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                _error!,
                                style: TextStyle(color: ChicaneColors.vermilion, fontSize: 12),
                              ),
                            )
                          else if (_routes.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                _origin == null
                                    ? 'Switch to START and tap the map, then tap DEST.'
                                    : 'Tap anywhere on the map to set your destination.',
                                style: TextStyle(color: muted, fontSize: 12.5),
                              ),
                            )
                          else ...[
                            SizedBox(
                              height: 76,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: _routes.length,
                                separatorBuilder: (_, _) => const SizedBox(width: 8),
                                itemBuilder: (context, idx) {
                                  final r = _routes[idx];
                                  final selected = idx == _selectedIdx;
                                  return GestureDetector(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() => _selectedIdx = idx);
                                      _redrawOverlay();
                                      _fitSelectedRoute();
                                    },
                                    child: Container(
                                      width: 170,
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: surface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: selected ? ink : border,
                                          width: selected ? 1.5 : 1.0,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                'FLOW ${r.flowScore}',
                                                style: ChicaneTheme.monoReadout(
                                                  color: ink,
                                                  size: 12,
                                                  weight: FontWeight.w700,
                                                ),
                                              ),
                                              const Spacer(),
                                              Text(
                                                _formatEta(r.durationS),
                                                style: ChicaneTheme.monoReadout(
                                                  color: muted,
                                                  size: 11,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Text(
                                            '${r.distanceKm.toStringAsFixed(1)} km  |  ${r.cornerCount} curves  |  ${r.hairpinCount} HP',
                                            style: ChicaneTheme.monoReadout(
                                              color: muted,
                                              size: 9.8,
                                              weight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            if (widget.onStartRide != null) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                height: ChicaneMetrics.gloveTarget,
                                child: ElevatedButton(
                                  onPressed: _startRiding,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: ink,
                                    foregroundColor: bg,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                                    ),
                                  ),
                                  child: Text(
                                    'START RIDE',
                                    style: ChicaneTheme.monoReadout(
                                      color: bg,
                                      size: 13,
                                      weight: FontWeight.w700,
                                      letterSpacing: 1.4,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinChip extends StatelessWidget {
  const _PinChip({
    required this.label,
    required this.active,
    required this.ink,
    required this.muted,
    required this.onTap,
  });

  final String label;
  final bool active;
  final Color ink;
  final Color muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: active ? ink.withValues(alpha: 0.14) : Colors.transparent,
        ),
        child: Text(
          label,
          style: ChicaneTheme.monoReadout(
            color: active ? ink : muted,
            size: 10.5,
            weight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.label,
    required this.selected,
    required this.ink,
    required this.bg,
    required this.surface,
    required this.border,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color ink;
  final Color bg;
  final Color surface;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TactilePress(
      onTap: onTap,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? ink : surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? ink : border),
        ),
        child: Text(
          label,
          style: ChicaneTheme.monoReadout(
            color: selected ? bg : ink,
            size: 11,
            weight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.active,
    required this.ink,
    required this.muted,
    required this.border,
    required this.onTap,
  });

  final String label;
  final bool active;
  final Color ink;
  final Color muted;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? ink : border),
        ),
        child: Text(
          label,
          style: ChicaneTheme.monoReadout(
            color: active ? ink : muted,
            size: 10,
            weight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
