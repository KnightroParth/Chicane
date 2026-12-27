import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:share_plus/share_plus.dart';

import '../models/ride_record.dart';
import '../services/app_logger.dart';
import '../services/ride_store.dart';
import '../src/rust/api/recording.dart';
import '../theme/chicane_theme.dart';

class RideDetailScreen extends StatefulWidget {
  const RideDetailScreen({
    super.key,
    required this.ride,
    required this.isDark,
  });

  final RideRecord ride;
  final bool isDark;

  @override
  State<RideDetailScreen> createState() => _RideDetailScreenState();
}

class _RideDetailScreenState extends State<RideDetailScreen> {
  static const String _darkStyleAsset = 'assets/map_styles/chicane_dark.json';
  static const String _dayStyleAsset = 'assets/map_styles/chicane_daylight.json';

  MapLibreMapController? _controller;
  List<DecodedTrackPoint> _points = const [];
  bool _loading = true;
  bool _styleReady = false;
  bool _drewOverlay = false;

  @override
  void initState() {
    super.initState();
    _loadPoints();
  }

  Future<void> _loadPoints() async {
    try {
      final pts = await RideStore.instance.loadDecodedPoints(widget.ride);
      AppLogger.instance.info(
        'ride',
        'Loaded ${pts.length} track points and ${widget.ride.hazards.length} hazards for replay',
      );
      if (!mounted) return;
      setState(() {
        _points = pts;
        _loading = false;
      });
      _tryDrawOverlay();
    } catch (err, stack) {
      AppLogger.instance.error('ride', err, stack);
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _tryDrawOverlay() async {
    final c = _controller;
    if (c == null || !_styleReady || _drewOverlay) return;
    if (_points.isEmpty && widget.ride.hazards.isEmpty) return;
    _drewOverlay = true;

    try {
      final coords = <LatLng>[];
      if (_points.isNotEmpty) {
        coords.addAll(_points.map((p) => LatLng(p.lat, p.lon)));
        if (coords.length >= 2) {
          await c.addLine(
            LineOptions(
              geometry: coords,
              lineColor: widget.isDark ? '#F2F0EB' : '#111315',
              lineWidth: 4.0,
              lineOpacity: 0.92,
            ),
          );
        }

        // Start & end markers.
        await c.addCircle(
          CircleOptions(
            geometry: coords.first,
            circleRadius: 6.0,
            circleColor: widget.isDark ? '#F2F0EB' : '#111315',
            circleStrokeWidth: 2.0,
            circleStrokeColor: widget.isDark ? '#0B0D0F' : '#F4F2ED',
          ),
        );
        if (coords.length >= 2) {
          await c.addCircle(
            CircleOptions(
              geometry: coords.last,
              circleRadius: 6.0,
              circleColor: '#E8452C',
              circleStrokeWidth: 2.0,
              circleStrokeColor: widget.isDark ? '#0B0D0F' : '#F4F2ED',
            ),
          );
        }
      }

      // Hazard pins in vermilion.
      for (final h in widget.ride.hazards) {
        final hPt = LatLng(h.lat, h.lon);
        if (_points.isEmpty) {
          coords.add(hPt);
        }
        await c.addCircle(
          CircleOptions(
            geometry: hPt,
            circleRadius: 5.5,
            circleColor: '#E8452C',
            circleStrokeWidth: 1.5,
            circleStrokeColor: '#F2F0EB',
          ),
        );
      }

      if (coords.isEmpty) return;

      // Fit bounds cleanly.
      var minLat = coords.first.latitude;
      var maxLat = coords.first.latitude;
      var minLon = coords.first.longitude;
      var maxLon = coords.first.longitude;
      for (final pt in coords) {
        minLat = math.min(minLat, pt.latitude);
        maxLat = math.max(maxLat, pt.latitude);
        minLon = math.min(minLon, pt.longitude);
        maxLon = math.max(maxLon, pt.longitude);
      }
      if ((maxLat - minLat).abs() < 0.0005 && (maxLon - minLon).abs() < 0.0005) {
        await c.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(target: coords.first, zoom: 15.0),
          ),
        );
      } else {
        await c.animateCamera(
          CameraUpdate.newLatLngBounds(
            LatLngBounds(
              southwest: LatLng(minLat, minLon),
              northeast: LatLng(maxLat, maxLon),
            ),
            left: 42,
            right: 42,
            top: 42,
            bottom: 42,
          ),
        );
      }
    } catch (err, stack) {
      AppLogger.instance.error('ride', 'Replay overlay failed: $err', stack);
    }
  }

