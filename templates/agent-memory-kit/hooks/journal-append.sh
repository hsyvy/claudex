#!/usr/bin/env bash
# journal-append.sh — the journal writer. Hook-written truth, NEVER model-appended
# (sessions crash, compact, and forget; a hook does not). Appends ONE atomic JSONL
# line to <repo>/.agent-memory/journal/YYYY-MM.jsonl.
#
# Wire as a hook (see kit README.md). Two event shapes, selected by $1:
#
#   journal-append.sh commit        PostToolUse(Bash) — log a commit that moved HEAD
#   journal-append.sh session_end   SessionEnd/Stop   — log how the session ended
#
# Reads the hook JSON payload on stdin. Pure bash + standard Unix; no jq.
set -uo pipefail

EVENT="${1:-}"
INPUT="$(cat 2>/dev/null || true)"
DIR="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
MEM="$DIR/.agent-memory"
JDIR="$MEM/journal"

# Nothing to do if this repo was never initialised for memory.
[ -d "$MEM" ] || exit 0
mkdir -p "$JDIR"

TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
MONTH="$(date -u +%Y-%m)"
OUT="$JDIR/$MONTH.jsonl"

# Escape backslash and double-quote for safe embedding in a JSON string.
json_escape() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }

# Pull session_id out of the JSON payload without jq; default to "none".
session_id() {
  local s
  s="$(printf '%s' "$INPUT" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
  [ -n "$s" ] || s="$(printf '%s' "$INPUT" | sed -n 's/.*"thread_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
  [ -n "$s" ] || s="$(printf '%s' "$INPUT" | sed -n 's/.*"conversation_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
  json_escape "${s:-none}"
}

case "$EVENT" in
  commit)
    # Mirror append-changelog.sh: only log when HEAD actually moved. This guard —
    # not command parsing — is what stops failed commits and lookalike commands
    # (grep "git commit", git log --grep) from logging phantom entries.
    # --verify --quiet prints nothing on an unborn HEAD (a plain `rev-parse HEAD`
    # echoes "HEAD" to stdout AND fails, which would embed a newline in the value).
    HEAD="$(git -C "$DIR" rev-parse --verify --quiet HEAD 2>/dev/null || true)"
    [ -n "$HEAD" ] || exit 0
    STATE="$JDIR/.last-commit-hash"
    LAST="$(cat "$STATE" 2>/dev/null || true)"
    [ "$HEAD" = "$LAST" ] && exit 0
    SESSION="$(session_id)"
    SUMMARY="$(json_escape "$(git -C "$DIR" log -1 --format='%s' 2>/dev/null || echo '')")"
    printf '{"ts":"%s","event":"commit","session":"%s","commit":"%s","summary":"%s"}\n' \
      "$TS" "$SESSION" "$HEAD" "$SUMMARY" >> "$OUT"
    printf '%s' "$HEAD" > "$STATE"
    ;;
  session_end)
    SESSION="$(session_id)"
    DIRTY="false"
    if git -C "$DIR" rev-parse --git-dir >/dev/null 2>&1; then
      [ -n "$(git -C "$DIR" status --porcelain 2>/dev/null)" ] && DIRTY="true"
    fi
    # --verify --quiet, not a bare `rev-parse HEAD`: on an unborn HEAD the latter
    # prints "HEAD" to stdout *and* fails, so `|| echo none` would capture both and
    # embed a newline in last_commit, producing an invalid JSONL line.
    LAST_COMMIT="$(git -C "$DIR" rev-parse --verify --quiet HEAD 2>/dev/null || true)"
    LAST_COMMIT="${LAST_COMMIT:-none}"
    printf '{"ts":"%s","event":"session_end","session":"%s","dirty":%s,"last_commit":"%s"}\n' \
      "$TS" "$SESSION" "$DIRTY" "$LAST_COMMIT" >> "$OUT"
    ;;
  *)
    echo "journal-append: unknown event '${EVENT}' (want: commit | session_end)" >&2
    exit 1 ;;
esac
exit 0
