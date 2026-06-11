#!/bin/bash
# capture.sh — one scheduled capture cycle: run every poller, notify if
# anything new landed. Runs headless from launchd (com.claudex.capture);
# writes ONLY inbox/ (single-writer rule 6).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

count() { find "$ROOT/inbox" -maxdepth 1 -name '*.md' 2>/dev/null | wc -l | tr -d ' '; }

BEFORE="$(count)"
"$ROOT/bin/poll-reminders.sh" || true
# future pollers (github issues, …) chain here, each guarded with "|| true"
AFTER="$(count)"

NEW=$((AFTER - BEFORE))
if [ "$NEW" -gt 0 ]; then
  "$ROOT/bin/notify.sh" "claudex" "$NEW new inbox item(s) — /inbox to triage" || true
fi
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) capture: $NEW new, $AFTER pending"
