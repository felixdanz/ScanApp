#!/bin/bash
# Builds "MG2555S Scan.app" into ./build from the Swift package.
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release

APP="build/MG2555S Scan.app"
BIN="$(swift build -c release --show-bin-path)/MG2555SScan"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MG2555SScan"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>MG2555S Scan</string>
    <key>CFBundleDisplayName</key><string>MG2555S Scan</string>
    <key>CFBundleIdentifier</key><string>local.mg2555s.scan</string>
    <key>CFBundleExecutable</key><string>MG2555SScan</string>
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
