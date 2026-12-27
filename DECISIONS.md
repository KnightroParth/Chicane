# Chicane Architecture Decisions

This document records locked technical choices, free-service constraints, and design decisions.

---

## ADR-001: Stack, Android-Only Scope, and CI-First Builds

- **Decision:** Android only (no iOS builds or tests). Flutter (Impeller renderer) + Rust core via `flutter_rust_bridge` v2 (`^2.13.0`) + MapLibre Native (`maplibre_gl ^0.28.1`) + Kotlin Jetpack Glance for home-screen widgets.
- **CI-first workflow:** The owner will not install Flutter, Rust, JDK, or Android SDK locally. All building, codegen, analysis, unit testing, and APK packaging run in GitHub Actions.
- **Native scaffold capture:** A dedicated manual workflow (`.github/workflows/bootstrap-scaffold.yml`) generates `android/` and `rust_builder/` once and packages them (or commits to a PR/branch) so we can edit native Kotlin code and Glance widgets directly inside the repo.
- **Persistent signing:** Release APKs are signed using a single keystore stored in GitHub Secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) so updates install cleanly over previous builds. Until those secrets exist, CI signs with the debug key and prints an explicit warning annotation.
- **Codespaces support:** `.devcontainer/devcontainer.json` mirrors the CI toolchain (Java 21, Rust + Android targets, FRB codegen, Flutter stable, Android SDK/NDK) for optional cloud development.
- **Verification rule:** Never report a build, feature, or fix as working until a GitHub Actions CI run has passed.

---

## ADR-002: Map Stack, Restyled Liberty Base, and Persistence Scope

- **Base style:** Derived programmatically via `scripts/build_map_styles.mjs` from OpenFreeMap's detailed **Liberty** style (`https://tiles.openfreemap.org/styles/liberty`, 111 layers, unmodified OpenMapTiles schema) including sprites, highway shields, tunnels, bridges, one-way arrows, railways, waterways, parks, landcover, POIs, labels, and 2D/3D buildings.
- **Restyled palettes:**
  - `assets/map_styles/chicane_dark.json` (`Asphalt` `#0B0D0F`): dark matte terrain with warm bone/sand secondary and primary roads so curvy mountain passes pop clearly against cool-slate motorways and deep hills.
  - `assets/map_styles/chicane_daylight.json` (`Paper` `#F4F2ED`): sunlit topographic paper with crisp dark-cased secondary/tertiary roads for fast handlebar glanceability.
  - Vermilion `#E8452C` is strictly excluded from all base map layers.
- **Relief shading:** AWS Terrain Tiles (`https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png`, `encoding: "terrarium"`, `tileSize: 256`, `maxzoom: 15`) rendered as a `hillshade` layer placed above land fills and below water, roads, buildings, and labels.
- **3D buildings:** Existing Liberty `building-3d` (`fill-extrusion`) kept and restyled for close zoom levels without obscuring roads.
- **No 3D terrain mesh dependency:** Stays on 2D shaded relief until MapLibre Native ships 3D terrain in a stable release.
- **Required attribution:**
  - `OpenFreeMap` / `OpenMapTiles` / `Data from OpenStreetMap`
  - `Terrain data AWS Open Data / Tilezen and contributors`
- **No offline map packs:** Offline region packs, PMTiles hosting, and map download managers are explicitly out of scope. Maps stream live while connected. Only **ride recordings and unsent telemetry/hazard payloads** are stored safely on-device in a durable local queue until cellular signal returns.

---

## ADR-003: Liquid Glass Shader and MapLibre Performance

