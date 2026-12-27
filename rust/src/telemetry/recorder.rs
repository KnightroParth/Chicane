use super::fusion::{ImuSample, LeanFusionEngine};
use super::track::{decode_track, encode_track, TrackPoint};

const EARTH_RADIUS_M: f64 = 6_371_000.0;
const DEG_TO_RAD: f64 = 0.017453292519943295;
const MIN_STEP_M: f64 = 1.5;
const MAX_STEP_M: f64 = 250.0;
const CLIMB_HYSTERESIS_M: f64 = 2.5;
const CORNER_START_DEG: f64 = 10.0;
const CORNER_END_DEG: f64 = 5.0;

#[derive(Debug, Clone)]
pub struct RideLiveStats {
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
pub struct CornerEntry {
    pub lat: f64,
    pub lon: f64,
    pub offset_s: f64,
    pub peak_lean_deg: f64,
    pub speed_kmh: f64,
    /// True when leaning right (positive), false when leaning left (negative).
    pub is_right: bool,
}

#[derive(Debug, Clone)]
pub struct FinishedRide {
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
    pub top_corners: Vec<CornerEntry>,
}

struct CornerBuilder {
    active: bool,
    peak_abs_deg: f64,
    signed_deg: f64,
    speed_kmh: f64,
    lat: f64,
    lon: f64,
    offset_s: f64,
}

impl CornerBuilder {
    fn new() -> Self {
        Self {
            active: false,
            peak_abs_deg: 0.0,
            signed_deg: 0.0,
            speed_kmh: 0.0,
            lat: 0.0,
            lon: 0.0,
            offset_s: 0.0,
        }
    }
}

pub struct ActiveRide {
    start_epoch_ms: u64,
    last_gps_ms: Option<u64>,
    last_lat: Option<f64>,
    last_lon: Option<f64>,
    last_alt_ref_m: Option<f64>,
    distance_m: f64,
    moving_s: f64,
    max_speed_kmh: f64,
    elevation_gain_m: f64,
    window_peak_lean_deg: f64,
    fusion: LeanFusionEngine,
    points: Vec<TrackPoint>,
    corner_builder: CornerBuilder,
    corners: Vec<CornerEntry>,
}

impl ActiveRide {
    pub fn new(start_epoch_ms: u64) -> Self {
        Self {
            start_epoch_ms,
            last_gps_ms: None,
            last_lat: None,
            last_lon: None,
            last_alt_ref_m: None,
            distance_m: 0.0,
            moving_s: 0.0,
            max_speed_kmh: 0.0,
            elevation_gain_m: 0.0,
            window_peak_lean_deg: 0.0,
            fusion: LeanFusionEngine::new(),
            points: Vec::with_capacity(600),
            corner_builder: CornerBuilder::new(),
            corners: Vec::new(),
        }
    }

    pub fn calibrate_upright(&mut self, ax: f64, ay: f64, az: f64) -> bool {
        self.fusion.calibrate_upright([ax, ay, az])
    }

    pub fn feed_imu(&mut self, dt_s: f64, gx: f64, gy: f64, gz: f64, ax: f64, ay: f64, az: f64) -> f64 {
        let out = self.fusion.update_imu(ImuSample {
            dt_s,
            gyro_rad_s: [gx, gy, gz],
            accel_mps2: [ax, ay, az],
        });
        if out.lean_deg.abs() > self.window_peak_lean_deg.abs() {
            self.window_peak_lean_deg = out.lean_deg;
        }
        out.lean_deg
    }

