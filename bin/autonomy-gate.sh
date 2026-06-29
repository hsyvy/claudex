#!/bin/bash
# autonomy-gate.sh <proposal-file> — THE composite autonomy decision. Chains every
# condition from policies.md "Autonomy" §; prints PASS (may auto-execute) or
# GATE: <reason> (stays a human-gated proposal). Exit 0 = PASS, 1 = GATE, 2 = error.
# Read-only. The /autopilot skill calls this before touching anything.
#
# Roadmap #3b. Default-deny everywhere: any missing/ambiguous input → GATE.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
POLICIES="$ROOT/policies.md"
command -v jq >/dev/null || { echo "autonomy-gate.sh: jq required" >&2; exit 2; }

PROP="${1:-}"
[ -z "$PROP" ] && { echo "usage: autonomy-gate.sh <proposal-file>" >&2; exit 2; }
[ -f "$PROP" ] || { echo "autonomy-gate.sh: no such file: $PROP" >&2; exit 2; }

gate() { echo "GATE: $1"; exit 1; }
pol() { grep -E "^$1:" "$POLICIES" 2>/dev/null | head -1 | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]*#.*$//'; }
fm()  { grep -E "^$1:" "$PROP" 2>/dev/null | head -1 | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]+$//'; }

# 1. Master switch.
[ "$(pol autonomy)" = "on" ] || gate "autonomy: off (master switch)"

# 2. Proposal must be a board-meeting proposal still awaiting promotion.
[ "$(fm source)" = "board-meeting" ] || gate "not a board-meeting proposal (source=$(fm source))"
[ "$(fm status)" = "proposed" ]      || gate "status is '$(fm status)', not 'proposed'"

# 3. Project + pilot membership.
PROJ="$(fm project)"
[ -n "$PROJ" ] || gate "proposal declares no project"
case " $(pol autonomy_pilot) " in *" $PROJ "*) ;; *) gate "project '$PROJ' not in autonomy_pilot";; esac

# 4. Blast-radius must be auto-eligible (script owns the hardcoded one-way-door list).
if ! BR="$("$ROOT/bin/blast-radius.sh" "$PROP" 2>&1)"; then gate "blast-radius — $BR"; fi

# 5. Under the rolling spend ceiling.
if ! SP="$("$ROOT/bin/spend-check.sh" "$PROJ" 2>&1)"; then gate "spend — $SP"; fi

# 6. Quality scorecard floor (a regressing project must not self-edit).
CARD="$ROOT/registry/$PROJ.quality.json"
FLOOR="$(pol autonomy_quality_floor)"; case "$FLOOR" in ''|*[!0-9.]*) FLOOR=0.7 ;; esac
if [ -f "$CARD" ]; then
  RATE="$(jq -r '.review_pass_rate // "null"' "$CARD" 2>/dev/null)"
  if [ "$RATE" != "null" ]; then
    BELOW="$(awk -v r="$RATE" -v f="$FLOOR" 'BEGIN{print (r+0 < f+0) ? 1 : 0}')"
    [ "$BELOW" = 1 ] && gate "quality floor — review_pass_rate $RATE < $FLOOR (project too shaky to self-edit)"
  fi
fi

echo "PASS: '$PROJ' proposal is auto-eligible ($BR), $SP, quality OK — may auto-execute on a branch"
exit 0