- **Goal:** Optical Apple-like Liquid Glass where map roads and labels visibly bend and refract around curved glass edges, with crisp specular rim highlights and subtle chromatic dispersion near the bezel.
- **Hard constraint:** Speed readouts, hazard alerts, and SOS controls always stay **solid and high contrast**.
- **Implementation:** Custom GLSL fragment shader (`shaders/liquid_glass.frag`) running on Impeller `ImageFilter.shader` with top-left screen UVs (**no manual `uv.y` flip**, confirmed by real-phone screenshot on Flutter 3.50 where manual GLES flipping mirrored top and bottom of the screen), exact per-panel physical rect (`u_origin`, `u_panel_size`) for convex bezel refraction, fast 5-tap softening, and Fresnel specular edge lighting.
- **Frost removed:** Owner confirmed after real-phone M0 testing that flat frosted panels do not give real optical bending; `GlassPanel` uses the refraction shader directly (with a plain blur only if `ImageFilter.isShaderFilterSupported` is false).
- **Performance fixes applied from M0 real-phone logs:**
  1. Switched MapLibre to `AndroidMapView(surface: AndroidMapSurface.textureView)` so Impeller composites the map as a GPU texture alongside `ImageFilter.shader`.
  2. Disabled `trackCameraPosition: true` to stop per-frame platform-channel traffic from delaying touch panning.
  3. Replaced `key: ValueKey(isDark)` with `controller.setStyle(...)` so dark/daylight swaps never destroy and rebuild the native map view.
  4. Consolidated map chrome into 3 `RepaintBoundary`-isolated glass surfaces with zero `GlobalKey`/`postFrameCallback`/`setState` overhead and lighter drop shadows.
  5. Cut shader sampling from 20 texture reads per pixel to 5 texture reads per pixel.
  6. Added live GPS tracking and live speed readout (`geolocator ^14.2.0`) isolated via `ValueNotifier<int>` so speed updates never rebuild the map or glass panels.
- **Attribution placement:** Hidden from the main riding map (`attributionEnabled: false`) and stored cleanly inside `Diagnostic Logs -> About & Data Licenses` to keep the map uncluttered while honoring OSM/OpenFreeMap/AWS licenses.

---

## ADR-004: Routing Engine, Free Limits, and Curviness Weighting

- **Engine comparison:**

| Engine | Motorcycle Profile | Free Hosted Limit | Self-Hosted Free | Curviness Control |
| :--- | :--- | :--- | :--- | :--- |
| **Valhalla** | Native `motorcycle` costing | `valhalla1.openstreetmap.de` (FOSSGIS demo only, fair-use rate limits, requires `X-Client-Id`, not for production traffic) | Unlimited (MIT, Docker) | Rich costing knobs + route alternates + Rust curvature scorer |
| **BRouter** | Scriptable `.brf` profiles | Online API throttled (~50 km per request) | Unlimited | Full custom edge cost scripting in `.brf` |
| **GraphHopper** | Car/bike/foot on free cloud | Strict monthly credit cap on free tier | Unlimited (Apache, Docker) | Strong Custom Models when self-hosted |
| **OpenRouteService** | No native motorcycle profile | ~2,000 req/day hosted free tier | Unlimited (Docker) | Limited out of the box |

- **Decision:** Use **Valhalla** behind a clean `RoutingProvider` interface.
  - **Development / testing only:** `https://valhalla1.openstreetmap.de` with `X-Client-Id: chicane-dev` and debounced requests.
  - **Free self-hosted path for real usage:** Valhalla in Docker with a regional Geofabrik extract (runs on an Oracle Cloud Always Free Ampere A1 VM: 2 OCPUs, 12 GB RAM, 200 GB block storage, 10 TB/month outbound).
