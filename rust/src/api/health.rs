#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CoreStatus {
    pub engine: String,
    pub version: String,
    pub arch: String,
    pub ready: bool,
}

/// Returns basic runtime identity from the Rust core to verify the FFI bridge.
pub fn core_status() -> CoreStatus {
    CoreStatus {
        engine: String::from("chicane_core"),
        version: String::from(env!("CARGO_PKG_VERSION")),
        arch: String::from(std::env::consts::ARCH),
        ready: true,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn core_status_reports_ready() {
        let status = core_status();
        assert!(status.ready);
        assert_eq!(status.engine, "chicane_core");
        assert_eq!(status.version, env!("CARGO_PKG_VERSION"));
        assert!(!status.arch.is_empty());
    }
}
