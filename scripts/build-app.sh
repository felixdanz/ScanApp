#!/bin/bash
# Builds "ScanApp.app" into ./build from the Swift package.
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release

APP="build/ScanApp.app"
BIN="$(swift build -c release --show-bin-path)/ScanApp"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ScanApp"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>ScanApp</string>
    <key>CFBundleDisplayName</key><string>ScanApp</string>
    <key>CFBundleIdentifier</key><string>local.scanapp</string>
    <key>CFBundleExecutable</key><string>ScanApp</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc sign so Gatekeeper lets it run locally.
codesign --force --sign - "$APP"

echo "Built: $APP"
echo "Run it with: open \"$APP\"  (or drag it to /Applications)"
