#!/bin/bash
# claudex-resolve.sh — pure two-tier resolution of a dispatch outcome.
#
# Tier 1 (the run ENVELOPE) decides liveness and is terminal; Tier 2 (the worker
# RECEIPT at .agent-state/claudex/result.json or .claude/state/result.json)
# only refines a live-and-clean run. A
# receipt can never override a Tier-1 failure. This script has NO side effects,
# so the acceptance triplet (clean / crashed / stale receipt) is unit-testable
# offline. Spec: docs/claudex-core.md §4–§5.
#
# usage: claudex-resolve.sh --rc N --turns N --is-error BOOL --session ID --proj PATH --qdelta N
# prints: {status, outcome, reason, retryable, summary, evidence, questions}
set -uo pipefail
RC=0; TURNS=""; ISERR="false"; SESSION=""; PROJ=""; QDELTA=0
while [ $# -gt 0 ]; do
  case "$1" in
    --rc)       RC="$2"; shift 2;;
    --turns)    TURNS="$2"; shift 2;;
    --is-error) ISERR="$2"; shift 2;;
    --session)  SESSION="$2"; shift 2;;
    --proj)     PROJ="$2"; shift 2;;
    --qdelta)   QDELTA="$2"; shift 2;;
    *) echo "claudex-resolve.sh: unknown arg '$1'" >&2; exit 2;;
  esac
done
command -v jq >/dev/null || { echo "claudex-resolve.sh: jq required" >&2; exit 2; }

emit() { # status outcome reason retryable summary evidence-json questions-json
  jq -n --arg s "$1" --arg o "$2" --arg r "$3" --argjson ret "$4" \
        --arg sum "$5" --argjson ev "$6" --argjson q "$7" \
        '{status:$s, outcome:$o, reason:$r, retryable:$ret, summary:$sum, evidence:$ev, questions:$q}'
}

# DID_RUN: a real run reports >= 1 turn. Missing/non-numeric => never ran.
didrun=false
case "$TURNS" in
  ''|*[!0-9]*) ;;
  *) [ "$TURNS" -ge 1 ] && didrun=true;;
esac

# ── Tier 1: liveness (terminal; a receipt cannot override) ──
if [ "$RC" = "124" ]; then
  emit stalled timeout "dispatch timed out" false "" "[]" "[]"; exit 0
fi
if [ "$didrun" != true ]; then
  emit failed no_run "dispatch never ran — 0 turns" true "" "[]" "[]"; exit 0
fi
if [ "$ISERR" = "true" ] || [ "$RC" != "0" ]; then
  emit failed run_error "run errored (rc=$RC, is_error=$ISERR)" true "" "[]" "[]"; exit 0
fi

# ── Tier 2: live & clean → consult the receipt (staleness-guarded by session id) ──
RECEIPT="$PROJ/.agent-state/claudex/result.json"
[ -f "$RECEIPT" ] || RECEIPT="$PROJ/.claude/state/result.json"
valid=false
if [ -n "$PROJ" ] && [ -f "$RECEIPT" ] && jq -e . "$RECEIPT" >/dev/null 2>&1; then
  # Freshness is guaranteed upstream by dispatch's pre-run delete + the
  # per-project dispatch lock, so a receipt present here belongs to THIS run.
  # session_id is an optional extra cross-check: trust a receipt that omits it,
  # reject only an explicit mismatch (a leaked/foreign file).
  rsid="$(jq -r '.session_id // ""' "$RECEIPT")"
  if [ -z "$rsid" ] || [ "$rsid" = "$SESSION" ]; then valid=true; fi
fi

if [ "$valid" = true ]; then
  o="$(jq -r '.outcome // ""' "$RECEIPT")"
  sum="$(jq -r '.summary // ""' "$RECEIPT")"
  ev="$(jq -c '.evidence // []' "$RECEIPT")"
  q="$(jq -c '.questions // []' "$RECEIPT")"
  case "$o" in
    review_ready)        emit review              review_ready        ""                                        false "$sum" "$ev" "[]";;
    done_no_code)        emit review              done_no_code        ""                                        false "$sum" "$ev" "[]";;
    blocked_needs_input) emit blocked-needs-input blocked_needs_input ""                                        false "$sum" "[]" "$q";;
    failed_retryable)    emit failed              failed_retryable    "worker reported retryable failure"       true  "$sum" "[]" "[]";;
    failed_terminal)     emit failed              failed_terminal     "worker reported terminal failure"        false "$sum" "[]" "[]";;
    *)                   emit review              receipt_invalid     "unknown receipt outcome '$o'"            false "$sum" "[]" "[]";;
  esac
  exit 0
fi

# No valid receipt → degrade to today's envelope-only behaviour.
if [ "$QDELTA" -gt 0 ] 2>/dev/null; then
  emit blocked-needs-input blocked_needs_input_legacy "new QUESTIONS.md entry (no receipt)" false "" "[]" "[]"; exit 0
fi
emit review no_receipt "clean run, no receipt emitted" false "" "[]" "[]"
