use super::fusion::{ImuSample, LeanFusionEngine};
use super::track::{encode_track, TrackPoint};

const GRAVITY_MPS2: f64 = 9.80665;
const RAD_TO_DEG: f64 = 57.29577951308232;

#[derive(Debug, Clone)]
pub struct SyntheticValidationSummary {
    pub steady_circle_expected_deg: f64,
    pub steady_circle_measured_deg: f64,
    pub dropout_hold_deg: f64,
    pub straight_bias_residual_deg: f64,
    pub chicane_peak_left_deg: f64,
    pub chicane_peak_right_deg: f64,
    pub trk_compression_ratio: f64,
    pub all_passed: bool,
}

/// Runs all four deterministic physics checks against `LeanFusionEngine`.
pub fn run_validation_suite() -> SyntheticValidationSummary {
    let dt = 0.01; // 100 Hz IMU

    // 1. Steady 60 km/h right-hand circle (radius 45 m).
    let v = 60.0 / 3.6;
    let radius = 45.0;
    let yaw_right = -(v / radius);
    let expected_deg = ((v * v) / (radius * GRAVITY_MPS2)).atan() * RAD_TO_DEG;

    let mut circle_engine = LeanFusionEngine::new();
    circle_engine.calibrate_upright([0.0, 0.0, GRAVITY_MPS2]);

    for step in 0..800 {
        if step % 20 == 0 {
            circle_engine.update_gps_speed(v, 0.2, Some(0.4));
        }
        // Roll ramps cleanly over the first 1.5s into steady right turn.
        let roll_rate = if step < 150 {
            (expected_deg.to_radians()) / 1.5
        } else {
            0.0
        };
        let yaw_now = if step < 150 {
            yaw_right * (step as f64 / 150.0)
        } else {
            yaw_right
        };
        // Coordinated turn accelerometer falsely reads straight down (0 deg bank).
        circle_engine.update_imu(ImuSample {
            dt_s: dt,
            gyro_rad_s: [roll_rate, 0.0, yaw_now],
            accel_mps2: [0.0, 0.0, (GRAVITY_MPS2 * GRAVITY_MPS2 + (v * yaw_now).powi(2)).sqrt()],
        });
    }
    let steady_measured = circle_engine.current_lean_deg();

    // 2. Continue the same corner with a 5-second GPS dropout (no speed updates).
    for _ in 0..500 {
        circle_engine.update_imu(ImuSample {
            dt_s: dt,
            gyro_rad_s: [0.0, 0.0, yaw_right],
            accel_mps2: [0.0, 0.0, 11.5],
        });
    }
    let dropout_hold = circle_engine.current_lean_deg();

    // 3. Straight highway cruise with injected 0.04 rad/s roll gyro bias.
    let mut bias_engine = LeanFusionEngine::new();
    bias_engine.calibrate_upright([0.0, 0.0, GRAVITY_MPS2]);
    let bias = 0.04;
    for step in 0..2000 {
        if step % 25 == 0 {
            bias_engine.update_gps_speed(22.0, 0.25, Some(0.3));
        }
        bias_engine.update_imu(ImuSample {
            dt_s: dt,
            gyro_rad_s: [bias, 0.0, 0.0],
            accel_mps2: [0.0, 0.0, GRAVITY_MPS2],
        });
    }
    let straight_residual = bias_engine.current_lean_deg().abs();

    // 4. S-curve chicane reversal (left 28 deg -> right 28 deg).
    let mut chicane_engine = LeanFusionEngine::new();
    chicane_engine.calibrate_upright([0.0, 0.0, GRAVITY_MPS2]);
    let mut peak_l = 0.0;
    let mut peak_r = 0.0;
    let target_rad = 28.0_f64.to_radians();
    let yaw_mag = (target_rad.tan() * GRAVITY_MPS2) / v;
    for step in 0..600 {
        if step % 20 == 0 {
            chicane_engine.update_gps_speed(v, 0.2, Some(0.3));
        }
        let (roll, yaw) = if step < 100 {
            (-target_rad, yaw_mag * (step as f64 / 100.0))
        } else if step < 250 {
            (0.0, yaw_mag)
        } else if step < 450 {
            (target_rad, yaw_mag * (1.0 - 2.0 * ((step - 250) as f64 / 200.0)))
        } else {
            (0.0, -yaw_mag)
        };
        let out = chicane_engine.update_imu(ImuSample {
            dt_s: dt,
            gyro_rad_s: [roll, 0.0, yaw],
            accel_mps2: [0.0, 0.0, 11.1],
        });
        peak_l = out.peak_left_deg;
        peak_r = out.peak_right_deg;
    }

    // 5. Measure .trk compression ratio over 300 1Hz points.
    let mut pts = Vec::with_capacity(300);
    for i in 0..300 {
        pts.push(TrackPoint {
            t_ms: 1_735_000_000_000 + i * 1000,
            lat_e6: 18_445_500 + (i as i32) * 12,
            lon_e6: 73_428_200 + (i as i32) * 8,
            alt_cm: 62_000 + (i as i32) * 2,
            speed_d_kmh: 600 + ((i % 6) as i32),
            lean_d_deg: ((i as f64 * 0.08).sin() * 280.0) as i32,
        });
    }
    let encoded = encode_track(&pts);
    let ratio = (pts.len() * TrackPoint::RAW_BYTES) as f64 / encoded.len().max(1) as f64;

    let passed = (steady_measured - expected_deg).abs() < 2.0
        && (dropout_hold - expected_deg).abs() < 2.5
        && straight_residual < 2.5
        && peak_l > 22.0
        && peak_r > 22.0
        && ratio > 2.5;

    SyntheticValidationSummary {
        steady_circle_expected_deg: expected_deg,
        steady_circle_measured_deg: steady_measured,
        dropout_hold_deg: dropout_hold,
        straight_bias_residual_deg: straight_residual,
        chicane_peak_left_deg: peak_l,
        chicane_peak_right_deg: peak_r,
        trk_compression_ratio: ratio,
        all_passed: passed,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn synthetic_ride_suite_passes_all_physics_checks() {
        let s = run_validation_suite();
        assert!((s.steady_circle_measured_deg - s.steady_circle_expected_deg).abs() < 2.0,
            "circle mismatch: got {:.2}, expected {:.2}", s.steady_circle_measured_deg, s.steady_circle_expected_deg);
        assert!((s.dropout_hold_deg - s.steady_circle_expected_deg).abs() < 2.5,
            "dropout drift: got {:.2}, expected {:.2}", s.dropout_hold_deg, s.steady_circle_expected_deg);
        assert!(s.straight_bias_residual_deg < 2.5,
            "straight bias did not bleed: {:.2}", s.straight_bias_residual_deg);
        assert!(s.chicane_peak_left_deg > 22.0 && s.chicane_peak_right_deg > 22.0,
            "chicane peaks too low: L={:.1} R={:.1}", s.chicane_peak_left_deg, s.chicane_peak_right_deg);
        assert!(s.trk_compression_ratio > 2.5, "ratio too low: {:.2}x", s.trk_compression_ratio);
        assert!(s.all_passed);
    }
}