- **How Curviness Is Weighted:**
  1. **Valhalla request costing (`costing: "motorcycle"`):**
     - `Fast`: `use_highways: 1.0`, `use_tolls: 0.7`, `use_trails: 0.0`, `use_tracks: 0.0`
     - `Balanced`: `use_highways: 0.35`, `use_tolls: 0.25`, `use_living_streets: 0.1`, `use_trails: 0.0`
     - `Curvy`: `use_highways: 0.05`, `use_tolls: 0.05`, `use_living_streets: 0.05`, `use_tracks: 0.0`, `exclude_unpaved: true` (toggleable), `alternates: 3`
  2. **Client-side Rust Curvature Ranker (scores alternates):**
     Resample polyline at uniform 25 m arc length, compute vertex heading change $\Delta\psi_i$ and climb $\Delta h_i$:
     - `twist_score = sum(|clamp(delta_heading_i, 0, 120 deg)|)` per km
     - `straight_penalty = fraction of segments with |delta_heading_i| < 3 deg over > 500 m runs`
     - `elevation_bonus = min(total_climb_m / distance_km, 40) * 0.5`
     - `urban_penalty = fraction marked residential/living_street`
     - Normalized 0 to 100 Chicane Flow Score: `0.55 * twist_score + 0.25 * elevation_bonus - 0.15 * straight_penalty - 0.05 * urban_penalty`.

---

## ADR-005: Road Memory Free Backend and False Report Filtering

- **Free backend:** **Supabase Free Tier** (PostgreSQL + PostGIS + Edge Functions + Row Level Security). Fallback if paused: Cloudflare Workers + D1 free tier.
- **Privacy:** Anonymized spatial cells and rotating random device token hash only; never raw home-to-work traces.
- **Unsent data safety:** Manual/automatic hazard marks created during dead zones queue locally on-device and upload once signal returns.
- **False Report Filtering (Three Layers):**
  1. **On-device Rust signal gate:** require GPS speed 18 to 140 km/h, high-pass filter gravity-aligned Z-axis acceleration to reject steady engine vibration, require sharp spike + rebound within 40 ms to 280 ms, ignore while touching screen or shifting mount angle, max 1 auto event per 40 m.
  2. **Server spatial/temporal quorum (PostGIS + H3 res 10, heading quadrant):**
     - One-tap manual marks enter as `unverified` (0.35) and alert as "possible hazard".
     - Automatic IMU marks enter silently as `candidate` (0.15) and never alert until at least 3 distinct device hashes report the same cell + heading within 14 days.
     - 5 quiet high-speed pass-throughs speed up decay; time decay half-life is 72h for gravel/water and 30 days for potholes/speed breakers.
  3. **One-tap rider feedback:** oversized `Still there` / `Gone` prompt after passing a spoken alert; two independent `Gone` votes drop confidence below threshold.

---

## ADR-006: Lean Angle Sensor Fusion Physics

- **Why accelerometer alone fails:** In a steady coordinated turn, net gravity plus centripetal acceleration points straight down the bike frame, reading ~0 deg mid-corner even at 35 deg lean.
- **Required fusion (in Rust):**
  1. Upright mount calibration captures phone-to-frame rotation matrix.
  2. **Madgwick / Mahony filter** driven by 3-axis gyroscope (50 to 100 Hz).
  3. **Centripetal anchor** from Kalman-smoothed GPS speed $v$ (m/s) and world-vertical yaw rate $\omega_z$ (rad/s):
     $$\theta_{ref} = \arctan\left(\frac{v \cdot \omega_z}{g}\right)$$
  4. On straights ($|\omega_z| < 0.03\text{ rad/s}$ and low lateral variance), gently bleed residual gyro bias toward gravity.
- **Validation:** Synthetic `cargo test` suite (steady circle, chicane reversal, mid-corner GPS dropout, gyro drift) plus real ride logs.

---

## ADR-007: Measured Performance Budgets

All targets are verified on a real mid-range Android phone in release mode:

| Metric | Target | Measurement Method |
| :--- | :--- | :--- |
| APK install size (arm64-v8a split) | < 35 MB | GitHub Actions size report (`flutter build apk --release --split-per-abi`) |
| Active ride RAM | < 140 MB PSS | `adb shell dumpsys meminfo dev.chicane` during 15 min ride |
| Cold launch to usable map | < 900 ms | `adb shell am start -W dev.chicane/.MainActivity` (median of 5 cold runs) |
| Battery drain (screen off, recording) | < 5% per hour | `adb shell dumpsys batterystats` over 60 min foreground recording |
