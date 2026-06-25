#!/bin/bash
# notify.sh <title> <message> — macOS notification (per policies.md: osascript only).
# Text is passed via argv, not interpolated into the AppleScript, so quotes and
# backslashes in messages cannot break it.
set -euo pipefail
TITLE="${1:-claudex}"
MSG="${2:-}"
osascript \
  -e 'on run argv' \
  -e 'display notification (item 1 of argv) with title (item 2 of argv)' \
  -e 'end run' \
  "$MSG" "claudex: $TITLE" 2>/dev/null || true
