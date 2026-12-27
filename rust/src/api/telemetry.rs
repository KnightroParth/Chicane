use crate::telemetry::synthetic::run_validation_suite;

#[derive(Debug, Clone)]
pub struct TelemetryCheckReport {
    pub circle_expected_deg: f64,
    pub circle_measured_deg: f64,
    pub dropout_hold_deg: f64,
    pub straight_bias_deg: f64,
    pub chicane_left_deg: f64,
    pub chicane_right_deg: f64,
    pub compression_ratio: f64,
    pub passed: bool,
}

/// Runs the synthetic physics validation suite inside Rust and returns measured metrics.
pub fn run_synthetic_telemetry_check() -> TelemetryCheckReport {
    let s = run_validation_suite();
    TelemetryCheckReport {
        circle_expected_deg: s.steady_circle_expected_deg,
        circle_measured_deg: s.steady_circle_measured_deg,
        dropout_hold_deg: s.dropout_hold_deg,
        straight_bias_deg: s.straight_bias_residual_deg,
        chicane_left_deg: s.chicane_peak_left_deg,
        chicane_right_deg: s.chicane_peak_right_deg,
        compression_ratio: s.trk_compression_ratio,
        passed: s.all_passed,
    }
}
