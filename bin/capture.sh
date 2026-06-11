#!/bin/bash
# capture.sh — one scheduled capture cycle. Runs every poller, then:
#   intake_mode: auto    → spawn one claudex user-task session per new item
#   intake_mode: suggest → notify once per batch of new items
# Runs headless from launchd (com.claudex.capture). Writes ONLY inbox/;
# in auto mode it spawns the interactive sessions that own everything else.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

count_new() { grep -El '^status: new$' "$ROOT"/inbox/*.md 2>/dev/null | wc -l | tr -d ' '; }

BEFORE="$(count_new)"
"$ROOT/bin/poll-reminders.sh" || true
# future pollers (github issues, …) chain here, each guarded with "|| true"
AFTER="$(count_new)"

MODE="$(grep -E '^intake_mode:' "$ROOT/policies.md" 2>/dev/null | head -1 | awk '{print $2}')"
SPAWNED=0
if [ "$MODE" = "auto" ]; then
  for f in "$ROOT"/inbox/*.md; do
    [ -f "$f" ] || continue
    grep -q '^status: new$' "$f" || continue
    FIRST="$(sed -n '6p' "$f" | head -c 80)"
    if "$ROOT/bin/spawn-session.sh" "$f" >/dev/null 2>&1; then
      sed -i '' 's/^status: new$/status: spawned/' "$f"
      SPAWNED=$((SPAWNED + 1))
      "$ROOT/bin/notify.sh" "claudex" "session spawned for: $FIRST" || true
    else
      "$ROOT/bin/notify.sh" "claudex" "spawn FAILED (kept as new): $FIRST" || true
    fi
  done
elif [ "$AFTER" -gt "$BEFORE" ]; then
  "$ROOT/bin/notify.sh" "claudex" "$((AFTER - BEFORE)) new inbox item(s) — /inbox to triage" || true
fi

echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) capture: mode=${MODE:-suggest} spawned=$SPAWNED new_pending=$(count_new)"
