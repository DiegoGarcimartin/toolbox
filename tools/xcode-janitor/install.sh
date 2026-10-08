#!/bin/bash
# xcode-janitor installer: copies the script to ~/Library/Scripts and loads a
# launchd agent that runs it daily. Re-running it updates both in place.
set -euo pipefail
cd "$(dirname "$0")"

[ "$(uname)" = "Darwin" ] || { echo "ERROR: macOS only."; exit 1; }
command -v jq >/dev/null || { echo "ERROR: jq is required (brew install jq)"; exit 1; }
command -v xcrun >/dev/null || { echo "ERROR: Xcode command line tools not found."; exit 1; }

mkdir -p "$HOME/Library/Scripts" "$HOME/Library/LaunchAgents"
cp xcode-janitor.sh "$HOME/Library/Scripts/xcode-janitor.sh"
chmod +x "$HOME/Library/Scripts/xcode-janitor.sh"

PLIST="$HOME/Library/LaunchAgents/com.xcode-janitor.plist"
sed "s|__HOME__|$HOME|g" com.xcode-janitor.plist.template > "$PLIST"
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo "✓ Installed. Runs daily at 13:00; log at ~/Library/Logs/xcode-janitor.log"
echo "  Preview what it would do now: ~/Library/Scripts/xcode-janitor.sh --dry-run"
echo "  Uninstall: launchctl bootout gui/\$(id -u) $PLIST && rm $PLIST ~/Library/Scripts/xcode-janitor.sh"
