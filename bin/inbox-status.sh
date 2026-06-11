#!/bin/bash
# inbox-status.sh — SessionStart hook: surface untriaged inbox items in context.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
N="$(find "$ROOT/inbox" -maxdepth 1 -name '*.md' 2>/dev/null | wc -l | tr -d ' ')"
[ "${N:-0}" -gt 0 ] && echo "INBOX: $N untriaged item(s) in inbox/ — run /inbox to triage."
exit 0
