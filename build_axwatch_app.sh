#!/usr/bin/env bash
set -euo pipefail

APP_NAME="axwatch"
BUNDLE_ID="${BUNDLE_ID:-com.example.axwatch}"
SRC_FILE="${1:-axwatch.swift}"
BUILD_DIR="${BUILD_DIR:-build}"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
BIN_DIR="$APP_DIR/Contents/MacOS"
PLIST_PATH="$APP_DIR/Contents/Info.plist"
BIN_PATH="$BIN_DIR/$APP_NAME"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "error: swiftc not found. Install Xcode or Command Line Tools." >&2
  exit 1
fi

if [ ! -f "$SRC_FILE" ]; then
  echo "error: source file not found: $SRC_FILE" >&2
  exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$BIN_DIR"

echo "Building $SRC_FILE -> $BIN_PATH"
swiftc "$SRC_FILE" -o "$BIN_PATH"

cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
 "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
EOF

chmod +x "$BIN_PATH"

echo
echo "Built app bundle:"
echo "  $APP_DIR"
echo
echo "Open it with:"
echo "  open \"$APP_DIR\""
echo
echo "Then grant Accessibility permission to:"
echo "  $APP_DIR"
echo
echo "Tip: set a stable bundle ID with:"
echo "  BUNDLE_ID=com.yourname.axwatch ./build_axwatch_app.sh"
