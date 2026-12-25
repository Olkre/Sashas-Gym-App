#!/bin/bash
# Run against a booted iOS simulator; never installs over the interactive preview.
set -euo pipefail
RULER_REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RULER_TEST_DIR="$(mktemp -d /tmp/sgym-ruler-layout.XXXXXX)"
RULER_BUNDLE_ID=com.sgym.ruler-regression
trap 'xcrun simctl uninstall booted "$RULER_BUNDLE_ID" >/dev/null 2>&1 || true; rm -rf "$RULER_TEST_DIR"' EXIT
mkdir -p "$RULER_TEST_DIR/RulerRegression.app"
cat > "$RULER_TEST_DIR/RulerRegression.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.sgym.ruler-regression</string>
<key>CFBundleExecutable</key><string>RulerRegression</string>
<key>CFBundleName</key><string>RulerRegression</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSRequiresIPhoneOS</key><true/>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PLIST
xcrun swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
    -target "$(uname -m)-apple-ios26.0-simulator" \
    "$RULER_REPO_ROOT/ios/SGym/Components/FitnessRuler/FitnessValueRuler.swift" \
    "$RULER_REPO_ROOT/ios/SGym/Components/WorkoutRows/KeyboardAccessory.swift" \
    "$RULER_REPO_ROOT/ios/SGym/Components/WorkoutRows/SelectAllTextField.swift" \
    "$RULER_REPO_ROOT/ios/scripts/FitnessRulerLayoutRegression.swift" \
    -o "$RULER_TEST_DIR/RulerRegression.app/RulerRegression"
xcrun simctl uninstall booted "$RULER_BUNDLE_ID" >/dev/null 2>&1 || true
xcrun simctl install booted "$RULER_TEST_DIR/RulerRegression.app"
xcrun simctl launch booted "$RULER_BUNDLE_ID"
RULER_TEST_CONTAINER="$(xcrun simctl get_app_container booted "$RULER_BUNDLE_ID" data)"
for attempt in {1..20}; do
    if [ -f "$RULER_TEST_CONTAINER/Documents/result.txt" ]; then break; fi
    sleep 0.25
done
cat "$RULER_TEST_CONTAINER/Documents/result.txt"
[ "$(cat "$RULER_TEST_CONTAINER/Documents/result.txt")" = PASS ]