    pub fn feed_gps(
        &mut self,
        t_ms: u64,
        lat: f64,
        lon: f64,
        alt_m: f64,
        speed_mps: f64,
        accuracy_m: f64,
    ) -> RideLiveStats {
        let dt_s = self
            .last_gps_ms
            .map(|prev| t_ms.saturating_sub(prev) as f64 / 1000.0)
            .unwrap_or(1.0)
            .clamp(0.05, 30.0);

        let accuracy_mps = if accuracy_m.is_finite() && accuracy_m > 0.0 {
            Some((accuracy_m / 6.0).clamp(0.25, 4.0))
        } else {
            None
        };

        // Ignore coarse cell-tower fixes (> 35 m) for distance, climb, and corners
        // to avoid indoor drift. Still accept the very first real fix when points is empty
        // so short rides never save without a starting coordinate.
        let fix_usable = !accuracy_m.is_finite() || accuracy_m <= 0.0 || accuracy_m <= 35.0;
        let accept_anchor = !fix_usable && self.points.is_empty() && lat.is_finite() && lon.is_finite();

        if fix_usable {
            self.fusion.update_gps_speed(speed_mps, dt_s, accuracy_mps);
        }

        let live_out = self.fusion.update_imu(ImuSample {
            dt_s: 0.0,
            gyro_rad_s: [0.0, 0.0, 0.0],
            accel_mps2: [0.0, 0.0, 9.80665],
        });

        let speed_kmh = if live_out.speed_kmh < 2.0 {
            0.0
        } else {
            live_out.speed_kmh
        };

        if fix_usable {
            if let (Some(prev_lat), Some(prev_lon)) = (self.last_lat, self.last_lon) {
                let step = haversine_m(prev_lat, prev_lon, lat, lon);
                if step >= MIN_STEP_M && step <= MAX_STEP_M {
                    self.distance_m += step;
                }
            }
            if speed_kmh >= 3.0 && dt_s <= 5.0 {
                self.moving_s += dt_s;
            }
            if speed_kmh > self.max_speed_kmh {
                self.max_speed_kmh = speed_kmh;
            }

            if alt_m.is_finite() {
                match self.last_alt_ref_m {
                    None => self.last_alt_ref_m = Some(alt_m),
                    Some(prev_alt) => {
                        let diff = alt_m - prev_alt;
                        if diff >= CLIMB_HYSTERESIS_M {
                            self.elevation_gain_m += diff;
                            self.last_alt_ref_m = Some(alt_m);
                        } else if diff <= -CLIMB_HYSTERESIS_M {
                            self.last_alt_ref_m = Some(alt_m);
                        }
                    }
                }
            }

            self.last_lat = Some(lat);
            self.last_lon = Some(lon);
            self.last_gps_ms = Some(t_ms);

            let lean_for_sample = self.window_peak_lean_deg;
            self.window_peak_lean_deg = 0.0;

            self.update_corners(t_ms, lat, lon, speed_kmh, lean_for_sample);

            self.points.push(TrackPoint {
                t_ms,
                lat_e6: (lat * 1_000_000.0).round() as i32,
                lon_e6: (lon * 1_000_000.0).round() as i32,
                alt_cm: (alt_m * 100.0).round() as i32,
                speed_d_kmh: (speed_kmh * 10.0).round() as i32,
                lean_d_deg: (lean_for_sample * 10.0).round() as i32,
            });
        } else if accept_anchor {
            self.points.push(TrackPoint {
                t_ms,
                lat_e6: (lat * 1_000_000.0).round() as i32,
                lon_e6: (lon * 1_000_000.0).round() as i32,
                alt_cm: if alt_m.is_finite() { (alt_m * 100.0).round() as i32 } else { 0 },
                speed_d_kmh: 0,
                lean_d_deg: 0,
            });
        }

        self.live_stats(t_ms, speed_kmh, live_out.lean_deg, live_out.peak_left_deg, live_out.peak_right_deg)
    }

