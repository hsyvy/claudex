#!/bin/bash
# spawn-session.sh — open a new interactive claudex session for ONE inbox item
# (user task). Some targets auto-submit; codex-desktop intentionally stages the
# composer for manual Enter. Used by capture.sh when policies.md intake_mode is
# "auto". The spawned session runs with bypassPermissions: trusted harness
# infrastructure, same trust level as any interactive claudex session. Flips the
# item new → spawned on a successful spawn (atomic with the spawn, so the session
# reads the right status).
#
# spawn_target (policies.md, or CLAUDEX_SPAWN_TARGET):
#   desktop  — claude://code/new opens the session in the Claude app with the
#     /user-task prompt prefilled and rooted in claudex. Before opening, we sync
#     Claude's external deeplink workspace trust, then bin/desktop-enter.sh sends
#     Return with the Swift AX helper.
#   codex-desktop — codex://new opens the Codex app with the $user-task prompt
#     prefilled and rooted in claudex. It intentionally leaves the composer
#     staged for a human Enter.
#   terminal — generated .command opened with `open -a Terminal` (LaunchServices,
#     no AppleEvents/TCC; works from launchd where osascript `do script` fails
#     with -1712/-1743). Fully automatic, zero-tap, any Space.
#   codex-terminal — same Terminal strategy, but starts Codex in this repo and
#     explicitly invokes the shared $user-task skill.
# CLAUDEX_SPAWN_CMD overrides the binary for tests (default: claude).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ITEM="${1:?usage: spawn-session.sh <inbox-item-file>}"
BASE="$(basename "$ITEM")"
[ -f "$ROOT/inbox/$BASE" ] || { echo "spawn-session.sh: no such inbox item: $BASE" >&2; exit 1; }

# Flip status new -> spawned; a non-'new' item is left untouched (old sed no-op semantics).
mark_spawned() {
  if [ "$("$ROOT/bin/claudex-data" fm get "$ROOT/inbox/$BASE" status)" = "new" ]; then
    "$ROOT/bin/claudex-data" fm set "$ROOT/inbox/$BASE" status spawned
  fi
}

TARGET="$("$ROOT/bin/claudex-data" config get "$ROOT/policies.md" spawn_target 2>/dev/null)"
TARGET="${CLAUDEX_SPAWN_TARGET:-${TARGET:-terminal}}"

if [ "$TARGET" = "desktop" ]; then
  command -v jq >/dev/null || { echo "spawn-session.sh: jq required for desktop target" >&2; exit 1; }
  Q="$(jq -rn --arg s "/user-task $BASE" '$s|@uri')"
  URL="claude://code/new?q=$Q"
  if [ "${CLAUDEX_DESKTOP_WITHOUT_FOLDER:-0}" != "1" ]; then
    if [ "${CLAUDEX_DESKTOP_SYNC_TRUST:-1}" = "1" ]; then
      "$ROOT/bin/trust-claude-code-workspace.sh" "$ROOT" \
        >/tmp/claudex-trust-workspace.out 2>/tmp/claudex-trust-workspace.err || {
        echo "spawn-session.sh: warning: could not sync Claude workspace trust; folder deeplink may prompt" >&2
      }
    fi
    F="$(jq -rn --arg s "$ROOT" '$s|@uri')"
    URL="$URL&folder=$F"
  fi
  open "$URL" || {   # opens the session in the Claude app, prompt prefilled
    echo "spawn-session.sh: claude:// scheme not registered (is the Claude app installed?)" >&2
    exit 1; }
  mark_spawned
  rc=0; "$ROOT/bin/desktop-enter.sh" "$BASE" || rc=$?
  case "$rc" in
    0) echo "spawned (desktop, auto-enter verified): $BASE" ;;
    2) echo "Return sent to Claude app, but start was not verified: $BASE" ;;
    *) echo "opened in Claude app — press Enter to start: $BASE" ;;
  esac
  exit 0
fi

if [ "$TARGET" = "codex-desktop" ]; then
  command -v jq >/dev/null || { echo "spawn-session.sh: jq required for codex-desktop target" >&2; exit 1; }
  Q="$(jq -rn --arg s "\$user-task $BASE" '$s|@uri')"
  P="$(jq -rn --arg s "$ROOT" '$s|@uri')"
  URL="codex://new?prompt=$Q&path=$P"
  open "$URL" || {
    echo "spawn-session.sh: codex:// scheme not registered (is the Codex app installed?)" >&2
    exit 1; }
  mark_spawned
  echo "spawned (codex-desktop, manual-enter): $BASE"
  exit 0
fi

if [ "$TARGET" = "codex-terminal" ]; then
  BIN="${CLAUDEX_SPAWN_CMD:-$(command -v codex 2>/dev/null || echo codex)}"
  mkdir -p "$ROOT/.locks/spawn"
  RUN="$ROOT/.locks/spawn/$BASE.command"
  cat > "$RUN" <<EOF
#!/bin/bash
cd '$ROOT'
echo "── claudex Codex user-task session ──"
echo "   cwd : \$(pwd)"
echo "   item: inbox/$BASE"
exec $BIN --cd '$ROOT' --sandbox workspace-write --ask-for-approval never '\$user-task $BASE'
EOF
  chmod +x "$RUN"

  open -a Terminal "$RUN"
  mark_spawned
  echo "spawned (codex-terminal): $BASE"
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
