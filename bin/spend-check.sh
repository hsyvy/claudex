#!/bin/bash
# spend-check.sh <project> — is a project under its rolling autonomous-spend
# ceiling? Reads the ceiling + window from policies.md and the actual spend from
# the append-only event log (run_usage.cost_usd). Prints a verdict; exits
# 0 (OK, under ceiling) / 1 (BREACH, at/over) / 2 (usage/error).
#
# Roadmap #3: the runaway-spend backstop for the autonomy dial. The executor must
# call this and refuse to auto-run a project that is BREACH. Read-only.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EVENTS="$ROOT/ledger/events.jsonl"
POLICIES="$ROOT/policies.md"
command -v jq >/dev/null || { echo "spend-check.sh: jq required" >&2; exit 2; }

PROJECT="${1:-}"
[ -z "$PROJECT" ] && { echo "usage: spend-check.sh <project>" >&2; exit 2; }

# Flat greppable keys from the policies yaml block (robust over a YAML parser).
CEIL="$(grep -E '^autonomy_spend_ceiling_usd:' "$POLICIES" 2>/dev/null | head -1 | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]*#.*$//')"
WIN="$(grep -E '^autonomy_spend_window_hours:' "$POLICIES" 2>/dev/null | head -1 | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]*#.*$//')"
# Defaults if absent/malformed.
case "$CEIL" in ''|*[!0-9.]*) CEIL=10 ;; esac
case "$WIN"  in ''|*[!0-9]*)  WIN=24 ;; esac

# Window cutoff (BSD date on macOS; GNU fallback).
CUTOFF="$(date -u -v-"${WIN}"H +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
  || date -u -d "-${WIN} hours" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)"
[ -z "$CUTOFF" ] && { echo "spend-check.sh: cannot compute window cutoff" >&2; exit 2; }

SPENT=0
if [ -f "$EVENTS" ]; then
  SPENT="$(jq -r --arg p "$PROJECT" --arg cut "$CUTOFF" '
    select(.event=="run_usage" and .project==$p and .ts >= $cut) | .cost_usd // 0 | numbers
  ' "$EVENTS" | jq -s 'add // 0')"
fi

# Compare with awk (float-safe; bash has no float arithmetic).
BREACH="$(awk -v s="$SPENT" -v c="$CEIL" 'BEGIN{print (s+0 >= c+0) ? 1 : 0}')"
SPENT_FMT="$(awk -v s="$SPENT" 'BEGIN{printf "%.2f", s+0}')"

if [ "$BREACH" = 1 ]; then
  echo "BREACH: $PROJECT spent \$$SPENT_FMT of \$$CEIL ceiling in last ${WIN}h"
  exit 1
fi
echo "OK: $PROJECT spent \$$SPENT_FMT of \$$CEIL ceiling in last ${WIN}h"
exit 0
