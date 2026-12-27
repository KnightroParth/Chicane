#!/usr/bin/env bash
set -euo pipefail

# Install Android targets for Rust and FRB codegen.
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked

# Install Flutter stable into /opt/flutter.
if [ ! -d "/opt/flutter" ]; then
  sudo git clone --depth 1 -b stable https://github.com/flutter/flutter.git /opt/flutter
  sudo chown -R "$(whoami)":"$(whoami)" /opt/flutter
fi

echo 'export PATH="/opt/flutter/bin:$PATH"' >> "$HOME/.bashrc"
export PATH="/opt/flutter/bin:$PATH"

# Install Android command-line tools and SDK components (API 35).
ANDROID_HOME="/opt/android-sdk"
if [ ! -d "$ANDROID_HOME/cmdline-tools/latest" ]; then
  sudo mkdir -p "$ANDROID_HOME/cmdline-tools"
  sudo chown -R "$(whoami)":"$(whoami)" "$ANDROID_HOME"
  curl -sSL -o /tmp/cmdline-tools.zip https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip
  unzip -q /tmp/cmdline-tools.zip -d /tmp/cmdline-tmp
  mv /tmp/cmdline-tmp/cmdline-tools "$ANDROID_HOME/cmdline-tools/latest"
  rm -rf /tmp/cmdline-tools.zip /tmp/cmdline-tmp
fi

echo 'export ANDROID_HOME="/opt/android-sdk"' >> "$HOME/.bashrc"
echo 'export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"' >> "$HOME/.bashrc"

yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" \
  "platform-tools" "platforms;android-35" "build-tools;35.0.0" >/dev/null

flutter config --android-sdk "$ANDROID_HOME" --no-enable-ios --no-enable-macos-desktop --no-enable-windows-desktop --no-enable-linux-desktop --no-enable-web
flutter doctor -v || true
