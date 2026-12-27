import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/ride_record.dart';
import '../src/rust/api/recording.dart';
import 'app_logger.dart';

/// Durable local store for completed rides (`.trk` binary files + atomic JSON index).
/// Keeps rides and unsent hazard marks safe on-device until network sync lands in M4.
class RideStore extends ChangeNotifier {
  RideStore._();

  static final RideStore instance = RideStore._();

  final List<RideRecord> _rides = [];
  Directory? _ridesDir;
  bool _initialized = false;

  List<RideRecord> get rides => List.unmodifiable(_rides);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/rides');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _ridesDir = dir;
      await _loadIndex();
    } catch (err, stack) {
      AppLogger.instance.error('store', err, stack);
    }
  }

  File? _indexFile() => _ridesDir == null ? null : File('${_ridesDir!.path}/rides_index.json');

  Future<void> _loadIndex() async {
    final file = _indexFile();
    if (file == null || !await file.exists()) return;
    try {
      final raw = await file.readAsString();
      final list = jsonDecode(raw) as List<dynamic>;
      _rides
        ..clear()
        ..addAll(list.map((e) => RideRecord.fromJson(e as Map<String, dynamic>)));
      _rides.sort((a, b) => b.startEpochMs.compareTo(a.startEpochMs));
      notifyListeners();
    } catch (err, stack) {
      AppLogger.instance.error('store', 'Index read failed: $err', stack);
    }
  }

  Future<void> _persistIndexAtomic() async {
    final dir = _ridesDir;
    final file = _indexFile();
    if (dir == null || file == null) return;
    final tmp = File('${dir.path}/rides_index.json.tmp');
    final encoded = jsonEncode(_rides.map((r) => r.toJson()).toList());
    await tmp.writeAsString(encoded, flush: true);
    await tmp.rename(file.path);
  }

  Future<RideRecord> saveFinishedRide(
    RideFinishPayload payload,
    List<RideHazardMark> hazards,
  ) async {
    await init();
    final id = payload.startEpochMs.toString();
    final trkName = 'ride_$id.trk';

    final dir = _ridesDir;
    if (dir != null) {
      final trkFile = File('${dir.path}/$trkName');
      final tmp = File('${dir.path}/$trkName.tmp');
      await tmp.writeAsBytes(payload.trkBytes, flush: true);
      await tmp.rename(trkFile.path);
    }

    final record = RideRecord(
      id: id,
      startEpochMs: payload.startEpochMs.toInt(),
      endEpochMs: payload.endEpochMs.toInt(),
      elapsedS: payload.elapsedS,
      movingS: payload.movingS,
      distanceKm: payload.distanceKm,
      avgSpeedKmh: payload.avgSpeedKmh,
      maxSpeedKmh: payload.maxSpeedKmh,
      elevationGainM: payload.elevationGainM,
      peakLeftDeg: payload.peakLeftDeg,
      peakRightDeg: payload.peakRightDeg,
      cornerCount: payload.cornerCount,
      pointCount: payload.pointCount,
      rawBytes: payload.rawBytes,
      encodedBytes: payload.encodedBytes,
      trkFileName: trkName,
      topCorners: payload.topCorners
          .map(
            (c) => RideCornerRecord(
              lat: c.lat,
              lon: c.lon,
              offsetS: c.offsetS,
              peakLeanDeg: c.peakLeanDeg,
              speedKmh: c.speedKmh,
              isRight: c.isRight,
            ),
          )
          .toList(),
      hazards: List<RideHazardMark>.from(hazards),
    );

    _rides.insert(0, record);
    await _persistIndexAtomic();
    notifyListeners();
    AppLogger.instance.info(
      'store',
      'Saved ride $id (${record.distanceKm.toStringAsFixed(2)} km, '
          '${(record.encodedBytes / 1024).toStringAsFixed(1)} KB .trk)',
    );
    return record;
  }

  Future<List<DecodedTrackPoint>> loadDecodedPoints(RideRecord ride) async {
    await init();
    final dir = _ridesDir;
    if (dir == null) return const [];
    final file = File('${dir.path}/${ride.trkFileName}');
    if (!await file.exists()) return const [];
    final bytes = await file.readAsBytes();
    return decodeTrkPoints(bytes: bytes);
  }

  Future<void> deleteRide(String id) async {
    await init();
    final idx = _rides.indexWhere((r) => r.id == id);
    if (idx < 0) return;
    final removed = _rides.removeAt(idx);
    final dir = _ridesDir;
    if (dir != null) {
      final file = File('${dir.path}/${removed.trkFileName}');
      if (await file.exists()) {
        await file.delete();
      }
    }
    await _persistIndexAtomic();
    notifyListeners();
    AppLogger.instance.info('store', 'Deleted ride $id');
  }
}
