use super::kalman::SpeedKalman1D;

const GRAVITY_MPS2: f64 = 9.80665;
const RAD_TO_DEG: f64 = 57.29577951308232;
const DEG_TO_RAD: f64 = 0.017453292519943295;

/// Bike-frame IMU sample after upright mount calibration:
/// x = forward, y = right, z = up.
#[derive(Debug, Clone, Copy)]
pub struct ImuSample {
    pub dt_s: f64,
    pub gyro_rad_s: [f64; 3],
    pub accel_mps2: [f64; 3],
}

#[derive(Debug, Clone, Copy)]
pub struct LeanOutput {
    pub lean_deg: f64,
    pub peak_left_deg: f64,
    pub peak_right_deg: f64,
    pub speed_kmh: f64,
    pub roll_bias_rad_s: f64,
}

/// Fuses 3-axis gyroscope rates with Kalman-smoothed GPS speed using the
/// centripetal lean anchor atan(-v * omega_z / g).
///
/// Accelerometer alone fails in steady coordinated turns because net gravity
/// plus centripetal acceleration aligns with the bike frame and reads ~0 deg.
#[derive(Debug, Clone)]
pub struct LeanFusionEngine {
    lean_rad: f64,
    roll_bias_rad_s: f64,
    yaw_bias_rad_s: f64,
    peak_left_deg: f64,
    peak_right_deg: f64,
    speed_kf: SpeedKalman1D,
    time_since_gps_s: f64,
    mount_gravity_unit: [f64; 3],
    calibrated: bool,
}

impl Default for LeanFusionEngine {
    fn default() -> Self {
        Self::new()
    }
}

impl LeanFusionEngine {
    pub fn new() -> Self {
        Self {
            lean_rad: 0.0,
            roll_bias_rad_s: 0.0,
            yaw_bias_rad_s: 0.0,
            peak_left_deg: 0.0,
            peak_right_deg: 0.0,
            speed_kf: SpeedKalman1D::new(0.45, 1.2),
            time_since_gps_s: 99.0,
            mount_gravity_unit: [0.0, 0.0, 1.0],
            calibrated: false,
        }
    }

    /// Capture upright stationary gravity reading to align future sensor samples.
    pub fn calibrate_upright(&mut self, resting_accel_mps2: [f64; 3]) -> bool {
        let norm = vec3_norm(resting_accel_mps2);
        if !norm.is_finite() || norm < 5.0 || norm > 15.0 {
            return false;
        }
        self.mount_gravity_unit = [
            resting_accel_mps2[0] / norm,
            resting_accel_mps2[1] / norm,
            resting_accel_mps2[2] / norm,
        ];
        self.lean_rad = 0.0;
        self.calibrated = true;
        true
    }

    pub fn is_calibrated(&self) -> bool {
        self.calibrated
    }

    /// Feed a GPS speed fix (m/s) with optional speed accuracy (m/s).
    pub fn update_gps_speed(&mut self, speed_mps: f64, dt_s: f64, accuracy_mps: Option<f64>) {
        self.speed_kf.update(speed_mps, dt_s, accuracy_mps);
        self.time_since_gps_s = 0.0;
    }

    /// Step the sensor fusion filter forward with one IMU sample (50 to 100 Hz).
    pub fn update_imu(&mut self, sample: ImuSample) -> LeanOutput {
        let dt = sample.dt_s.clamp(0.0, 0.25);
        self.time_since_gps_s += dt;
        self.speed_kf.predict(dt);

        let raw_roll = sample.gyro_rad_s[0];
        let raw_yaw = sample.gyro_rad_s[2];

        // Rotate raw gyro roll/yaw into calibrated vertical axis when upright calibration is set.
        let (roll_rate_raw, yaw_rate_raw) = if self.calibrated {
            let projected_yaw = vec3_dot(sample.gyro_rad_s, self.mount_gravity_unit);
            (raw_roll, projected_yaw)
        } else {
            (raw_roll, raw_yaw)
        };

        let roll_rate = roll_rate_raw - self.roll_bias_rad_s;
        let yaw_rate = yaw_rate_raw - self.yaw_bias_rad_s;

        // Predict lean strictly from gyro rate so steady turns never collapse toward 0 deg.
        self.lean_rad += roll_rate * dt;

        let speed_mps = self.speed_kf.value();
        let gps_fresh = self.speed_kf.is_initialized() && self.time_since_gps_s < 2.0;

        let is_straight = yaw_rate.abs() < 0.03 && roll_rate.abs() < 0.05;
        let is_stationary = gps_fresh && speed_mps < 1.5;

        if is_stationary {
            // Learn static gyro biases while stopped upright at lights.
            let alpha_bias = (dt * 0.5).clamp(0.0, 0.2);
            self.roll_bias_rad_s += alpha_bias * (roll_rate_raw - self.roll_bias_rad_s);
            self.yaw_bias_rad_s += alpha_bias * (yaw_rate_raw - self.yaw_bias_rad_s);
            let alpha_upright = (dt * 2.5).clamp(0.0, 0.5);
            self.lean_rad *= 1.0 - alpha_upright;
        } else if gps_fresh && speed_mps >= 3.0 {
            // Centripetal coordinated-turn anchor: right turn (omega_z < 0) => positive right lean.
            let centripetal_lean = (-speed_mps * yaw_rate / GRAVITY_MPS2).atan();

            if is_straight {
                // On clean straights, gently bleed residual roll gyro bias and lean drift.
                let alpha_bias = (dt * 0.35).clamp(0.0, 0.15);
                self.roll_bias_rad_s += alpha_bias * (roll_rate_raw - self.roll_bias_rad_s);
                let alpha_corr = (dt * 2.0).clamp(0.0, 0.4);
                self.lean_rad += alpha_corr * (0.0 - self.lean_rad);
            } else {
                // Steady or sweeping corner: fuse gyro prediction toward centripetal reference.
                let alpha_centripetal = (dt * 1.8).clamp(0.0, 0.35);
                self.lean_rad += alpha_centripetal * (centripetal_lean - self.lean_rad);
            }
        }
        // When GPS drops out mid-corner, intentionally rely on gyro integration alone
        // instead of falling back to the misleading coordinated-turn accelerometer vector.

        let max_lean = 68.0 * DEG_TO_RAD;
        self.lean_rad = self.lean_rad.clamp(-max_lean, max_lean);

        let lean_deg = self.lean_rad * RAD_TO_DEG;
        if lean_deg < -self.peak_left_deg {
            self.peak_left_deg = -lean_deg;
        }
        if lean_deg > self.peak_right_deg {
            self.peak_right_deg = lean_deg;
        }

        LeanOutput {
            lean_deg,
            peak_left_deg: self.peak_left_deg,
            peak_right_deg: self.peak_right_deg,
            speed_kmh: speed_mps * 3.6,
            roll_bias_rad_s: self.roll_bias_rad_s,
        }
    }

    pub fn current_lean_deg(&self) -> f64 {
        self.lean_rad * RAD_TO_DEG
    }
}

fn vec3_dot(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

fn vec3_norm(a: [f64; 3]) -> f64 {
    vec3_dot(a, a).sqrt()
}
