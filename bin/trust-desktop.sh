#!/bin/bash
# trust-desktop.sh [folder] — add a folder to the Claude desktop app's
# localAgentModeTrustedFolders so claude://code/new deep links into it skip the
# per-open "Trust this workspace?" gate. Defaults to the claudex repo root.
#
# Must be done in the right order: the app caches preferences in memory and
# OVERWRITES the file with its in-memory copy on quit — so a plain edit while
# running is lost. This script quits the app, edits while it is down, then
# relaunches so the new value is read fresh.
#
# WARNING: this quits and reopens the Claude desktop app. Open sessions are
# saved and restored, but any in-flight session UI (including the one running
# this) will close and reopen. Run it from a terminal, not from inside a
# desktop-app session you want to keep watching.
set -euo pipefail
FOLDER="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
CFG="$HOME/Library/Application Support/Claude/claude_desktop_config.json"
command -v jq >/dev/null || { echo "trust-desktop.sh: jq required" >&2; exit 1; }
[ -f "$CFG" ] || { echo "trust-desktop.sh: config not found: $CFG" >&2; exit 1; }

echo "Quitting Claude desktop app…"
osascript -e 'tell application "Claude" to quit' 2>/dev/null || true
for _ in $(seq 1 20); do pgrep -x Claude >/dev/null 2>&1 || break; sleep 0.5; done
pgrep -x Claude >/dev/null 2>&1 && { echo "trust-desktop.sh: Claude did not quit; aborting (no edit made)" >&2; exit 1; }

cp "$CFG" "$CFG.bak-$(date +%Y%m%d%H%M%S)"
jq --arg f "$FOLDER" \
  '.preferences.localAgentModeTrustedFolders =
     (((.preferences.localAgentModeTrustedFolders // []) + [$f]) | unique)' \
  "$CFG" > "$CFG.tmp" && mv "$CFG.tmp" "$CFG"
echo "Trusted folders now:"; jq -r '.preferences.localAgentModeTrustedFolders[]' "$CFG" | sed 's/^/  /'

echo "Relaunching Claude…"
open -a Claude
echo "Done. Deep links into $FOLDER will no longer show the trust gate."
