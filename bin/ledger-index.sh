#!/bin/bash
# ledger-index.sh — regenerate ledger/INDEX.md from ledger/tasks/*.md
# (all non-done tasks). Deterministic, so any session can run it safely
# after a locked mutation; replaces hand-editing the INDEX.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Optional output path (default: the real INDEX). claudex-validate.sh passes a
# temp path to compare against truth without mutating the committed INDEX.
OUT="${1:-$ROOT/ledger/INDEX.md}"

fm() { grep -E "^$2:" "$1" 2>/dev/null | head -1 | sed "s/^$2:[[:space:]]*//"; }

TMP="$(mktemp)"
{
  echo "# Active tasks (everything except done)"
  echo ""
  echo "| id | project | status | title |"
  echo "|---|---|---|---|"
} > "$TMP"

ROWS=0
for f in $(ls "$ROOT/ledger/tasks"/T-*.md 2>/dev/null | sort); do
  [ -f "$f" ] || continue
  status="$(fm "$f" status)"
  [ "$status" = "done" ] && continue
  title="$(fm "$f" title)"
  [ -z "$title" ] && title="$(grep -m1 '^# ' "$f" | sed 's/^# //')"
  echo "| $(fm "$f" id) | $(fm "$f" project) | $status | $title |" >> "$TMP"
  ROWS=$((ROWS+1))
done
[ "$ROWS" -eq 0 ] && echo "" >> "$TMP" && echo "*No open tasks.*" >> "$TMP"

mv "$TMP" "$OUT"
