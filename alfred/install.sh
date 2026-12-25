#!/usr/bin/env bash
# Install/update the TopRing Alfred workflow (keyword: ring, plus one
# main-search keyword per camera).
set -euo pipefail
cd "$(dirname "$0")"
prefs=$(defaults read com.runningwithcrayons.Alfred-Preferences syncfolder 2>/dev/null || echo "~/Library/Application Support/Alfred")
prefs="${prefs/#\~/$HOME}/Alfred.alfredpreferences"
dest="$prefs/workflows/user.workflow.2F6F271E-7E3F-4FBC-A1C0-0C1908774D7E"
mkdir -p "$dest"
# Camera names come from TopRing's cache, so each camera also shows up in
# Alfred's main search. Re-run after TopRing has seen new cameras.
cache="$HOME/Library/Application Support/TopRing/cameras.json"
tmp=$(mktemp -t topring-info).json
# Keep a keyword changed in Alfred (e.g. "tr") instead of resetting it to "ring".
keyword=$(/usr/libexec/PlistBuddy -c "Print :objects:0:config:keyword" "$dest/info.plist" 2>/dev/null || true)
python3 build_info.py --cameras "$cache" --out "$tmp" ${keyword:+--keyword "$keyword"}
plutil -convert xml1 -o "$dest/info.plist" "$tmp"
rm -f "$tmp"
cp workflow/filter.py "$dest/filter.py"
[ -f workflow/icon.png ] && cp workflow/icon.png "$dest/icon.png"
[ -d "$HOME/Applications/TopRing.app" ] || echo "warning: TopRing.app missing — run ../scripts/bundle.sh --install"
echo "Installed to $dest"
