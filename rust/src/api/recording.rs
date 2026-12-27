use std::sync::{Mutex, OnceLock};

use crate::telemetry::recorder::{decode_points, ActiveRide};

static RECORDER: OnceLock<Mutex<Option<ActiveRide>>> = OnceLock::new();

fn recorder_lock() -> &'static Mutex<Option<ActiveRide>> {
    RECORDER.get_or_init(|| Mutex::new(None))
}

#[derive(Debug, Clone)]
pub struct RideHudSnapshot {
    pub active: bool,
    pub elapsed_s: f64,
    pub moving_s: f64,
    pub distance_km: f64,
    pub speed_kmh: f64,
    pub avg_speed_kmh: f64,
    pub max_speed_kmh: f64,
    pub elevation_gain_m: f64,
    pub lean_deg: f64,
    pub peak_left_deg: f64,
    pub peak_right_deg: f64,
    pub corner_count: u32,
    pub point_count: u32,
}

#[derive(Debug, Clone)]
pub struct RideCornerDto {
    pub lat: f64,
    pub lon: f64,
    pub offset_s: f64,
    pub peak_lean_deg: f64,
    pub speed_kmh: f64,
    pub is_right: bool,
}

#[derive(Debug, Clone)]
pub struct RideFinishPayload {
    pub start_epoch_ms: u64,
    pub end_epoch_ms: u64,
    pub elapsed_s: f64,
    pub moving_s: f64,
    pub distance_km: f64,
    pub avg_speed_kmh: f64,
    pub max_speed_kmh: f64,
    pub elevation_gain_m: f64,
    pub peak_left_deg: f64,
    pub peak_right_deg: f64,
    pub corner_count: u32,
    pub point_count: u32,
    pub raw_bytes: u32,
    pub encoded_bytes: u32,
    pub trk_bytes: Vec<u8>,
    pub top_corners: Vec<RideCornerDto>,
}

#[derive(Debug, Clone)]
pub struct DecodedTrackPoint {
    pub t_ms: u64,
    pub lat: f64,
    pub lon: f64,
    pub alt_m: f64,
    pub speed_kmh: f64,
    pub lean_deg: f64,
}

pub fn start_ride_recording(start_epoch_ms: u64) -> bool {
    let mut guard = recorder_lock().lock().unwrap_or_else(|e| e.into_inner());
    *guard = Some(ActiveRide::new(start_epoch_ms));
    true
}

pub fn calibrate_active_ride(ax: f64, ay: f64, az: f64) -> bool {
    let mut guard = recorder_lock().lock().unwrap_or_else(|e| e.into_inner());
    match guard.as_mut() {
        Some(ride) => ride.calibrate_upright(ax, ay, az),
        None => false,
    }
}

pub fn feed_ride_imu(dt_s: f64, gx: f64, gy: f64, gz: f64, ax: f64, ay: f64, az: f64) -> f64 {
    let mut guard = recorder_lock().lock().unwrap_or_else(|e| e.into_inner());
    match guard.as_mut() {
        Some(ride) => ride.feed_imu(dt_s, gx, gy, gz, ax, ay, az),
        None => 0.0,
    }
}

pub fn feed_ride_gps(
    t_ms: u64,
    lat: f64,
    lon: f64,
    alt_m: f64,
    speed_mps: f64,
    accuracy_m: f64,
) -> RideHudSnapshot {
    let mut guard = recorder_lock().lock().unwrap_or_else(|e| e.into_inner());
    match guard.as_mut() {
        Some(ride) => {
            let s = ride.feed_gps(t_ms, lat, lon, alt_m, speed_mps, accuracy_m);
            RideHudSnapshot {
                active: s.active,
                elapsed_s: s.elapsed_s,
                moving_s: s.moving_s,
                distance_km: s.distance_km,
                speed_kmh: s.speed_kmh,
                avg_speed_kmh: s.avg_speed_kmh,
                max_speed_kmh: s.max_speed_kmh,
                elevation_gain_m: s.elevation_gain_m,
                lean_deg: s.lean_deg,
                peak_left_deg: s.peak_left_deg,
                peak_right_deg: s.peak_right_deg,
                corner_count: s.corner_count,
                point_count: s.point_count,
            }
        }
        None => RideHudSnapshot {
            active: false,
            elapsed_s: 0.0,
            moving_s: 0.0,
            distance_km: 0.0,
            speed_kmh: 0.0,
            avg_speed_kmh: 0.0,
            max_speed_kmh: 0.0,
            elevation_gain_m: 0.0,
            lean_deg: 0.0,
            peak_left_deg: 0.0,
            peak_right_deg: 0.0,
            corner_count: 0,
            point_count: 0,
        },
    }
}

pub fn finish_ride_recording(end_epoch_ms: u64) -> Option<RideFinishPayload> {
    let mut guard = recorder_lock().lock().unwrap_or_else(|e| e.into_inner());
    let ride = guard.take()?;
    let f = ride.finish(end_epoch_ms);
    Some(RideFinishPayload {
        start_epoch_ms: f.start_epoch_ms,
        end_epoch_ms: f.end_epoch_ms,
        elapsed_s: f.elapsed_s,
        moving_s: f.moving_s,
        distance_km: f.distance_km,
        avg_speed_kmh: f.avg_speed_kmh,
        max_speed_kmh: f.max_speed_kmh,
        elevation_gain_m: f.elevation_gain_m,
        peak_left_deg: f.peak_left_deg,
        peak_right_deg: f.peak_right_deg,
        corner_count: f.corner_count,
        point_count: f.point_count,
        raw_bytes: f.raw_bytes,
        encoded_bytes: f.encoded_bytes,
        trk_bytes: f.trk_bytes,
        top_corners: f
            .top_corners
            .into_iter()
            .map(|c| RideCornerDto {
                lat: c.lat,
                lon: c.lon,
                offset_s: c.offset_s,
                peak_lean_deg: c.peak_lean_deg,
                speed_kmh: c.speed_kmh,
                is_right: c.is_right,
            })
            .collect(),
    })
}

pub fn cancel_ride_recording() {
    let mut guard = recorder_lock().lock().unwrap_or_else(|e| e.into_inner());
    *guard = None;
}

pub fn decode_trk_points(bytes: Vec<u8>) -> Vec<DecodedTrackPoint> {
    match decode_points(&bytes) {
        Ok(pts) => pts
            .into_iter()
            .map(|p| DecodedTrackPoint {
                t_ms: p.t_ms,
                lat: p.lat_e6 as f64 / 1_000_000.0,
                lon: p.lon_e6 as f64 / 1_000_000.0,
                alt_m: p.alt_cm as f64 / 100.0,
                speed_kmh: p.speed_d_kmh as f64 / 10.0,
                lean_deg: p.lean_d_deg as f64 / 10.0,
            })
            .collect(),
        Err(_) => Vec::new(),
    }
}
