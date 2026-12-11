#!/bin/zsh
# Builds Y2 Sync.app next to this script.
# Optional: Y2_OUT=<folder> puts the app there; Y2_SWIFT_FLAGS="..." is added to `swift build` (Homebrew uses both).
set -e
cd "$(dirname "$0")"
VERSION=$(<VERSION)
swift build -c release ${=Y2_SWIFT_FLAGS}
swift scripts/make-icon.swift .build/icon
APP="${Y2_OUT:-.}/Y2 Sync.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Y2Sync "$APP/Contents/MacOS/Y2Sync"
cp .build/icon/AppIcon.icns .build/icon/AppIconDark.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Y2 Sync</string>
  <key>CFBundleDisplayName</key><string>Y2 Sync</string>
  <key>CFBundleIdentifier</key><string>local.y2sync</string>
  <key>CFBundleExecutable</key><string>Y2Sync</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
codesign --force --sign - "$APP"
echo "Built $(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"
