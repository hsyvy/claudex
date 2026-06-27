#!/bin/bash
# PostToolUse(Bash) hook: after a `git commit` that actually moved HEAD, append
# the commit to CHANGELOG.agent.md. Deterministic ground truth — survives even
# when the model forgets everything. The HEAD-hash comparison means failed
# commits and lookalike commands (grep "git commit", git log --grep) never log.
set -uo pipefail
INPUT="$(cat)"
CMD="$(echo "$INPUT" | jq -r '.tool_input.command // .tool_input.cmd // .input.command // .command // empty' 2>/dev/null)"
if [ -n "$CMD" ]; then
  echo "$CMD" | grep -Eq '(^|[;&|[:space:]])git[[:space:]]+commit' || exit 0
fi

DIR="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
HEAD="$(git -C "$DIR" rev-parse --short HEAD 2>/dev/null)" || exit 0
STATE="$DIR/.claude/state"
mkdir -p "$STATE"
LAST="$(cat "$STATE/changelog-last-hash" 2>/dev/null || true)"
[ "$HEAD" = "$LAST" ] && exit 0   # no new commit — nothing to log

SESSION="$(echo "$INPUT" | jq -r '.session_id // .thread_id // .conversation_id // "unknown"' 2>/dev/null)"
LINE="$(git -C "$DIR" log -1 --format='%h %s')"
printf '## %s — session %s\n- %s\n\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$SESSION" "$LINE" >> "$DIR/CHANGELOG.agent.md"
echo "$HEAD" > "$STATE/changelog-last-hash"
exit 0