  Future<void> _shareGpx() async {
    HapticFeedback.selectionClick();
    if (_points.isEmpty) return;
    final gpx = widget.ride.toGpx(_points);
    await SharePlus.instance.share(
      ShareParams(
        text: gpx,
        title: 'Chicane Ride ${widget.ride.id}.gpx',
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final isDark = widget.isDark;
    final ink = isDark ? ChicaneColors.bone : ChicaneColors.carbon;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ride?', style: TextStyle(color: ink, fontSize: 16)),
        content: Text(
          'Removes this local recording and its .trk file permanently.',
          style: TextStyle(
            color: isDark ? ChicaneColors.mutedDark : ChicaneColors.mutedLight,
            fontSize: 13,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('CANCEL', style: ChicaneTheme.monoReadout(color: ink)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              'DELETE',
              style: ChicaneTheme.monoReadout(color: ChicaneColors.vermilion),
            ),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await RideStore.instance.deleteRide(widget.ride.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final bg = isDark ? ChicaneColors.asphalt : ChicaneColors.paper;
    final surface = isDark ? ChicaneColors.slate : ChicaneColors.cardLight;
    final border = isDark ? ChicaneColors.hairlineDark : ChicaneColors.hairlineLight;
    final ink = isDark ? ChicaneColors.bone : ChicaneColors.carbon;
    final muted = isDark ? ChicaneColors.mutedDark : ChicaneColors.mutedLight;
    final ride = widget.ride;

    final LatLng? initialCenter = _points.isNotEmpty
        ? LatLng(_points.first.lat, _points.first.lon)
        : (ride.hazards.isNotEmpty
            ? LatLng(ride.hazards.first.lat, ride.hazards.first.lon)
            : null);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: ink,
        elevation: 0,
        title: Text(
          'RIDE SUMMARY',
          style: TextStyle(
            color: ink,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Share GPX',
            onPressed: _points.isEmpty ? null : _shareGpx,
            icon: Icon(Icons.ios_share_outlined, color: ink),
          ),
          IconButton(
            tooltip: 'Delete ride',
            onPressed: _confirmDelete,
            icon: Icon(Icons.delete_outline, color: muted),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
            child: Container(
              height: 250,
              decoration: BoxDecoration(
                color: surface,
                border: Border.all(color: border),
                borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
              ),
              child: _loading
                  ? Center(child: CircularProgressIndicator(color: ink, strokeWidth: 2))
                  : (initialCenter == null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'No GPS route recorded on this ride.\nEnsure GPS lock before starting.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: muted, fontSize: 12.5, height: 1.5),
                            ),
                          ),
                        )
                      : MapLibreMap(
                          styleString: isDark ? _darkStyleAsset : _dayStyleAsset,
                          initialCameraPosition: CameraPosition(target: initialCenter, zoom: 14.5),
                          androidView: const AndroidMapView(
                            surface: AndroidMapSurface.textureView,
                          ),
                          trackCameraPosition: false,
                          compassEnabled: false,
                          attributionEnabled: false,
                          onMapCreated: (c) {
                            _controller = c;
                            _tryDrawOverlay();
                          },
                          onStyleLoadedCallback: () {
                            _styleReady = true;
                            _tryDrawOverlay();
                          },
                        )),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
              border: Border.all(color: border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    _MetricBox(label: 'DISTANCE', value: '${ride.distanceKm.toStringAsFixed(2)} km', ink: ink, muted: muted),
                    _MetricBox(label: 'DURATION', value: formatDurationShort(ride.elapsedS), ink: ink, muted: muted),
                    _MetricBox(label: 'CLIMB', value: '${ride.elevationGainM.round()} m', ink: ink, muted: muted),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _MetricBox(label: 'AVG SPEED', value: '${ride.avgSpeedKmh.round()} km/h', ink: ink, muted: muted),
                    _MetricBox(label: 'MAX SPEED', value: '${ride.maxSpeedKmh.round()} km/h', ink: ink, muted: muted),
                    _MetricBox(label: 'CORNERS', value: '${ride.cornerCount}', ink: ink, muted: muted),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _MetricBox(label: 'PEAK LEFT', value: '${ride.peakLeftDeg.toStringAsFixed(1)} deg', ink: ink, muted: muted),
                    _MetricBox(label: 'PEAK RIGHT', value: '${ride.peakRightDeg.toStringAsFixed(1)} deg', ink: ink, muted: muted),
                    _MetricBox(
                      label: 'TRK SIZE',
                      value: '${(ride.encodedBytes / 1024).toStringAsFixed(1)} KB (${ride.compressionRatio.toStringAsFixed(1)}x)',
                      ink: ink,
                      muted: muted,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_points.length >= 2) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ELEVATION & LEAN PROFILE',
                    style: ChicaneTheme.monoReadout(
                      color: muted,
                      size: 10,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 120,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _ElevationLeanPainter(
                        points: _points,
                        lineColor: ink,
                        leanColor: ChicaneColors.vermilion,
                        gridColor: border,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (ride.topCorners.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TOP CORNERS',
                    style: ChicaneTheme.monoReadout(
                      color: muted,
                      size: 10,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < ride.topCorners.length; i++) ...[
                    if (i > 0) Divider(color: border, height: 14),
                    Row(
                      children: [
                        Text(
                          '#${i + 1} ${ride.topCorners[i].isRight ? 'RIGHT' : 'LEFT'}',
                          style: ChicaneTheme.monoReadout(color: ink, size: 11.5),
                        ),
                        const Spacer(),
                        Text(
                          '${ride.topCorners[i].peakLeanDeg.toStringAsFixed(1)} deg',
                          style: ChicaneTheme.monoReadout(color: ink, size: 12, weight: FontWeight.w700),
                        ),
                        const SizedBox(width: 14),
                        Text(
                          '${ride.topCorners[i].speedKmh.round()} km/h',
                          style: ChicaneTheme.monoReadout(color: muted, size: 11.5, weight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (ride.hazards.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'HAZARD MARKS (QUEUED FOR SYNC)',
                    style: ChicaneTheme.monoReadout(
                      color: muted,
                      size: 10,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < ride.hazards.length; i++) ...[
                    if (i > 0) Divider(color: border, height: 12),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: ChicaneColors.vermilion,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          ride.hazards[i].kind.toUpperCase(),
                          style: ChicaneTheme.monoReadout(color: ink, size: 11.5),
                        ),
                        const Spacer(),
                        Text(
                          '${ride.hazards[i].lat.toStringAsFixed(4)}, ${ride.hazards[i].lon.toStringAsFixed(4)}',
                          style: ChicaneTheme.monoReadout(color: muted, size: 10.5, weight: FontWeight.w400),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricBox extends StatelessWidget {
  const _MetricBox({
    required this.label,
    required this.value,
    required this.ink,
    required this.muted,
  });

  final String label;
  final String value;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: ChicaneTheme.monoReadout(
              color: muted,
              size: 9.5,
              weight: FontWeight.w600,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: ChicaneTheme.monoReadout(
              color: ink,
              size: 13.5,
              weight: FontWeight.w700,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _ElevationLeanPainter extends CustomPainter {
  _ElevationLeanPainter({
    required this.points,
    required this.lineColor,
    required this.leanColor,
    required this.gridColor,
  });

  final List<DecodedTrackPoint> points;
  final Color lineColor;
  final Color leanColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    canvas.drawLine(Offset(0, size.height * 0.5), Offset(size.width, size.height * 0.5), gridPaint);
    canvas.drawLine(Offset(0, size.height - 1), Offset(size.width, size.height - 1), gridPaint);

    var minAlt = points.first.altM;
    var maxAlt = points.first.altM;
    var maxLean = 10.0;
    for (final p in points) {
      minAlt = math.min(minAlt, p.altM);
      maxAlt = math.max(maxAlt, p.altM);
      maxLean = math.max(maxLean, p.leanDeg.abs());
    }
    final altSpan = math.max(maxAlt - minAlt, 5.0);

    final altPath = Path();
    final leanPath = Path();
    for (var i = 0; i < points.length; i++) {
      final x = (i / (points.length - 1)) * size.width;
      final altY = size.height - ((points[i].altM - minAlt) / altSpan) * (size.height * 0.82) - 4;
      final leanY = size.height * 0.5 - (points[i].leanDeg / maxLean) * (size.height * 0.40);
      if (i == 0) {
        altPath.moveTo(x, altY);
        leanPath.moveTo(x, leanY);
      } else {
        altPath.lineTo(x, altY);
        leanPath.lineTo(x, leanY);
      }
    }

    canvas.drawPath(
      leanPath,
      Paint()
        ..color = leanColor.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawPath(
      altPath,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _ElevationLeanPainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.lineColor != lineColor;
  }
}
