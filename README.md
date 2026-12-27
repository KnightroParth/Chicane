# Chicane

Android motorcycle app built with Flutter (Impeller), Rust (`flutter_rust_bridge` v2), MapLibre Native, and Kotlin Jetpack Glance widgets.

Status: Milestone 0 (restyle map from OpenFreeMap Liberty, glass blur prototype, in-app log screen, Rust FFI check, GitHub Actions APK build).

Docs:
- [AGENTS.md](AGENTS.md): project rules, CI-only build workflow, scope, design tokens, and prose standards
- [DECISIONS.md](DECISIONS.md): architecture decisions, routing engine comparison, Road Memory backend, glass fallback plan, and lean-angle sensor fusion physics
- [PLAN.md](PLAN.md): Android-only v1 scope and milestones

## Build Setup (No Local Toolchain Needed)

All builds, tests, and code generation run in **GitHub Actions**:
- `.github/workflows/android-apk.yml`: builds split-per-ABI Android release APKs (Android only).
- `.github/workflows/bootstrap-scaffold.yml`: manual one-time workflow to generate `android/` and `rust_builder/` so native Kotlin code and Glance widgets can be committed and edited in the repo.
- `.devcontainer/devcontainer.json`: optional GitHub Codespaces environment.

### Persistent Signing Secrets (Recommended)
Add these four GitHub Repository Secrets so new APKs install cleanly over older ones:
- `ANDROID_KEYSTORE_BASE64`: base64-encoded `.jks` release keystore
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

Until those secrets are set, CI falls back to debug signing and prints a warning.

## Map Credits

- Base style derived from OpenFreeMap Liberty (OpenMapTiles schema), map data copyright OpenStreetMap contributors (ODbL).
- Relief hillshading: AWS Open Data Terrain Tiles (Terrarium format, Tilezen and contributors).
