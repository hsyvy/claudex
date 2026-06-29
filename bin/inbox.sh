#!/bin/bash
# inbox.sh — universal capture: write one item into inbox/ from argv or stdin.
# Every intake channel (clx alias, Shortcuts, pollers) funnels through here.
# Capture only ever ADDS files — triage/moves belong to the interactive CEO
# session (single-writer rule 6).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

SOURCE="cli"; NOTIFY=no; PROJECT=""; STATUS="new"
while [ $# -gt 0 ]; do
  case "$1" in
    --source) SOURCE="${2:?--source needs a value}"; shift 2 ;;
    --project) PROJECT="${2:-}"; shift 2 ;;
    --status) STATUS="${2:?--status needs a value}"; shift 2 ;;
    --notify) NOTIFY=yes; shift ;;
    --) shift; break ;;
    *) break ;;
  esac
done

# Default status is `new` — the only status capture.sh auto-spawns. Self-generated
# items (e.g. /board-meeting proposals: --status proposed) MUST NOT be `new`, so they
# stay inert in inbox/ until a human promotes them via /inbox (proposals never
# auto-execute). Sanitize to a bare lowercase token.
STATUS="$(printf '%s' "$STATUS" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-')"
[ -z "$STATUS" ] && STATUS="new"

TEXT="${*:-}"
[ -z "$TEXT" ] && [ ! -t 0 ] && TEXT="$(cat)"
if [ -z "$(printf '%s' "$TEXT" | tr -d '[:space:]')" ]; then
  echo "inbox.sh: refusing empty item" >&2
  exit 1
fi

SOURCE="$(printf '%s' "$SOURCE" | tr -cd 'a-z0-9-')"
[ -z "$SOURCE" ] && SOURCE="unknown"

# Title + filename slug from the first non-blank line, so the filename and the
# /user-task invocation say what the item is about. Strip a leading markdown
# bullet/heading/checkbox first. The trailing 4 digits remain the id fragment
# used by "answer <id>:" routeback, so a missing/empty slug is harmless.
TITLE_LINE="$(printf '%s\n' "$TEXT" | awk 'NF{print; exit}' \
  | sed -E 's/^[[:space:]]*([-*>#]+[[:space:]]*)+//; s/^\[[ xX]\][[:space:]]*//; s/[[:space:]]+$//')"
TITLE="$(printf '%s' "$TITLE_LINE" | cut -c1-80)"
SLUG="$(printf '%s' "$TITLE_LINE" | tr '[:upper:]' '[:lower:]' \
  | tr -cs 'a-z0-9' '-' | cut -c1-40 | sed -E 's/^-+//; s/-+$//')"

# Optional routing hint (e.g. an Obsidian note's `project:` frontmatter): its own
# filename segment + `project:` frontmatter. Unvalidated — triage/user-task still
# confirms routing; this only makes the item self-describing.
PROJECT="$(printf '%s' "$PROJECT" | tr -d '\n' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
PROJSLUG="$(printf '%s' "$PROJECT" | tr '[:upper:]' '[:lower:]' \
  | tr -cs 'a-z0-9' '-' | cut -c1-30 | sed -E 's/^-+//; s/-+$//')"

mkdir -p "$ROOT/inbox/processed"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
STEM="${TS}-${SOURCE}${PROJSLUG:+-$PROJSLUG}${SLUG:+-$SLUG}"
F="$ROOT/inbox/${STEM}-$(printf '%04d' "$((RANDOM % 10000))").md"
while [ -e "$F" ]; do F="$ROOT/inbox/${STEM}-$(printf '%04d' "$((RANDOM % 10000))").md"; done

{
  echo "---"
  echo "source: $SOURCE"
  echo "captured: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  [ -n "$PROJECT" ] && echo "project: $PROJECT"
  [ -n "$TITLE" ] && echo "title: $TITLE"
  echo "status: $STATUS"
  echo "---"
  printf '%s\n' "$TEXT"
} > "$F"

echo "$F"
[ "$NOTIFY" = yes ] && "$ROOT/bin/notify.sh" "claudex inbox" "captured: $(printf '%s' "$TEXT" | head -c 80)" >/dev/null 2>&1
exit 0
