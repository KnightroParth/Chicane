# Chicane Agent Rules

Every contributor and AI agent working inside this repository must follow these rules.

## Product Identity
- App name: **Chicane**
- Platform: **Android only** (do not build or test for iOS).
- Stack: **Flutter + Impeller**, **Rust core via `flutter_rust_bridge` v2**, **MapLibre Native (`maplibre_gl`)**, **Kotlin Jetpack Glance** for home-screen widgets.

## Build and CI Rules
- No local Flutter, Rust, JDK, or Android SDK installation is required or expected on the owner's machine.
- All building, testing, linting, and code generation happen in **GitHub Actions**.
- Generate `android/` and `rust_builder/` once via CI, then commit them into the repo so native Kotlin code and Glance widgets can be edited directly.
- Maintain one persistent Android signing keystore in GitHub Secrets so new APKs install cleanly over old ones.
- Include a `.devcontainer/devcontainer.json` for optional GitHub Codespaces use.
- **Never claim something works until a CI run has passed.**

## Diagnostics
- Maintain an in-app **Log Screen** with a native share button capturing Flutter errors, uncaught async errors, and runtime/bridge logs.

## Data Persistence (Not Offline-First Maps)
- Do **not** build offline region packs, PMTiles pipelines, or offline map download plans.
- Keep **ride recording and unsent data safe locally** on the phone until cellular signal returns (durable local queue), then sync.

## Map Rules
- Base styles start from OpenFreeMap's detailed **Liberty** style (`https://tiles.openfreemap.org/styles/liberty`, OpenMapTiles schema) and are restyled to our dark (`Asphalt`) and daylight (`Paper`) palettes via `scripts/build_map_styles.mjs`.
- Preserve full road hierarchy, tunnels, bridges, highway shields, labels, water, landcover, parks, POIs, and AWS Terrarium hillshading.
- Emphasize curvy secondary/tertiary/mountain roads so passes stand out clearly.
- 3D buildings (`fill-extrusion`) are included where useful at close zoom levels without burying roads.
- Do **not** depend on 3D terrain mesh until MapLibre Native ships it in a stable release.
- Always keep required map attribution accessible inside the app (tucked under `Diagnostic Logs -> About & Data Licenses` so the riding map stays completely clean).
- No paid or trial-only map, tile, or routing services.
- Never bulk download tiles from the public OpenFreeMap server.
- Show rendered dark and daylight previews before marking map work done.

## Scope Boundaries
- **v1 scope:** ride recording, curvy route planning, Kotlin Glance widgets, in-app log/share screen, and **Road Memory** (one-tap or automatic hazard marks with audio warnings for other riders).
- **Later (do not pull into v1 unasked):** crash detection, superbike speedometer cluster skins, group/convoy riding, blind-corner warnings, iOS.

## Engineering Rules
- **Lean angle** must fuse gyroscope and GPS speed (accelerometer alone fails in steady coordinated turns). Every lean math change must be tested against synthetic and real ride datasets.
- **Routing engine:** name the engine, document its free limits, and specify how curviness is weighted in `DECISIONS.md` before writing routing code.
- **Performance targets are measured, not assumed:**
  - Install size (per ABI split APK): under 35 MB
  - Peak RAM while recording: under 140 MB
  - Cold launch to ready map: under 900 ms
  - Screen-off battery drain while recording: under 5% per hour
- **Security:** never commit resumes, personal PDFs, API keys, `.env` files, or Android keystores.

## Design Rules
- Palette:
  - Asphalt background: `#0B0D0F`
  - Slate surface: `#14171C`
  - Bone text (dark mode): `#F2F0EB`
  - Paper background (daylight mode): `#F4F2ED`
  - Carbon ink (daylight mode): `#111315`
  - Muted ink: `#8A8F98`
  - Vermilion accent: `#E8452C` (reserved strictly for redline, hazards, active recording, and SOS)
- **Liquid Glass UI theme:** optical Apple-like glass driven by our custom GLSL SDF refraction shader (`shaders/liquid_glass.frag`) on Impeller using `ImageFilter.shader` + `BackdropFilter` over MapLibre `TextureView` so roads and labels bend around the curved rim.
  - Keep glass panel count low (3 grouped surfaces on the map screen) and isolate each panel inside `RepaintBoundary`.
  - Do not recreate `MapLibreMap` on theme toggle (use `controller.setStyle(...)`) and keep `trackCameraPosition: false` on static/pan views to avoid per-frame touch lag.
  - **Speed, hazards, and SOS always stay solid and high contrast.**
- Use strict tabular numerals (`FontFeature.tabularFigures()`) for all live numbers.
- Glove-sized controls: minimum 56dp interactive targets on primary map and ride actions.
- Zero typing required while riding.
- Keep layouts calm, minimal, and free of clutter.

## Writing Style
- Plain, human, concise prose.
- **No em dashes and no en dashes** in code comments, docs, or UI copy.
- No hype words or AI filler.

## Milestone Workflow
- Work one milestone at a time.
- Stop and wait for owner approval after each milestone before moving to the next.
