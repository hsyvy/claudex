#!/bin/bash
# SessionEnd hook: log every session — including ones started directly in this
# project, bypassing the harness. /sweep reconciles the global ledger from this.
set -uo pipefail
INPUT="$(cat)"
DIR="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
SESSION="$(echo "$INPUT" | jq -r '.session_id // .thread_id // .conversation_id // "unknown"' 2>/dev/null)"
DIRTY="false"
if git -C "$DIR" rev-parse --git-dir >/dev/null 2>&1; then
  # porcelain catches untracked files too; non-repos stay "false"
  [ -n "$(git -C "$DIR" status --porcelain 2>/dev/null)" ] && DIRTY="true"
fi
LAST="$(git -C "$DIR" log -1 --format='%h' 2>/dev/null || echo none)"
mkdir -p "$DIR/.claude/state"
printf '{"ts":"%s","session_id":"%s","dirty":%s,"last_commit":"%s"}\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$SESSION" "$DIRTY" "$LAST" >> "$DIR/.claude/state/sessions.jsonl"
exit 0
