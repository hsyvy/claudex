#!/bin/bash
# spawn-session.sh — open a new interactive claudex session in Terminal for
# ONE inbox item (user task) and auto-submit its /user-task prompt.
# Used by capture.sh when policies.md intake_mode is "auto". The spawned
# session runs with bypassPermissions: it is trusted harness infrastructure,
# same trust level as any interactive claudex session.
# CLAUDEX_SPAWN_CMD overrides the binary for tests (default: claude).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ITEM="${1:?usage: spawn-session.sh <inbox-item-file>}"
BASE="$(basename "$ITEM")"
[ -f "$ROOT/inbox/$BASE" ] || { echo "spawn-session.sh: no such inbox item: $BASE" >&2; exit 1; }

BIN="${CLAUDEX_SPAWN_CMD:-claude}"
CMD="cd '$ROOT' && $BIN --permission-mode bypassPermissions \"/user-task $BASE\""

# Cold Terminal launches make the AppleEvent time out (-1712) — pre-launch
# without stealing focus, then give it a beat.
if ! pgrep -xq Terminal; then
  open -ga Terminal
  sleep 3
fi

osascript \
  -e 'on run argv' \
  -e 'tell application "Terminal" to do script (item 1 of argv)' \
  -e 'end run' \
  "$CMD" >/dev/null
echo "spawned: $BASE"