    fn update_corners(&mut self, t_ms: u64, lat: f64, lon: f64, speed_kmh: f64, lean_deg: f64) {
        let abs_lean = lean_deg.abs();
        let offset_s = t_ms.saturating_sub(self.start_epoch_ms) as f64 / 1000.0;

        if speed_kmh < 15.0 {
            self.commit_corner_if_active();
            return;
        }

        if !self.corner_builder.active {
            if abs_lean >= CORNER_START_DEG {
                self.corner_builder.active = true;
                self.corner_builder.peak_abs_deg = abs_lean;
                self.corner_builder.signed_deg = lean_deg;
                self.corner_builder.speed_kmh = speed_kmh;
                self.corner_builder.lat = lat;
                self.corner_builder.lon = lon;
                self.corner_builder.offset_s = offset_s;
            }
            return;
        }

        // Handle rapid S-curve direction flip cleanly as two corners.
        let same_side = (lean_deg >= 0.0) == (self.corner_builder.signed_deg >= 0.0);
        if abs_lean <= CORNER_END_DEG {
            self.commit_corner_if_active();
        } else if !same_side && abs_lean >= CORNER_START_DEG {
            self.commit_corner_if_active();
            self.corner_builder.active = true;
            self.corner_builder.peak_abs_deg = abs_lean;
            self.corner_builder.signed_deg = lean_deg;
            self.corner_builder.speed_kmh = speed_kmh;
            self.corner_builder.lat = lat;
            self.corner_builder.lon = lon;
            self.corner_builder.offset_s = offset_s;
        } else if abs_lean > self.corner_builder.peak_abs_deg {
            self.corner_builder.peak_abs_deg = abs_lean;
            self.corner_builder.signed_deg = lean_deg;
            self.corner_builder.speed_kmh = speed_kmh;
            self.corner_builder.lat = lat;
            self.corner_builder.lon = lon;
            self.corner_builder.offset_s = offset_s;
        }
    }

    fn commit_corner_if_active(&mut self) {
        if !self.corner_builder.active {
            return;
        }
        self.corners.push(CornerEntry {
            lat: self.corner_builder.lat,
            lon: self.corner_builder.lon,
            offset_s: self.corner_builder.offset_s,
            peak_lean_deg: self.corner_builder.peak_abs_deg,
            speed_kmh: self.corner_builder.speed_kmh,
            is_right: self.corner_builder.signed_deg >= 0.0,
        });
        self.corner_builder = CornerBuilder::new();
    }

    fn live_stats(
        &self,
        now_ms: u64,
        speed_kmh: f64,
        lean_deg: f64,
        peak_left_deg: f64,
        peak_right_deg: f64,
    ) -> RideLiveStats {
        let elapsed_s = now_ms.saturating_sub(self.start_epoch_ms) as f64 / 1000.0;
        let distance_km = self.distance_m / 1000.0;
        let avg_speed_kmh = if self.moving_s > 1.0 {
            distance_km / (self.moving_s / 3600.0)
        } else {
            0.0
        };
        RideLiveStats {
            active: true,
            elapsed_s,
            moving_s: self.moving_s,
            distance_km,
            speed_kmh,
            avg_speed_kmh,
            max_speed_kmh: self.max_speed_kmh,
            elevation_gain_m: self.elevation_gain_m,
            lean_deg,
            peak_left_deg,
            peak_right_deg,
            corner_count: self.corners.len() as u32 + u32::from(self.corner_builder.active),
            point_count: self.points.len() as u32,
        }
    }

