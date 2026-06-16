#!/bin/bash
# codex-review.sh <project> <task-id> [<git-range>]
# Cross-model review: runs `codex review` (OpenAI gpt-5.5) read-only inside the
# project repo over the diff a Claude dispatch landed, so a DIFFERENT model
# reviews Claude-authored code before a task moves to done. Catches correlated
# blind spots a Claude-reviewing-Claude pass shares by construction.
#
# It is a read-only TOOL, not a gate: it always runs when invoked. The CTO
# playbook decides WHEN to call it — a per-task judgment on the change's
# complexity/risk (§6), not a per-project flag; a dossier may hard-block with
# `codex_review: never`. Takes no project lock (read-only), never touches task
# status — it appends a ledger event, a run record under ledger/runs/, and a
# task-file Log line, then prints Codex's verdict to stdout.
#
# Range resolution (what to review), first match wins:
#   1. explicit <git-range> arg
#   2. the `pre-dispatch HEAD: <sha>` line dispatch.sh records -> <sha>..HEAD
#   3. default-branch merge-base -> origin/<default>...HEAD
#
# Reasoning effort defaults to `high` (thorough + faster than the global xhigh);
# set CODEX_EFFORT=xhigh (or legacy CODEX_REVIEW_EFFORT) for high-stakes diffs.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
USAGE='usage: codex-review.sh <project> <task-id> [<git-range>]'
PROJECT="${1:?$USAGE}"
TASK="${2:?$USAGE}"
RANGE="${3:-}"
# Interpolated into events.jsonl — keep JSON-safe.
PROJECT="${PROJECT//[\"\\]/}"; TASK="${TASK//[\"\\]/}"

EVENTS="$ROOT/ledger/events.jsonl"
DOSSIER="$ROOT/registry/$PROJECT.md"
EFFORT="${CODEX_EFFORT:-${CODEX_REVIEW_EFFORT:-high}}"
case "$EFFORT" in low|medium|high|xhigh) ;; *) EFFORT="high" ;; esac
TIMEOUT="$(grep -E '^dispatch_timeout_secs:' "$ROOT/policies.md" | awk '{print $2}' || echo 3600)"
TIMEOUT="${TIMEOUT:-3600}"

die() { echo "codex-review.sh: $1" >&2; exit 1; }
ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }
event() {
  "$ROOT/bin/append.sh" "$EVENTS" "{\"ts\":\"$(ts)\",\"event\":\"$1\",\"project\":\"$PROJECT\",\"task\":\"$TASK\"$2}" \
    || echo "codex-review.sh: WARNING — failed to append '$1' event to ledger" >&2
}

source "$ROOT/bin/lib/codex-common.sh" || die "missing bin/lib/codex-common.sh"
command -v jq >/dev/null || die "jq is required"
codex_preflight || die "codex CLI/auth preflight failed (see above)"

PROJ_PATH="$(jq -r --arg p "$PROJECT" '.[$p] // empty' "$ROOT/paths.local.json" 2>/dev/null)"
[ -n "$PROJ_PATH" ] && [ -d "$PROJ_PATH" ] || die "project '$PROJECT' is ABSENT on this machine (run bin/doctor.sh)"

TASK_FILE="$ROOT/ledger/tasks/$TASK.md"
[ -f "$TASK_FILE" ] || TASK_FILE="$ROOT/ledger/archive/$TASK.md"

# Per-project guardrail only: a dossier may HARD-BLOCK Codex with
# `codex_review: never` (confidentiality, or a project whose code must never leave
# Claude). Otherwise WHETHER to run is the CTO's per-task judgment (§6) — invoking
# this script IS that decision; it does not gate on a per-project opt-in flag.
CODEX_SET="$(grep -E '^codex_review:' "$DOSSIER" 2>/dev/null | head -1 | awk '{print $2}')"
case "$CODEX_SET" in
  never|off|false)
    [ "${CODEX_REVIEW_FORCE:-0}" = "1" ] \
      || die "$PROJECT dossier sets 'codex_review: $CODEX_SET' — refusing to send its code to Codex (set CODEX_REVIEW_FORCE=1 to override)"
    echo "codex-review.sh: WARNING — overriding dossier 'codex_review: $CODEX_SET' (CODEX_REVIEW_FORCE=1)" >&2 ;;
esac

# --- Resolve the range to review -------------------------------------------
# The pre-dispatch anchor is the ONLY exact signal for "what this dispatch
# landed". The merge-base fallback is a conservative SUPERSET (it can never miss
# the task's commits, but on a straight-to-main project it sweeps in every other
# unpushed commit too) — so when we fall back, say so loudly and let the operator
# narrow it with an explicit <git-range>. Never silently review the wrong scope.
RANGE_SRC="explicit"
if [ -z "$RANGE" ]; then
  PRE_SHA="$(grep -hoE 'pre-dispatch HEAD: [0-9a-f]{7,40}' "$TASK_FILE" 2>/dev/null | tail -1 | grep -oE '[0-9a-f]{7,40}')"
  if [ -n "$PRE_SHA" ] && git -C "$PROJ_PATH" cat-file -e "$PRE_SHA" 2>/dev/null; then
    RANGE="${PRE_SHA}..HEAD"; RANGE_SRC="anchor"
  else
    BASE="$(git -C "$PROJ_PATH" symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's|refs/remotes/origin/||')"
    if [ -z "$BASE" ]; then
      git -C "$PROJ_PATH" rev-parse --verify -q origin/main >/dev/null 2>&1 && BASE=main || BASE=master
    fi
    RANGE="origin/${BASE}...HEAD"; RANGE_SRC="fallback"
  fi
