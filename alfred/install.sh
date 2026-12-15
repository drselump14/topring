#!/usr/bin/env bash
# Install/update the RingView Alfred workflow (keyword: ring).
set -euo pipefail
cd "$(dirname "$0")"
prefs=$(defaults read com.runningwithcrayons.Alfred-Preferences syncfolder 2>/dev/null || echo "~/Library/Application Support/Alfred")
prefs="${prefs/#\~/$HOME}/Alfred.alfredpreferences"
dest="$prefs/workflows/user.workflow.2F6F271E-7E3F-4FBC-A1C0-0C1908774D7E"
mkdir -p "$dest"
plutil -convert xml1 -o "$dest/info.plist" workflow/info.json
cp workflow/filter.py "$dest/filter.py"
[ -f workflow/icon.png ] && cp workflow/icon.png "$dest/icon.png"
[ -d "$HOME/Applications/RingView.app" ] || echo "warning: RingView.app missing — run ../scripts/bundle.sh --install"
echo "Installed to $dest"