    pub fn finish(mut self, end_epoch_ms: u64) -> FinishedRide {
        self.commit_corner_if_active();

        let trk_bytes = encode_track(&self.points);
        let raw_bytes = (self.points.len() * TrackPoint::RAW_BYTES) as u32;
        let encoded_bytes = trk_bytes.len() as u32;

        let live_out = self.fusion.update_imu(ImuSample {
            dt_s: 0.0,
            gyro_rad_s: [0.0, 0.0, 0.0],
            accel_mps2: [0.0, 0.0, 9.80665],
        });

        let elapsed_s = end_epoch_ms.saturating_sub(self.start_epoch_ms) as f64 / 1000.0;
        let distance_km = self.distance_m / 1000.0;
        let avg_speed_kmh = if self.moving_s > 1.0 {
            distance_km / (self.moving_s / 3600.0)
        } else {
            0.0
        };

        let mut top_corners = self.corners.clone();
        top_corners.sort_by(|a, b| b.peak_lean_deg.total_cmp(&a.peak_lean_deg));
        top_corners.truncate(5);

        FinishedRide {
            start_epoch_ms: self.start_epoch_ms,
            end_epoch_ms,
            elapsed_s,
            moving_s: self.moving_s,
            distance_km,
            avg_speed_kmh,
            max_speed_kmh: self.max_speed_kmh,
            elevation_gain_m: self.elevation_gain_m,
            peak_left_deg: live_out.peak_left_deg,
            peak_right_deg: live_out.peak_right_deg,
            corner_count: self.corners.len() as u32,
            point_count: self.points.len() as u32,
            raw_bytes,
            encoded_bytes,
            trk_bytes,
            top_corners,
        }
    }
}

pub fn decode_points(bytes: &[u8]) -> Result<Vec<TrackPoint>, &'static str> {
    decode_track(bytes)
}

fn haversine_m(lat1: f64, lon1: f64, lat2: f64, lon2: f64) -> f64 {
    let d_lat = (lat2 - lat1) * DEG_TO_RAD;
    let d_lon = (lon2 - lon1) * DEG_TO_RAD;
    let a = (d_lat * 0.5).sin().powi(2)
        + (lat1 * DEG_TO_RAD).cos() * (lat2 * DEG_TO_RAD).cos() * (d_lon * 0.5).sin().powi(2);
    let c = 2.0 * a.sqrt().atan2((1.0 - a).max(0.0).sqrt());
    EARTH_RADIUS_M * c
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn records_distance_climb_corners_and_round_trips_trk() {
        let mut ride = ActiveRide::new(1_735_000_000_000);
        assert!(ride.calibrate_upright(0.0, 0.0, 9.80665));

        for i in 0..30 {
            let t_ms = 1_735_000_000_000 + i * 1000;
            let lat = 18.4455 + (i as f64) * 0.00014;
            let lon = 73.4282 + (i as f64) * 0.00004;
            let alt = 620.0 + (i as f64) * 0.8;

            // Inject a clean right-hand sweep between seconds 10..18.
            let yaw = if (10..=18).contains(&i) { -0.32 } else { 0.0 };
            for _ in 0..10 {
                ride.feed_imu(0.1, 0.0, 0.0, yaw, 0.0, 0.0, 9.80665);
            }
            ride.feed_gps(t_ms, lat, lon, alt, 14.0, 5.0);
        }

        let finished = ride.finish(1_735_000_030_000);
        assert_eq!(finished.point_count, 30);
        assert!(finished.distance_km > 0.35 && finished.distance_km < 0.7);
        assert!(finished.elevation_gain_m > 18.0);
        assert!(finished.peak_right_deg > 10.0);
        assert!(finished.corner_count >= 1);
        assert!(!finished.top_corners.is_empty());
        assert!(finished.encoded_bytes < finished.raw_bytes);

        let decoded = decode_points(&finished.trk_bytes).expect("decode ok");
        assert_eq!(decoded.len(), 30);
    }

    #[test]
    fn rejects_coarse_gps_fixes() {
        let mut ride = ActiveRide::new(1_000);
        let stats = ride.feed_gps(2_000, 18.5, 73.5, 600.0, 15.0, 80.0);
        // First coarse fix is kept only as a real start anchor with zero speed/distance.
        assert_eq!(stats.point_count, 1);
        assert_eq!(stats.distance_km, 0.0);
        assert_eq!(stats.speed_kmh, 0.0);
        // Subsequent coarse fixes are ignored.
        let stats2 = ride.feed_gps(3_000, 18.6, 73.6, 650.0, 20.0, 80.0);
        assert_eq!(stats2.point_count, 1);
        assert_eq!(stats2.distance_km, 0.0);
    }
}
