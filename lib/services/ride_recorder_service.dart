import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../models/ride_record.dart';
import '../src/rust/api/recording.dart';
import 'app_logger.dart';
import 'ride_store.dart';

/// Orchestrates active ride recording:
/// - Streams 50 Hz IMU samples from Kotlin EventChannel directly into Rust.
/// - Streams GPS fixes into Rust Kalman + distance + corner tracker.
/// - Publishes granular ValueNotifiers so live HUD never rebuilds the map.
class RideRecorderService {
  RideRecorderService._();

  static final RideRecorderService instance = RideRecorderService._();
  static const EventChannel _imuChannel = EventChannel('dev.chicane.chicane/imu');

  final ValueNotifier<bool> isRecording = ValueNotifier<bool>(false);
  final ValueNotifier<double> elapsedS = ValueNotifier<double>(0.0);
  final ValueNotifier<double> distanceKm = ValueNotifier<double>(0.0);
  final ValueNotifier<int> leanDeg = ValueNotifier<int>(0);
  final ValueNotifier<int> peakLeftDeg = ValueNotifier<int>(0);
  final ValueNotifier<int> peakRightDeg = ValueNotifier<int>(0);
  final ValueNotifier<int> hazardCount = ValueNotifier<int>(0);

  StreamSubscription<dynamic>? _imuSub;
  Timer? _clockTimer;
  int _startEpochMs = 0;
  bool _calibrated = false;
  final List<RideHazardMark> _hazards = [];
  Position? _lastPosition;
  double? _lastLat;
  double? _lastLon;

  Future<bool> start() async {
    if (isRecording.value) return true;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _startEpochMs = nowMs;
    _calibrated = false;
    _hazards.clear();

    try {
      await startRideRecording(startEpochMs: BigInt.from(nowMs));
    } catch (err, stack) {
      AppLogger.instance.error('ride', 'Rust start failed: $err', stack);
      return false;
    }

    elapsedS.value = 0.0;
    distanceKm.value = 0.0;
    leanDeg.value = 0;
    peakLeftDeg.value = 0;
    peakRightDeg.value = 0;
    hazardCount.value = 0;
    isRecording.value = true;

    _startImuStream();
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      elapsedS.value = (DateTime.now().millisecondsSinceEpoch - _startEpochMs) / 1000.0;
    });

    // Seed with the latest known real GPS fix immediately so short stationary tests
    // still save a real start point on the replay map.
    final seed = _lastPosition;
    if (seed != null) {
      onGpsPosition(seed);
    }

    AppLogger.instance.info('ride', 'Recording started');
    return true;
  }

  void _startImuStream() {
    _imuSub?.cancel();
    _imuSub = _imuChannel.receiveBroadcastStream().listen(
      (dynamic event) {
        if (!isRecording.value || event is! List<dynamic> || event.length < 7) return;
        final dtS = (event[0] as num).toDouble();
        final gx = (event[1] as num).toDouble();
        final gy = (event[2] as num).toDouble();
        final gz = (event[3] as num).toDouble();
        final ax = (event[4] as num).toDouble();
        final ay = (event[5] as num).toDouble();
        final az = (event[6] as num).toDouble();

        if (!_calibrated) {
          _calibrated = true;
          unawaited(calibrateActiveRide(ax: ax, ay: ay, az: az));
        }

        unawaited(
          feedRideImu(
            dtS: dtS,
            gx: gx,
            gy: gy,
            gz: gz,
            ax: ax,
            ay: ay,
            az: az,
          ).then((deg) {
            final rounded = deg.round();
            if (isRecording.value && leanDeg.value != rounded) {
              leanDeg.value = rounded;
            }
          }),
        );
      },
      onError: (Object err) {
        AppLogger.instance.warn('imu', 'Sensor stream warning: $err');
      },
    );
  }

  void onGpsPosition(Position pos) {
    _lastPosition = pos;
    _lastLat = pos.latitude;
    _lastLon = pos.longitude;
    if (!isRecording.value) return;

    final tMs = pos.timestamp.millisecondsSinceEpoch;
    unawaited(
      feedRideGps(
        tMs: BigInt.from(tMs),
        lat: pos.latitude,
        lon: pos.longitude,
        altM: pos.altitude,
        speedMps: pos.speed.isFinite && pos.speed > 0 ? pos.speed : 0.0,
        accuracyM: pos.accuracy,
      ).then((snap) {
        if (!isRecording.value) return;
        distanceKm.value = snap.distanceKm;
        peakLeftDeg.value = snap.peakLeftDeg.round();
        peakRightDeg.value = snap.peakRightDeg.round();
      }),
    );
  }

  /// Drops a one-tap Road Memory hazard mark queued locally until backend sync (M4).
  bool markHazard(String kind) {
    if (!isRecording.value) return false;
    final lat = _lastLat;
    final lon = _lastLon;
    if (lat == null || lon == null) {
      AppLogger.instance.warn('hazard', 'Ignored $kind mark (no GPS fix yet)');
      return false;
    }
    _hazards.add(
      RideHazardMark(
        kind: kind,
        lat: lat,
        lon: lon,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    hazardCount.value = _hazards.length;
    AppLogger.instance.info('hazard', 'Marked $kind at ${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}');
    return true;
  }

  Future<RideRecord?> stopAndSave() async {
    if (!isRecording.value) return null;
    isRecording.value = false;
    _clockTimer?.cancel();
    _clockTimer = null;
    await _imuSub?.cancel();
    _imuSub = null;

    final endMs = DateTime.now().millisecondsSinceEpoch;
    final payload = await finishRideRecording(endEpochMs: BigInt.from(endMs));
    if (payload == null) return null;

    final record = await RideStore.instance.saveFinishedRide(payload, _hazards);
    _hazards.clear();
    AppLogger.instance.info(
      'ride',
      'Finished ride ${record.id}: ${record.distanceKm.toStringAsFixed(2)} km, '
          '${record.pointCount} pts, ${record.cornerCount} corners',
    );
    return record;
  }

  Future<void> discard() async {
    isRecording.value = false;
    _clockTimer?.cancel();
    _clockTimer = null;
    await _imuSub?.cancel();
    _imuSub = null;
    _hazards.clear();
    await cancelRideRecording();
    AppLogger.instance.info('ride', 'Active ride discarded');
  }

  AndroidSettings buildForegroundLocationSettings({required bool recording}) {
    if (!recording) {
      return AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
      );
    }
    return AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'Chicane recording ride',
        notificationText: 'GPS and lean telemetry active.',
        notificationChannelName: 'Ride Recording',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
  }
}
