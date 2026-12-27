# Chicane Plan

Platform: Android only (no iOS builds or tests).
Build setup: GitHub Actions only (optional GitHub Codespaces via `.devcontainer`).
Stack: Flutter + Impeller, Rust (`flutter_rust_bridge` v2), MapLibre Native (`maplibre_gl`), Kotlin Jetpack Glance widgets.
Rules and decisions: see [AGENTS.md](AGENTS.md) and [DECISIONS.md](DECISIONS.md).

---

## v1 Scope
- Ride recording (saved safely on-device with durable sync queue when signal drops)
- Curvy route planning (Valhalla + Rust curvature scorer)
- Android home-screen widgets (Kotlin Jetpack Glance)
- Road Memory (one-tap and automatic hazard marks with calm audio warnings)
- In-app crash/error log screen with native share button

## Explicitly Later (Post-v1)
- Crash detection state machine and SOS flow
- Superbike-inspired speedometer cluster skins
- Convoy / group riding
- Blind-corner speed warning audio
- iOS build and WidgetKit

---

## Milestones

### M0: Foundation, Map Restyle, Glass Test, and CI APK (Current)
- Updated `AGENTS.md`, `DECISIONS.md`, `PLAN.md`, `README.md`, and `.gitignore`.
- Reproducible `scripts/build_map_styles.mjs` restyling OpenFreeMap Liberty (111 layers) into `chicane_dark.json` (`Asphalt`) and `chicane_daylight.json` (`Paper`) with AWS Terrarium hillshading, 3D buildings, emphasized curvy roads, and required attribution.
- Dark and daylight rendered map previews for owner review.
- Glass UI prototype with live phone toggle (`Live Blur` via `BackdropFilter` vs `Frosted` multi-layer fallback) while keeping speed, hazard, and SOS test chip solid/high-contrast.
- In-app Log Screen capturing Flutter errors, uncaught async errors, and bridge logs with a native Android share button.
- Single Rust FFI function (`core_status`) called from Flutter with unit test.
- GitHub Actions: `android-apk.yml` (persistent signing via GitHub Secrets + debug fallback warning, Android-only APK build) and `bootstrap-scaffold.yml` (one-time generator to capture `android/` and `rust_builder/` into the repo).
- `.devcontainer/devcontainer.json` for GitHub Codespaces.
- **Gate:** Passing CI build + preview review + owner approval on real phone glass blur test.

### M1: Rust Telemetry Core
- Sensor fusion engine (gyro + GPS speed lean angle, calibration matrix, straight-line drift decay).
- Synthetic ride generator and `cargo test` suite in CI proving steady-corner lean accuracy.
- Compact binary track encoder (`.trk`) and local durable SQLite queue (WAL mode) for unsent rides and events.
- Real-world parking-lot and ghat validation pass.

### M2: Ride Recording and Post-Ride Log
- Android foreground location + IMU recording service with battery discipline.
- Minimal active-ride HUD (solid high-contrast speed readout, vermilion `#E8452C` recording state, one-tap hazard mark).
- Ride history list, route replay on map, corner stats and elevation profile.
- First measured benchmark pass (APK size, RAM, cold launch, battery/hr).

### M3: Curvy Route Planning
- `RoutingProvider` abstraction backed by Valhalla (`motorcycle` costing).
- Fast / Balanced / Curvy selector, highway/toll/unpaved toggles, GPX import and export.
- Rust curvature scorer ranking alternates with Chicane Flow Score (0 to 100).

### M4: Road Memory
- On-device Rust impulse/pothole filter with vibration rejection and rate limiting.
- Supabase Free Tier backend (PostGIS + H3 res-10 clustering, RLS, rotating device token).
- Queued upload on reconnect and calm audio warning cues with one-tap `Still there` / `Gone` feedback.

### M5: Kotlin Jetpack Glance Widgets
- 2x2 quick-roll widget (start/stop ride, last ride distance, active bike label).
- 4x2 summary widget (monthly distance sparkline, quick curvy route shortcut).
- Ongoing recording notification with glove-sized pause/stop controls.

### M6: Release Hardening and Benchmarks
- Verify all four performance budgets on hardware.
- Audit permissions, signing rotation rules, and signal-drop recovery.
- Document measured numbers, architecture diagram, and test results in `README.md`.
