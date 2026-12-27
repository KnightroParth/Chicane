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

### M0: Foundation, Map Restyle, Glass Test, and CI APK (Completed & Phone Verified)
- Passed CI, real-phone Rust FFI check, real GPS speed, restyled Liberty dark/daylight maps, and Liquid Glass shader with `uv.y` fix, `BackdropGroup` batching, and 120Hz display mode.

### M1: Rust Telemetry Core (Completed & Phone Verified)
- Passed CI `cargo test` and real-phone `TEST CORE` run: Circle `32.2/32.2 deg`, dropout hold `32.2 deg`, straight bias `0.00 deg`, `.trk` compression `4.0x`.

### M2: Ride Recording and Post-Ride Log (In Progress)
- Rust `ActiveRide` recorder (Haversine distance, altitude climb hysteresis, corner detector, top 5 corners, `.trk` encode/decode) with unit tests.
- Native Kotlin 50 Hz IMU `EventChannel` (`dev.chicane.chicane/imu`) with zero extra plugin bloat.
- Android foreground GPS notification (`FOREGROUND_SERVICE_LOCATION`, wake lock) during active rides.
- Minimal active-ride HUD (solid high-contrast speed, elapsed, distance, live L/R lean, vermilion `#E8452C` REC button, one-tap hazard strip queued locally for M4).
- Durable atomic local storage (`rides_index.json` + binary `.trk` files), Ride History list, Ride Detail map replay + elevation/lean chart + top corners + GPX share.
- Next after M2 CI passes: real ride check and first benchmark pass (APK size, RAM, cold launch, battery/hr).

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
