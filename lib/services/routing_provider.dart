import 'dart:convert';
import 'dart:io';

import 'package:maplibre_gl/maplibre_gl.dart';

import '../src/rust/api/routing.dart';
import 'app_logger.dart';

enum RoutingMode { fast, balanced, curvy }

class RoutingOptions {
  const RoutingOptions({
    this.mode = RoutingMode.curvy,
    this.avoidTolls = true,
    this.allowUnpaved = false,
  });

  final RoutingMode mode;
  final bool avoidTolls;
  final bool allowUnpaved;

  RoutingOptions copyWith({
    RoutingMode? mode,
    bool? avoidTolls,
    bool? allowUnpaved,
  }) {
    return RoutingOptions(
      mode: mode ?? this.mode,
      avoidTolls: avoidTolls ?? this.avoidTolls,
      allowUnpaved: allowUnpaved ?? this.allowUnpaved,
    );
  }
}

class PlannedRoute {
  const PlannedRoute({
    required this.distanceKm,
    required this.durationS,
    required this.flowScore,
    required this.cornerCount,
    required this.hairpinCount,
    required this.twistDegPerKm,
    required this.straightFraction,
    required this.points,
  });

  final double distanceKm;
  final double durationS;
  final int flowScore;
  final int cornerCount;
  final int hairpinCount;
  final double twistDegPerKm;
  final double straightFraction;
  final List<LatLng> points;

  String toGpx({String name = 'Chicane Planned Route'}) {
    final b = StringBuffer();
    b.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    b.writeln('<gpx version="1.1" creator="Chicane" xmlns="http://www.topografix.com/GPX/1/1">');
    b.writeln('  <trk>');
    b.writeln('    <name>$name</name>');
    b.writeln('    <trkseg>');
    for (final p in points) {
      b.writeln(
        '      <trkpt lat="${p.latitude.toStringAsFixed(6)}" lon="${p.longitude.toStringAsFixed(6)}" />',
      );
    }
    b.writeln('    </trkseg>');
    b.writeln('  </trk>');
    b.writeln('</gpx>');
    return b.toString();
  }
}

abstract class RoutingProvider {
  Future<List<PlannedRoute>> computeRoutes({
    required LatLng origin,
    required LatLng destination,
    required RoutingOptions options,
  });
}

/// Development Valhalla provider using FOSSGIS public instance (fair-use, requires X-Client-Id).
/// Self-hosted Docker Valhalla can replace [baseUrl] with zero client code changes.
class ValhallaRoutingProvider implements RoutingProvider {
  ValhallaRoutingProvider({
    this.baseUrl = 'https://valhalla1.openstreetmap.de/route',
    this.clientId = 'chicane-dev',
  });

  final String baseUrl;
  final String clientId;

  @override
  Future<List<PlannedRoute>> computeRoutes({
    required LatLng origin,
    required LatLng destination,
    required RoutingOptions options,
  }) async {
    final sw = Stopwatch()..start();
    final costing = _buildMotorcycleCosting(options);

    final body = jsonEncode({
      'locations': [
        {'lat': origin.latitude, 'lon': origin.longitude, 'type': 'break'},
        {'lat': destination.latitude, 'lon': destination.longitude, 'type': 'break'},
      ],
      'costing': 'motorcycle',
      'costing_options': {
        'motorcycle': costing,
      },
      'shape_format': 'polyline6',
      'units': 'kilometers',
      'alternates': options.mode == RoutingMode.curvy ? 2 : 1,
    });

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.postUrl(Uri.parse(baseUrl));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers.set('X-Client-Id', clientId);
      req.write(body);

      final res = await req.close().timeout(const Duration(seconds: 18));
      final raw = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        String detail = 'HTTP ${res.statusCode}';
        try {
          final errJson = jsonDecode(raw) as Map<String, dynamic>;
          final msg = errJson['error'] ?? errJson['status'];
          if (msg != null) detail = '$msg';
        } catch (_) {}
        throw HttpException('Routing failed: $detail');
      }

