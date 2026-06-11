#!/bin/bash
# inbox-status.sh — SessionStart hook: surface inbox state in context.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UNTRIAGED="$(grep -El '^status: (new|parked)$' "$ROOT"/inbox/*.md 2>/dev/null | wc -l | tr -d ' ')"
INFLIGHT="$(grep -El '^status: (spawned|active)$' "$ROOT"/inbox/*.md 2>/dev/null | wc -l | tr -d ' ')"
MSG=""
[ "${UNTRIAGED:-0}" -gt 0 ] && MSG="INBOX: $UNTRIAGED untriaged item(s) — run /inbox to triage."
[ "${INFLIGHT:-0}" -gt 0 ] && MSG="$MSG INBOX: $INFLIGHT user task(s) owned by spawned sessions (leave them alone unless /sweep flags them stale)."
[ -n "$MSG" ] && echo "$MSG"
exit 0
