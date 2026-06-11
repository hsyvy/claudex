#!/bin/bash
# inbox.sh — universal capture: write one item into inbox/ from argv or stdin.
# Every intake channel (clx alias, Shortcuts, pollers) funnels through here.
# Capture only ever ADDS files — triage/moves belong to the interactive CEO
# session (single-writer rule 6).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

SOURCE="cli"; NOTIFY=no
while [ $# -gt 0 ]; do
  case "$1" in
    --source) SOURCE="${2:?--source needs a value}"; shift 2 ;;
    --notify) NOTIFY=yes; shift ;;
    --) shift; break ;;
    *) break ;;
  esac
done

TEXT="${*:-}"
[ -z "$TEXT" ] && [ ! -t 0 ] && TEXT="$(cat)"
if [ -z "$(printf '%s' "$TEXT" | tr -d '[:space:]')" ]; then
  echo "inbox.sh: refusing empty item" >&2
  exit 1
fi

SOURCE="$(printf '%s' "$SOURCE" | tr -cd 'a-z0-9-')"
[ -z "$SOURCE" ] && SOURCE="unknown"

mkdir -p "$ROOT/inbox/processed"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
F="$ROOT/inbox/${TS}-${SOURCE}-$$${RANDOM}.md"
while [ -e "$F" ]; do F="$ROOT/inbox/${TS}-${SOURCE}-$$${RANDOM}.md"; done

{
  echo "---"
  echo "source: $SOURCE"
  echo "captured: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "status: new"
  echo "---"
  printf '%s\n' "$TEXT"
} > "$F"

echo "$F"
[ "$NOTIFY" = yes ] && "$ROOT/bin/notify.sh" "claudex inbox" "captured: $(printf '%s' "$TEXT" | head -c 80)" >/dev/null 2>&1
exit 0
