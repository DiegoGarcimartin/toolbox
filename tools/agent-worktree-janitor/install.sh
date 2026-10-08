#!/bin/bash
# agent-worktree-janitor installer: copies the script to ~/Library/Scripts and loads a
# launchd agent that runs it daily. Re-running it updates both in place.
set -euo pipefail
cd "$(dirname "$0")"

[ "$(uname)" = "Darwin" ] || { echo "ERROR: macOS only."; exit 1; }

mkdir -p "$HOME/Library/Scripts" "$HOME/Library/LaunchAgents"
cp agent-worktree-janitor.sh "$HOME/Library/Scripts/agent-worktree-janitor.sh"
chmod +x "$HOME/Library/Scripts/agent-worktree-janitor.sh"

PLIST="$HOME/Library/LaunchAgents/com.agent-worktree-janitor.plist"
sed "s|__HOME__|$HOME|g" com.agent-worktree-janitor.plist.template > "$PLIST"
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo "✓ Installed. Runs daily at 13:15; log at ~/Library/Logs/agent-worktree-janitor.log"
echo "  Preview what it would do now: ~/Library/Scripts/agent-worktree-janitor.sh --dry-run"
echo "  Uninstall: launchctl bootout gui/\$(id -u) $PLIST && rm $PLIST ~/Library/Scripts/agent-worktree-janitor.sh"
