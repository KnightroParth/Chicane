/// Lightweight 1D Kalman filter for smoothing GPS speed (m/s) and rejecting spikes.
#[derive(Debug, Clone)]
pub struct SpeedKalman1D {
    estimate: f64,
    error_cov: f64,
    process_noise: f64,
    measurement_noise: f64,
    initialized: bool,
}

impl SpeedKalman1D {
    pub fn new(process_noise: f64, measurement_noise: f64) -> Self {
        Self {
            estimate: 0.0,
            error_cov: 1.0,
            process_noise: process_noise.max(1e-6),
            measurement_noise: measurement_noise.max(1e-6),
            initialized: false,
        }
    }

    pub fn value(&self) -> f64 {
        self.estimate.max(0.0)
    }

    pub fn is_initialized(&self) -> bool {
        self.initialized
    }

    /// Advance the filter forward during GPS dropouts using process uncertainty only.
    pub fn predict(&mut self, dt_s: f64) {
        if !self.initialized || dt_s <= 0.0 {
            return;
        }
        self.error_cov += self.process_noise * dt_s;
    }

    /// Update with a fresh GPS speed sample (m/s) and optional horizontal speed accuracy.
    pub fn update(&mut self, speed_mps: f64, dt_s: f64, accuracy_mps: Option<f64>) -> f64 {
        let clamped = if speed_mps.is_finite() {
            speed_mps.clamp(0.0, 120.0)
        } else {
            return self.value();
        };

        if !self.initialized {
            self.estimate = clamped;
            self.error_cov = accuracy_mps.map(|a| (a * a).max(0.25)).unwrap_or(1.0);
            self.initialized = true;
            return self.estimate;
        }

        self.predict(dt_s);

        let r = accuracy_mps
            .filter(|a| a.is_finite() && *a > 0.0)
            .map(|a| (a * a).max(self.measurement_noise))
            .unwrap_or(self.measurement_noise);

        let kalman_gain = self.error_cov / (self.error_cov + r);
        self.estimate += kalman_gain * (clamped - self.estimate);
        self.error_cov *= 1.0 - kalman_gain;
        self.estimate = self.estimate.max(0.0);
        self.estimate
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn smooths_noisy_speed_and_holds_through_dropout() {
        let mut kf = SpeedKalman1D::new(0.4, 1.5);
        let true_speed = 16.67; // 60 km/h
        let noise = [0.8, -1.2, 0.9, -0.5, 1.4, -1.0, 0.3, -0.7, 0.6, -0.4];
        for n in noise {
            kf.update(true_speed + n, 1.0, None);
        }
        assert!((kf.value() - true_speed).abs() < 0.6);

        // 5 seconds of GPS dropout should hold speed cleanly.
        for _ in 0..5 {
            kf.predict(1.0);
        }
        assert!((kf.value() - true_speed).abs() < 0.6);
    }
}
