#!/bin/bash
# spawn-session.sh — open a new interactive claudex session in Terminal for
# ONE inbox item (user task) and auto-submit its /user-task prompt.
# Used by capture.sh when policies.md intake_mode is "auto". The spawned
# session runs with bypassPermissions: it is trusted harness infrastructure,
# same trust level as any interactive claudex session.
#
# Mechanism: a generated .command file opened with `open -a Terminal` —
# Terminal executes it in a new window via LaunchServices. No AppleEvents,
# so it works from launchd without Automation (TCC) grants, which is where
# the osascript `do script` approach failed (-1712/-1743 from background).
# CLAUDEX_SPAWN_CMD overrides the binary for tests (default: claude).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ITEM="${1:?usage: spawn-session.sh <inbox-item-file>}"
BASE="$(basename "$ITEM")"
[ -f "$ROOT/inbox/$BASE" ] || { echo "spawn-session.sh: no such inbox item: $BASE" >&2; exit 1; }

TARGET="$(grep -E '^spawn_target:' "$ROOT/policies.md" 2>/dev/null | head -1 | awk '{print $2}')"
TARGET="${CLAUDEX_SPAWN_TARGET:-${TARGET:-terminal}}"

if [ "$TARGET" = "desktop" ]; then
  # Claude Desktop app: claude://code/new opens a NEW Code session in the
  # given folder with the prompt PREFILLED — the platform requires a human
  # tap to start it (anti-injection), so desktop mode is gated, not zero-touch.
  command -v jq >/dev/null || { echo "spawn-session.sh: jq required for desktop target" >&2; exit 1; }
  Q="$(jq -rn --arg s "/user-task $BASE" '$s|@uri')"
  F="$(jq -rn --arg s "$ROOT" '$s|@uri')"
  open "claude://code/new?q=$Q&folder=$F"
  echo "spawned (desktop, awaiting your tap): $BASE"
  exit 0
fi

# Terminal target: a generated .command opened via LaunchServices — fully
# automatic, no AppleEvents/TCC, works from launchd.
# Resolve claude at generation time when possible — launchd-spawned Terminal
# shells can have a thin PATH; the literal name stays as fallback.
BIN="${CLAUDEX_SPAWN_CMD:-$(command -v claude 2>/dev/null || echo claude)}"
mkdir -p "$ROOT/.locks/spawn"
RUN="$ROOT/.locks/spawn/$BASE.command"
cat > "$RUN" <<EOF
#!/bin/bash
cd '$ROOT'
echo "── claudex user-task session ──"
echo "   cwd : \$(pwd)"
echo "   item: inbox/$BASE"
exec $BIN --permission-mode bypassPermissions "/user-task $BASE"
EOF
chmod +x "$RUN"

open -a Terminal "$RUN"
echo "spawned: $BASE"
