#!/bin/bash
# spawn-session.sh — open a new interactive claudex session for ONE inbox item
# (user task) and auto-submit its /user-task prompt. Used by capture.sh when
# policies.md intake_mode is "auto". The spawned session runs with
# bypassPermissions: trusted harness infrastructure, same trust level as any
# interactive claudex session. Flips the item new → spawned on a successful
# spawn (atomic with the spawn, so the session reads the right status).
#
# spawn_target (policies.md, or CLAUDEX_SPAWN_TARGET):
#   terminal — generated .command opened with `open -a Terminal` (LaunchServices,
#     no AppleEvents/TCC; works from launchd where osascript `do script` fails
#     with -1712/-1743). Fully automatic.
#   desktop  — claude://code/new stages the session in the Claude app, then
#     bin/desktop-finish.sh drives the trust gate + Return via cua-driver so it
#     auto-starts with no tap. Falls back to "staged, tap to run" if the UI
#     can't be driven (different Space, cua-driver missing, etc.).
# CLAUDEX_SPAWN_CMD overrides the binary for tests (default: claude).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ITEM="${1:?usage: spawn-session.sh <inbox-item-file>}"
BASE="$(basename "$ITEM")"
[ -f "$ROOT/inbox/$BASE" ] || { echo "spawn-session.sh: no such inbox item: $BASE" >&2; exit 1; }

mark_spawned() { sed -i '' 's/^status: new$/status: spawned/' "$ROOT/inbox/$BASE"; }

TARGET="$(grep -E '^spawn_target:' "$ROOT/policies.md" 2>/dev/null | head -1 | awk '{print $2}')"
TARGET="${CLAUDEX_SPAWN_TARGET:-${TARGET:-terminal}}"

if [ "$TARGET" = "desktop" ]; then
  command -v jq >/dev/null || { echo "spawn-session.sh: jq required for desktop target" >&2; exit 1; }
  Q="$(jq -rn --arg s "/user-task $BASE" '$s|@uri')"
  F="$(jq -rn --arg s "$ROOT" '$s|@uri')"
  open "claude://code/new?q=$Q&folder=$F" || {   # stages composer behind the trust gate
    echo "spawn-session.sh: claude:// scheme not registered (is the Claude app installed?)" >&2
    exit 1; }
  mark_spawned
  # desktop-finish.sh drives the trust gate + Return via cua-driver. Branch on
  # its exit code so the notification never lies: only exit 3 means a manual tap
  # is still needed; exit 2 means it was already submitted (don't re-enter).
  rc=0; "$ROOT/bin/desktop-finish.sh" "$BASE" || rc=$?
  case "$rc" in
    0) echo "spawned (desktop, auto-started): $BASE" ;;
    2) echo "submitted to Claude app, verifying — do NOT tap Enter: $BASE" ;;
    *) echo "staged in Claude app — tap Trust + Enter to start: $BASE" ;;
  esac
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
mark_spawned
echo "spawned (terminal): $BASE"
