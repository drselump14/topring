#!/usr/bin/env bash
# Build RingView.app (release) and optionally install it to ~/Applications.
#   scripts/bundle.sh            -> build/RingView.app
#   scripts/bundle.sh --install  -> also copy to ~/Applications
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="build/RingView.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"
cp "$bin/RingView" "$app/Contents/MacOS/RingView"
# WebRTC ships as a dynamic framework next to the binary.
cp -R "$bin/WebRTC.framework" "$app/Contents/Frameworks/"

# App icon from the same drawing as the Alfred workflow icon.
iconset="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$iconset"
swift tools/make-icon.swift "$iconset/base.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$iconset/base.png" --out "$iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$iconset/base.png" --out "$iconset/icon_${s}x${s}@2x.png" >/dev/null
done
rm "$iconset/base.png"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>RingView</string>
  <key>CFBundleDisplayName</key><string>Ring</string>
  <key>CFBundleIdentifier</key><string>local.ringview</string>
  <key>CFBundleExecutable</key><string>RingView</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>local.ringview</string>
      <key>CFBundleURLSchemes</key><array><string>ringview</string></array>
    </dict>
  </array>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>WebRTC audio playback for camera live view.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/RingView.app"
  cp -R "$app" "$HOME/Applications/"
  # Register the ringview:// URL scheme with Launch Services.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$HOME/Applications/RingView.app"
  echo "Installed ~/Applications/RingView.app"
fi
