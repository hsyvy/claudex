#!/bin/bash
# auto-close-check.sh <T-NNNN> [--apply] — the review→done auto-close gate.
#
# A `review` task may close WITHOUT a per-task human approval only when every
# recorded gate is green AND nothing in the file signals a pending human call:
#   1. policies.md `autoclose: on` (master switch; default-deny when absent)
#   2. task status is `review`
#   3. last verifier verdict in ## Reviews is VERIFIED (required, always)
#   4. officer cto ⇒ a code-reviewer verdict exists; last one must be PASS
#      (any recorded code-reviewer/security-reviewer verdict: last one must
#       be PASS or an explicit "skipped")
#   5. no human-gate marker (NEEDS-HUMAN, human smoke/gate/test, on-device,
#      blocks done, pending-user, awaiting user, user play[-test]) in
#      ## Reviews / ## Outcome; a non-empty ## Open decision section always gates
#   6. any PR referenced in the task must be MERGED (checked live via `gh`);
#      `delivery: branch-pr` requires a PR URL to exist. "pending-merge" /
#      "awaiting merge" prose is a PR-hold, cleared by the live MERGED state —
#      not a hard gate.
#
# Prints PASS (may close) or GATE: <reason> (stays for the human). Exit 0 = PASS,
# 1 = GATE, 2 = error. Read-only unless --apply, which (on PASS) runs the guarded
# review→done transition, archives the task file, and regenerates the INDEX.
# Verification-not-claims (CLAUDE.md rule 3) is preserved: this closes only on
# verdicts the gates already recorded + live PR ground truth — never on a
# worker's say-so. Wired into /sweep step 1. Default-deny everywhere.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
POLICIES="$ROOT/policies.md"

TASK="${1:-}"
[ -z "$TASK" ] && { echo "usage: auto-close-check.sh <T-NNNN> [--apply]" >&2; exit 2; }
APPLY=0; [ "${2:-}" = "--apply" ] && APPLY=1
F="$ROOT/ledger/tasks/$TASK.md"
[ -f "$F" ] || { echo "auto-close-check.sh: no task file $F" >&2; exit 2; }

gate() { echo "GATE: $1"; exit 1; }
pol()  { grep -E "^$1:" "$POLICIES" 2>/dev/null | head -1 | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]*#.*$//; s/[[:space:]]+$//'; }
fm()   { grep -E "^$1:" "$F" 2>/dev/null | head -1 | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]+$//'; }
# Body of one "## <name>" section (excludes the heading, stops at the next "## ").
section() { awk -v h="## $1" 'index($0,h)==1{f=1;next} /^## /{f=0} f' "$F"; }

# 1. Master switch.
[ "$(pol autoclose)" = "on" ] || gate "autoclose: off (master switch)"

# 2. Only review tasks are close-out candidates.
CUR="$(fm status)"
[ "$CUR" = "review" ] || gate "status is '$CUR', not 'review'"

REVIEWS="$(section 'Reviews')"
[ -n "$REVIEWS" ] || gate "no ## Reviews section — gates never ran"

# 3. Verifier: required, and its LAST recorded verdict must be VERIFIED.
VLINE="$(printf '%s\n' "$REVIEWS" | grep -i 'verifier' | tail -1)"
[ -n "$VLINE" ] || gate "no verifier verdict recorded — run the verifier first"
printf '%s' "$VLINE" | grep -q 'VERIFIED' || gate "last verifier verdict is not VERIFIED"

# 4. Reviewer verdicts: last mention wins; must be PASS (or explicitly skipped).
check_reviewer() { # <label> <required:0|1>
  local line
  line="$(printf '%s\n' "$REVIEWS" | grep -i "$1" | tail -1)"
  if [ -z "$line" ]; then
    [ "$2" = 1 ] && gate "no $1 verdict recorded (required for this task)"
    return 0
  fi
  printf '%s' "$line" | grep -qiE 'PASS|skipped' || gate "last $1 verdict is not PASS"
}
REQ_CODE=0; [ "$(fm officer)" = "cto" ] && REQ_CODE=1
check_reviewer 'code-reviewer' "$REQ_CODE"
check_reviewer 'security-reviewer' 0

# 5. Human-gate markers — a pending human call always gates.
DECISION="$(section 'Open decision' | grep -vEi '^\s*(none|n/a)?\s*$' || true)"
[ -n "$DECISION" ] && gate "open decision on file — human call pending"
SCAN="$REVIEWS
$(section 'Outcome')"
# PR-merge holds ("awaiting user merge of PR #N", "pending-merge") are cleared by
# the live MERGED check in step 6, not by prose — strip them before marker scan.
SCAN="$(printf '%s' "$SCAN" | sed -E 's/[Aa]waiting ([a-z]+ )?merge[^.;]*//g; s/pending-merge//g')"
HIT="$(printf '%s' "$SCAN" | grep -oiE 'NEEDS-HUMAN|human (smoke|gate|test)|on-device|blocks done|pending[- ]user|awaiting user|user play' | head -1 || true)"
[ -n "$HIT" ] && gate "human-gate marker in Reviews/Outcome ('$HIT')"

# 6. PR ground truth: any referenced PR must be MERGED; branch-pr delivery
#    requires one to exist. Live check — stale "pending-merge" prose can't hold
#    a merged PR hostage, and a still-open PR can't be closed over.
PR="$(grep -oE 'https://github\.com/[^/ )]+/[^/ )]+/pull/[0-9]+' "$F" | head -1 || true)"
if [ -z "$PR" ]; then
  [ "$(fm delivery)" = "branch-pr" ] && gate "delivery is branch-pr but no PR URL found in the task"
else
  command -v gh >/dev/null || gate "PR $PR referenced but gh is unavailable to verify merge state"
  STATE="$(gh pr view "$PR" --json state -q .state 2>/dev/null || true)"
  case "$STATE" in
    MERGED) ;;
    OPEN)   gate "awaiting PR merge — $PR is still OPEN" ;;
    CLOSED) gate "$PR was CLOSED without merging — human call" ;;
    *)      gate "could not verify PR state for $PR (gh returned '$STATE')" ;;
  esac
fi

SUMMARY="verifier VERIFIED, reviewer gates green, no human-gate markers${PR:+, PR merged ($PR)}"
if [ "$APPLY" = 1 ]; then
  "$ROOT/bin/claudex-set-status.sh" "$TASK" done "auto-close: $SUMMARY" >/dev/null || exit 2
  mv "$ROOT/ledger/tasks/$TASK.md" "$ROOT/ledger/archive/$TASK.md"
  "$ROOT/bin/ledger-index.sh" >/dev/null
  echo "PASS: $TASK closed + archived — $SUMMARY"
else
  echo "PASS: $TASK may auto-close — $SUMMARY"
fi
exit 0
