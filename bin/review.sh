#!/bin/bash
# review.sh <project> "<review prompt>" [task-id]
# Read-only review dispatch: runs claude -p in the project repo under
# --permission-mode plan (cannot edit anything). The CTO's review fallback
# when session-side reviewer agents are unavailable. Takes no project lock
# (read-only) and never touches task status — it appends review events, a
# run record, and a usage line, and prints the reviewer's verdict to stdout.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
USAGE='usage: review.sh <project> "<review prompt>" [task-id]'
PROJECT="${1:?$USAGE}"
PROMPT="${2:?$USAGE}"
TASK="${3:-}"
# These get interpolated into events.jsonl — keep them JSON-safe.
PROJECT="${PROJECT//[\"\\]/}"; TASK="${TASK//[\"\\]/}"

EVENTS="$ROOT/ledger/events.jsonl"
TIMEOUT="$(grep -E '^dispatch_timeout_secs:' "$ROOT/policies.md" | awk '{print $2}' || echo 3600)"
TIMEOUT="${TIMEOUT:-3600}"

die() { echo "review.sh: $1" >&2; exit 1; }
ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }
event() {
  "$ROOT/bin/append.sh" "$EVENTS" "{\"ts\":\"$(ts)\",\"event\":\"$1\",\"project\":\"$PROJECT\"${TASK:+,\"task\":\"$TASK\"}$2}" \
    || echo "review.sh: WARNING — failed to append '$1' event to ledger" >&2
}

command -v jq >/dev/null || die "jq is required"
PROJ_PATH="$(jq -r --arg p "$PROJECT" '.[$p] // empty' "$ROOT/paths.local.json" 2>/dev/null)"
[ -n "$PROJ_PATH" ] && [ -d "$PROJ_PATH" ] || die "project '$PROJECT' is ABSENT on this machine (run bin/doctor.sh)"

RUNNER=(claude -p "$PROMPT" --permission-mode plan --output-format json)
# Strip session-scoped auth/env injected when this runs from inside a Claude
# Code session — the child must authenticate as the plain CLI (else 401s).
SCRUB=(ANTHROPIC_BASE_URL ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDECODE
       CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_SESSION_ID CLAUDE_AGENT_SDK_VERSION
       CLAUDE_CODE_SDK_HAS_OAUTH_REFRESH CLAUDE_CODE_SDK_HAS_HOST_AUTH_REFRESH
       CLAUDE_CODE_EXECPATH CLAUDE_EFFORT AI_AGENT BAGGAGE)
ENVARGS=()
for v in "${SCRUB[@]}"; do ENVARGS+=(-u "$v"); done
RUNNER=(env "${ENVARGS[@]}" "${RUNNER[@]}")
if command -v gtimeout >/dev/null; then RUNNER=(gtimeout "$TIMEOUT" "${RUNNER[@]}"); fi

event review_started ""

mkdir -p "$ROOT/.locks"
OUT="$(cd "$PROJ_PATH" && "${RUNNER[@]}" 2>>"$ROOT/.locks/review-$PROJECT.stderr")"
RC=$?

# head -1 guards against multi-document output; the substitutions keep the
# values JSON-safe for the event line below.
SESSION_ID="$(echo "$OUT" | jq -r '.session_id // empty' 2>/dev/null | head -1)"
SESSION_ID="${SESSION_ID//[\"\\]/}"
COST="$(echo "$OUT" | jq -r '.total_cost_usd // empty' 2>/dev/null | head -1)"
case "$COST" in (''|*[!0-9.]*) COST="" ;; esac   # only a plain number may enter the JSON event
MODEL_USED="$(echo "$OUT" | jq -r '(.modelUsage // {}) | keys | join("+")' 2>/dev/null | head -1)"
MODEL_USED="${MODEL_USED//[\"\\]/}"

# Full run record (the verdict text matters — keep a generous slice). $$ in
# the name: parallel same-task reviews must not collide (no lock here).
if echo "$OUT" | jq -e . >/dev/null 2>&1; then
  mkdir -p "$ROOT/ledger/runs"
  echo "$OUT" | jq --arg task "${TASK:-$PROJECT}" --arg ts "$(ts)" --arg project "$PROJECT" \
    '{task:$task, project:$project, kind:"review", ts:$ts, session_id, is_error, num_turns, duration_ms, total_cost_usd, usage, modelUsage, result:((.result // "")[0:8000])}' \
    > "$ROOT/ledger/runs/review-${TASK:-$PROJECT}-$(date -u +%Y%m%dT%H%M%SZ)-$$.json" 2>/dev/null || true
fi

event review_run ",\"rc\":$RC${SESSION_ID:+,\"session\":\"$SESSION_ID\"}${MODEL_USED:+,\"model\":\"$MODEL_USED\"}${COST:+,\"cost_usd\":$COST}"

# Usage trail on the task file (scripts append to ## Log) so close-out totals
# summed from usage: lines include review costs, matching the dashboard.
if [ -n "$TASK" ] && [ -n "$MODEL_USED$COST" ]; then
  TASK_FILE="$ROOT/ledger/tasks/$TASK.md"
  [ -f "$TASK_FILE" ] || TASK_FILE="$ROOT/ledger/archive/$TASK.md"
  [ -f "$TASK_FILE" ] && printf -- '- %s review usage: model=%s cost_usd=%s\n' \
    "$(ts)" "${MODEL_USED:-?}" "${COST:-?}" >> "$TASK_FILE"
fi

[ "$RC" -eq 124 ] && echo "review.sh: WARNING — review timed out after ${TIMEOUT}s" >&2
echo "$OUT" | jq -r '.result // empty' 2>/dev/null || echo "$OUT"
exit "$RC"
