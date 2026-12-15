#!/usr/bin/env bash
# Build TopRing.app (release) and optionally install it to ~/Applications.
#   scripts/bundle.sh            -> build/TopRing.app
#   scripts/bundle.sh --install  -> also copy to ~/Applications
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="build/TopRing.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"
cp "$bin/TopRing" "$app/Contents/MacOS/TopRing"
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
  <key>CFBundleName</key><string>TopRing</string>
  <key>CFBundleDisplayName</key><string>TopRing</string>
  <key>CFBundleIdentifier</key><string>local.ringview</string>
  <key>CFBundleExecutable</key><string>TopRing</string>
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
  # Remove the app's old name, RingView.app, from earlier installs.
  lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  if [[ -d "$HOME/Applications/RingView.app" ]]; then
    "$lsregister" -u "$HOME/Applications/RingView.app" || true
    rm -rf "$HOME/Applications/RingView.app"
  fi
  rm -rf "$HOME/Applications/TopRing.app"
  cp -R "$app" "$HOME/Applications/"
  # Register the ringview:// URL scheme with Launch Services.
  "$lsregister" -f "$HOME/Applications/TopRing.app"
  echo "Installed ~/Applications/TopRing.app"
fi