      final json = jsonDecode(raw) as Map<String, dynamic>;
      final candidates = <_RawValhallaTrip>[];

      void extractTrip(Map<String, dynamic>? trip) {
        if (trip == null) return;
        final legs = trip['legs'] as List<dynamic>? ?? const [];
        if (legs.isEmpty) return;
        final leg = legs.first as Map<String, dynamic>;
        final shape = leg['shape'] as String?;
        final summary = trip['summary'] as Map<String, dynamic>? ??
            leg['summary'] as Map<String, dynamic>? ??
            const {};
        if (shape == null || shape.isEmpty) return;
        candidates.add(
          _RawValhallaTrip(
            polyline6: shape,
            lengthKm: (summary['length'] as num?)?.toDouble() ?? 0.0,
            durationS: (summary['time'] as num?)?.toDouble() ?? 0.0,
          ),
        );
      }

      extractTrip(json['trip'] as Map<String, dynamic>?);
      final alts = json['alternates'] as List<dynamic>? ?? const [];
      for (final alt in alts) {
        if (alt is Map<String, dynamic>) {
          extractTrip(alt['trip'] as Map<String, dynamic>?);
        }
      }

      if (candidates.isEmpty) {
        throw const FormatException('No route returned by Valhalla.');
      }

      // Score and sort alternates in Rust so polyline6 decoding and heading math stay fast.
      final scored = await rankValhallaRoutes(
        polylines6: candidates.map((c) => c.polyline6).toList(),
      );

      final ranked = scored.map((s) {
        final rawTrip = candidates[s.sourceIndex.toInt()];
        return PlannedRoute(
          distanceKm: rawTrip.lengthKm > 0 ? rawTrip.lengthKm : s.distanceKm,
          durationS: rawTrip.durationS,
          flowScore: s.flowScore.toInt(),
          cornerCount: s.cornerCount.toInt(),
          hairpinCount: s.hairpinCount.toInt(),
          twistDegPerKm: s.twistDegPerKm,
          straightFraction: s.straightFraction,
          points: s.points.map((pt) => LatLng(pt.lat, pt.lon)).toList(),
        );
      }).toList();

      // In FAST mode keep fastest route first; in CURVY/BALANCED prioritize Flow Score.
      if (options.mode == RoutingMode.fast) {
        ranked.sort((a, b) => a.durationS.compareTo(b.durationS));
      }

      sw.stop();
      AppLogger.instance.info(
        'route',
        'Valhalla ${options.mode.name}: ${ranked.length} route(s) in ${sw.elapsedMilliseconds} ms '
            '(top flow ${ranked.first.flowScore})',
      );
      return ranked;
    } finally {
      client.close(force: true);
    }
  }

  Map<String, dynamic> _buildMotorcycleCosting(RoutingOptions options) {
    switch (options.mode) {
      case RoutingMode.fast:
        return {
          'use_highways': 1.0,
          'use_tolls': options.avoidTolls ? 0.1 : 0.8,
          'use_trails': options.allowUnpaved ? 0.3 : 0.0,
          'use_living_streets': 0.05,
        };
      case RoutingMode.balanced:
        return {
          'use_highways': 0.35,
          'use_tolls': options.avoidTolls ? 0.05 : 0.4,
          'use_trails': options.allowUnpaved ? 0.5 : 0.0,
          'use_living_streets': 0.1,
        };
      case RoutingMode.curvy:
        return {
          'use_highways': 0.05,
          'use_tolls': options.avoidTolls ? 0.05 : 0.25,
          'use_trails': options.allowUnpaved ? 0.75 : 0.0,
          'use_living_streets': 0.05,
        };
    }
  }
}

class _RawValhallaTrip {
  const _RawValhallaTrip({
    required this.polyline6,
    required this.lengthKm,
    required this.durationS,
  });

  final String polyline6;
  final double lengthKm;
  final double durationS;
}
