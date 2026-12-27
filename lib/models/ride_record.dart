import '../src/rust/api/recording.dart';

class RideHazardMark {
  const RideHazardMark({
    required this.kind,
    required this.lat,
    required this.lon,
    required this.timestampMs,
    this.synced = false,
  });

  final String kind;
  final double lat;
  final double lon;
  final int timestampMs;
  final bool synced;

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'lat': lat,
        'lon': lon,
        'timestampMs': timestampMs,
        'synced': synced,
      };

  factory RideHazardMark.fromJson(Map<String, dynamic> json) {
    return RideHazardMark(
      kind: json['kind'] as String? ?? 'hazard',
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      timestampMs: (json['timestampMs'] as num).toInt(),
      synced: json['synced'] as bool? ?? false,
    );
  }
}

class RideCornerRecord {
  const RideCornerRecord({
    required this.lat,
    required this.lon,
    required this.offsetS,
    required this.peakLeanDeg,
    required this.speedKmh,
    required this.isRight,
  });

  final double lat;
  final double lon;
  final double offsetS;
  final double peakLeanDeg;
  final double speedKmh;
  final bool isRight;

  Map<String, dynamic> toJson() => {
        'lat': lat,
        'lon': lon,
        'offsetS': offsetS,
        'peakLeanDeg': peakLeanDeg,
        'speedKmh': speedKmh,
        'isRight': isRight,
      };

  factory RideCornerRecord.fromJson(Map<String, dynamic> json) {
    return RideCornerRecord(
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      offsetS: (json['offsetS'] as num).toDouble(),
      peakLeanDeg: (json['peakLeanDeg'] as num).toDouble(),
      speedKmh: (json['speedKmh'] as num).toDouble(),
      isRight: json['isRight'] as bool? ?? true,
    );
  }
}

class RideRecord {
  const RideRecord({
    required this.id,
    required this.startEpochMs,
    required this.endEpochMs,
    required this.elapsedS,
    required this.movingS,
    required this.distanceKm,
    required this.avgSpeedKmh,
    required this.maxSpeedKmh,
    required this.elevationGainM,
    required this.peakLeftDeg,
    required this.peakRightDeg,
    required this.cornerCount,
    required this.pointCount,
    required this.rawBytes,
    required this.encodedBytes,
    required this.trkFileName,
    required this.topCorners,
    required this.hazards,
  });

  final String id;
  final int startEpochMs;
  final int endEpochMs;
  final double elapsedS;
  final double movingS;
  final double distanceKm;
  final double avgSpeedKmh;
  final double maxSpeedKmh;
  final double elevationGainM;
  final double peakLeftDeg;
  final double peakRightDeg;
  final int cornerCount;
  final int pointCount;
  final int rawBytes;
  final int encodedBytes;
  final String trkFileName;
  final List<RideCornerRecord> topCorners;
  final List<RideHazardMark> hazards;

  double get compressionRatio =>
      encodedBytes > 0 ? rawBytes / encodedBytes : 1.0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'startEpochMs': startEpochMs,
        'endEpochMs': endEpochMs,
        'elapsedS': elapsedS,
        'movingS': movingS,
        'distanceKm': distanceKm,
        'avgSpeedKmh': avgSpeedKmh,
        'maxSpeedKmh': maxSpeedKmh,
        'elevationGainM': elevationGainM,
        'peakLeftDeg': peakLeftDeg,
        'peakRightDeg': peakRightDeg,
        'cornerCount': cornerCount,
        'pointCount': pointCount,
        'rawBytes': rawBytes,
        'encodedBytes': encodedBytes,
        'trkFileName': trkFileName,
        'topCorners': topCorners.map((c) => c.toJson()).toList(),
        'hazards': hazards.map((h) => h.toJson()).toList(),
      };

  factory RideRecord.fromJson(Map<String, dynamic> json) {
    final cornersRaw = (json['topCorners'] as List<dynamic>? ?? const []);
    final hazardsRaw = (json['hazards'] as List<dynamic>? ?? const []);
    return RideRecord(
      id: json['id'] as String,
      startEpochMs: (json['startEpochMs'] as num).toInt(),
      endEpochMs: (json['endEpochMs'] as num).toInt(),
      elapsedS: (json['elapsedS'] as num).toDouble(),
      movingS: (json['movingS'] as num).toDouble(),
      distanceKm: (json['distanceKm'] as num).toDouble(),
      avgSpeedKmh: (json['avgSpeedKmh'] as num).toDouble(),
      maxSpeedKmh: (json['maxSpeedKmh'] as num).toDouble(),
      elevationGainM: (json['elevationGainM'] as num).toDouble(),
      peakLeftDeg: (json['peakLeftDeg'] as num).toDouble(),
      peakRightDeg: (json['peakRightDeg'] as num).toDouble(),
      cornerCount: (json['cornerCount'] as num).toInt(),
      pointCount: (json['pointCount'] as num).toInt(),
      rawBytes: (json['rawBytes'] as num).toInt(),
      encodedBytes: (json['encodedBytes'] as num).toInt(),
      trkFileName: json['trkFileName'] as String,
      topCorners: cornersRaw
          .map((e) => RideCornerRecord.fromJson(e as Map<String, dynamic>))
          .toList(),
      hazards: hazardsRaw
          .map((e) => RideHazardMark.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  /// Generates a clean GPX 1.1 document from decoded `.trk` points for sharing.
  String toGpx(List<DecodedTrackPoint> points) {
    final b = StringBuffer();
    final startIso = DateTime.fromMillisecondsSinceEpoch(startEpochMs).toUtc().toIso8601String();
    b.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    b.writeln('<gpx version="1.1" creator="Chicane" xmlns="http://www.topografix.com/GPX/1/1">');
    b.writeln('  <metadata><time>$startIso</time></metadata>');
    b.writeln('  <trk>');
    b.writeln('    <name>Chicane Ride $id</name>');
    b.writeln('    <trkseg>');
    for (final p in points) {
      final ts = DateTime.fromMillisecondsSinceEpoch(p.tMs.toInt()).toUtc().toIso8601String();
      b.writeln(
        '      <trkpt lat="${p.lat.toStringAsFixed(6)}" lon="${p.lon.toStringAsFixed(6)}">'
        '<ele>${p.altM.toStringAsFixed(1)}</ele>'
        '<time>$ts</time>'
        '</trkpt>',
      );
    }
    b.writeln('    </trkseg>');
    b.writeln('  </trk>');
    for (final h in hazards) {
      b.writeln(
        '  <wpt lat="${h.lat.toStringAsFixed(6)}" lon="${h.lon.toStringAsFixed(6)}">'
        '<name>Hazard: ${h.kind}</name>'
        '</wpt>',
      );
    }
    b.writeln('</gpx>');
    return b.toString();
  }
}

String formatDurationShort(double seconds) {
  final total = seconds.round().clamp(0, 86400 * 10);
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) {
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}
