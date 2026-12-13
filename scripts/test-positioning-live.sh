#!/usr/bin/env bash
# Opens temporary native windows for six seconds. Keep the desktop idle during the check.
# No ChatGPT session, global shortcut registration, or real preferences are used.
set -euo pipefail
cd "$(dirname "$0")/.."
FLAGS=()
if [ "${QUICKCHAT_BENCHMARK:-0}" = "1" ]; then FLAGS=(-c release -Xswiftc -DPOSITIONING_BENCHMARK); fi
swift build "${FLAGS[@]}"
BIN_DIR="$(swift build "${FLAGS[@]}" --show-bin-path)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/quickchat-positioning.XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT
FIXTURE="$TEST_ROOT/Positioning Fixture.app"
mkdir -p "$FIXTURE/Contents/MacOS"
swiftc scripts/PositioningFixture.swift -o "$FIXTURE/Contents/MacOS/Fixture"
cat > "$FIXTURE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.shuaibird.quickchat.positioning-fixture</string>
  <key>CFBundleExecutable</key><string>Fixture</string>
  <key>CFBundleName</key><string>Quick Chat Positioning Test</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
codesign --force --sign - "$FIXTURE"
QUICKCHAT_LIVE_TIMING_LOG="$TEST_ROOT/timing.json" QUICKCHAT_LIVE_FIXTURE="$FIXTURE" "$BIN_DIR/QuickChat"
