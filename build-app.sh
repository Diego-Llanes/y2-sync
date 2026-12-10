#!/bin/zsh
# Builds Y2 Sync.app next to this script.
set -e
cd "$(dirname "$0")"
swift build -c release
APP="Y2 Sync.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Y2Sync "$APP/Contents/MacOS/Y2Sync"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Y2 Sync</string>
  <key>CFBundleDisplayName</key><string>Y2 Sync</string>
  <key>CFBundleIdentifier</key><string>local.y2sync</string>
  <key>CFBundleExecutable</key><string>Y2Sync</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
codesign --force --sign - "$APP"
echo "Built $(pwd)/$APP"