fi

# Nothing to review is not a failure — guard against burning a Codex run.
STAT="$(git -C "$PROJ_PATH" diff --stat "$RANGE" 2>/dev/null | tail -1)"
if [ -z "$STAT" ]; then
  echo "codex-review.sh: no changes in range '$RANGE' — nothing to review" >&2
  event codex_review_skipped ",\"range\":\"$RANGE\",\"reason\":\"empty-diff\""
  exit 0
fi
if [ "$RANGE_SRC" = "fallback" ]; then
  echo "codex-review.sh: WARNING — no pre-dispatch anchor on $TASK; range '$RANGE' is a heuristic SUPERSET ($STAT)." >&2
  echo "codex-review.sh:           If this task is one of several unpushed commits, re-run with an explicit <git-range>." >&2
fi
echo "codex-review.sh: reviewing $PROJECT range $RANGE [$RANGE_SRC] ($STAT) at effort=$EFFORT" >&2

# --- Build the review prompt ------------------------------------------------
# The filesystem boundary keeps Codex inside repo code and out of Claude Code
# skill definitions (.claude/, agents/) it would otherwise waste time reading.
read -r -d '' PROMPT <<EOF || true
$CODEX_BOUNDARY

You are an independent cross-model reviewer. The changes under review were written by Claude (a different AI) in a headless dispatch for task $TASK. Catch correctness, edge-case, regression, security/privacy, and convention defects that a same-model review would share by construction.

Scope: review ONLY the changes in the git range $RANGE. Run \`git diff $RANGE\` and \`git log --oneline $RANGE\` to see exactly what changed, then review those changes against the surrounding code. Do not edit anything; this is read-only.

Tag every finding with a priority: P1 for must-fix blockers (bugs, regressions, security/privacy, broken edge cases), P2 or P3 for non-blocking minors. If the changes are sound, say so.
EOF

# --- Run Codex (read-only, stdin closed to dodge the exec stdin deadlock) ----
mkdir -p "$ROOT/.locks" "$ROOT/ledger/runs"
RUNNER=(codex review "$PROMPT" -c "model_reasoning_effort=\"$EFFORT\"")
command -v gtimeout >/dev/null && RUNNER=(gtimeout "$TIMEOUT" "${RUNNER[@]}")

event codex_review_started ",\"range\":\"$RANGE\",\"effort\":\"$EFFORT\""

OUT="$(cd "$PROJ_PATH" && "${RUNNER[@]}" </dev/null 2>>"$ROOT/.locks/codex-review-$PROJECT.stderr")"
RC=$?

# `codex review` tags findings [P1] (must-fix) .. [P3] (nit) and emits no tags on
# a clean diff (verified). Derive the gate verdict from those tags — any P1/P0
# blocks; P2/P3 are minors. (The review subcommand ignores custom output formats,
# so we read its native vocabulary rather than imposing our own.)
BLOCKERS=$(printf '%s\n' "$OUT" | grep -oE '\[P[01]\]' | wc -l | tr -d ' ')
MINORS=$(printf '%s\n' "$OUT" | grep -oE '\[P[23]\]' | wc -l | tr -d ' ')
if [ "$RC" -eq 124 ]; then VERDICT="TIMEOUT"
elif [ "$RC" -ne 0 ]; then VERDICT="ERROR"
elif [ -z "$(printf '%s' "$OUT" | tr -d '[:space:]')" ]; then VERDICT="ERROR"   # no review produced
elif [ "$BLOCKERS" -gt 0 ]; then VERDICT="FAIL"
else VERDICT="PASS"
fi

# Full review text -> run record (markdown, human-readable; $$ avoids collisions
# since there is no lock and same-task reviews may run in parallel).
RUNFILE="$ROOT/ledger/runs/codex-review-${TASK}-$(date -u +%Y%m%dT%H%M%SZ)-$$.md"
{
  echo "# Codex review — $TASK ($PROJECT)"
  echo
  echo "- range: \`$RANGE\` ($RANGE_SRC)"
  echo "- model: gpt-5.5  effort: $EFFORT  rc: $RC"
  echo "- verdict: **$VERDICT**  (blockers: $BLOCKERS, minors: $MINORS)"
  echo "- ts: $(ts)"
  echo
  echo '---'
  echo
  printf '%s\n' "$OUT"
} > "$RUNFILE" 2>/dev/null || true

event codex_review_done ",\"range\":\"$RANGE\",\"range_src\":\"$RANGE_SRC\",\"effort\":\"$EFFORT\",\"verdict\":\"$VERDICT\",\"blockers\":$BLOCKERS,\"minors\":$MINORS,\"rc\":$RC,\"run\":\"$(basename "$RUNFILE")\""

# Greppable trail on the task file (scripts write truth; CTO/verifier read it).
[ -f "$TASK_FILE" ] && printf -- '- %s codex review: %s (blockers=%s minors=%s, gpt-5.5/%s) → runs/%s\n' \
  "$(ts)" "$VERDICT" "$BLOCKERS" "$MINORS" "$EFFORT" "$(basename "$RUNFILE")" >> "$TASK_FILE"

[ "$RC" -eq 124 ] && echo "codex-review.sh: WARNING — review timed out after ${TIMEOUT}s" >&2
echo "codex-review.sh: verdict=$VERDICT (blockers=$BLOCKERS minors=$MINORS)  →  $RUNFILE" >&2
printf '%s\n' "$OUT"
exit "$RC"
