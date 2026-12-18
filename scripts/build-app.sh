#!/bin/bash
# Builds "ScanApp.app" into ./build from the Swift package.
set -euo pipefail

cd "$(dirname "$0")/.."

fail() {
    echo "Error: $1" >&2
    exit 1
}

# --- Check prerequisites -------------------------------------------------

# Homebrew (may be installed but not on PATH in a non-login shell).
if ! command -v brew >/dev/null 2>&1; then
    for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
        if [ -x "$b" ]; then
            eval "$("$b" shellenv)"
            break
        fi
    done
fi
command -v brew >/dev/null 2>&1 || fail "Homebrew is not installed.
Install it from https://brew.sh and run this script again."

# Xcode Command Line Tools (or full Xcode) for the Swift compiler.
if ! xcode-select -p >/dev/null 2>&1 || ! command -v swift >/dev/null 2>&1; then
    fail "The Xcode Command Line Tools are not installed.
Run: xcode-select --install
then run this script again."
fi

# --- Install dependencies from the Brewfile (sane-backends) --------------

if brew bundle check --file=Brewfile >/dev/null 2>&1; then
    echo "Dependencies from Brewfile are already installed."
else
    echo "Installing dependencies from Brewfile..."
    brew bundle install --file=Brewfile || fail "brew bundle failed, see the output above."
fi

# --- Build ---------------------------------------------------------------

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
