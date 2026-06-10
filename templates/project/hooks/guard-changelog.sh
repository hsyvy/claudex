#!/bin/bash
# PreToolUse(Edit|Write) hook: CHANGELOG.agent.md is append-only — only the
# append-changelog.sh hook may touch it. Exit 2 blocks the tool call.
set -uo pipefail
INPUT="$(cat)"
FILE="$(echo "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)"
case "$FILE" in
  *CHANGELOG.agent.md)
    echo "CHANGELOG.agent.md is append-only and written by a hook; never edit it directly." >&2
    exit 2 ;;
esac
exit 0
