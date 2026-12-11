#!/bin/zsh
# Builds Keyglass.app next to this script.
set -e
cd "$(dirname "$0")"
APP=Keyglass.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources

swiftc -O -swift-version 5 -parse-as-library \
  -target arm64-apple-macos26.0 \
  Sources/*.swift -o $APP/Contents/MacOS/Keyglass

cat > $APP/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Keyglass</string>
  <key>CFBundleDisplayName</key><string>Keyglass</string>
  <key>CFBundleIdentifier</key><string>local.keyglass.app</string>
  <key>CFBundleExecutable</key><string>Keyglass</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - $APP
echo "Built $(pwd)/$APP"
