#!/bin/bash
# review.sh — read-only review dispatch: runs `claude -p` IN the project repo
# under --permission-mode plan (cannot edit anything). Two forms:
#
#   review.sh <project> --role code-reviewer|security-reviewer <task-id> [<git-range>]
#       Structured gate mode (the code/security review path — see CTO §6/§7). The
#       review ENGINE is the built-in Claude Code skill: code-reviewer -> /code-review,
#       security-reviewer -> /security-review. The skill runs inside the repo, so it
#       gets the repo's CLAUDE.md + .agent-memory/ + full git for free, and its cost
#       is attributed to the ledger + task Log (ground-truth-measurable, unlike a
#       session-side Agent spawn). review.sh is the WRAPPER around the skill: it
#       resolves the landed range, injects the task's acceptance criteria + in-repo
#       defect classes, runs the skill under plan mode, and derives a PASS/FAIL
#       verdict for the gate. verifier is NOT a valid role: it checks harness
#       artifacts and stays a session-side agent.
#
#   review.sh <project> "<review prompt>" [task-id]
#       Legacy free-form mode: the CTO's review fallback when session-side reviewer
#       agents are unavailable (e.g. spend limit). Tell it to answer using the
#       verdict format of the judge it stands in for.
#
# Range resolution in --role mode (first match wins), mirroring codex-review.sh:
#   1. explicit <git-range> arg
#   2. the `pre-dispatch HEAD: <sha>` line dispatch.sh records -> <sha>..HEAD
#   3. default-branch merge-base -> origin/<default>...HEAD (loud SUPERSET warning)
#
# Takes no project lock (read-only) and never touches task status — it appends
# review events, a run record under ledger/runs/, and a task-file Log line, then
# prints the reviewer's verdict to stdout.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/lib/claude-auth.sh"   # headless OAuth-token injection (no 20h Keychain 401)
USAGE='usage: review.sh <project> --role code-reviewer|security-reviewer <task-id> [<git-range>]
       review.sh <project> "<review prompt>" [task-id]'

PROJECT="${1:?$USAGE}"
PROJECT="${PROJECT//[\"\\]/}"   # interpolated into events.jsonl — keep JSON-safe

# --- Parse the two invocation forms ----------------------------------------
ROLE=""; PROMPT=""; TASK=""; RANGE=""
if [ "${2:-}" = "--role" ]; then
  ROLE="${3:?$USAGE}"
  TASK="${4:?--role mode requires a <task-id>}"
  RANGE="${5:-}"
  RANGE="${RANGE//[\"\\]/}"   # explicit arg is the only untrusted range path — keep JSON-safe
  case "$ROLE" in
    code-reviewer|security-reviewer) ;;
    verifier) echo "review.sh: 'verifier' is not a valid --role — it checks harness artifacts and stays a session-side agent (CTO §6)." >&2; exit 2 ;;
    *) echo "review.sh: unknown --role '$ROLE' (expected code-reviewer or security-reviewer)" >&2; exit 2 ;;
  esac
else
  PROMPT="${2:?$USAGE}"
  TASK="${3:-}"
fi
TASK="${TASK//[\"\\]/}"; ROLE="${ROLE//[\"\\]/}"

EVENTS="$ROOT/ledger/events.jsonl"
TIMEOUT="$("$ROOT/bin/claudex-data" config get "$ROOT/policies.md" dispatch_timeout_secs --default 3600 --int)"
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

TASK_FILE=""
if [ -n "$TASK" ]; then
  TASK_FILE="$ROOT/ledger/tasks/$TASK.md"
  [ -f "$TASK_FILE" ] || TASK_FILE="$ROOT/ledger/archive/$TASK.md"
  [ -f "$TASK_FILE" ] || TASK_FILE=""
fi

# --- Build the prompt -------------------------------------------------------
# Legacy mode uses the caller's PROMPT verbatim. --role mode assembles a prompt
# that runs the built-in review skill (/code-review, /security-review) over the
# resolved range, layers the task's acceptance criteria + defect classes on top
# as gate context, and asks for a PASS/FAIL verdict (cwd IS the repo).
if [ -n "$ROLE" ]; then
  # The review ENGINE is the built-in Claude Code skill (/code-review,
  # /security-review) — NOT the legacy .claude/agents/<role>.md doctrine. The
  # skill is Anthropic-maintained and stays current; review.sh keeps only the
  # harness WRAPPER around it (range resolution, acceptance criteria + defect-
  # class injection, read-only plan-mode envelope, VERDICT extraction, ledger
  # cost attribution). Map role -> skill + the effort the skill should run at.
  case "$ROLE" in
    code-reviewer)     SKILL="/code-review"; SKILL_EFFORT="${CODE_REVIEW_EFFORT:-high}" ;;
    security-reviewer) SKILL="/security-review"; SKILL_EFFORT="" ;;  # /security-review takes no effort arg
  esac

  # Resolve the range to review (anchor > merge-base), mirroring codex-review.sh.
  RANGE_SRC="explicit"
  if [ -z "$RANGE" ]; then
    PRE_SHA=""
    [ -n "$TASK_FILE" ] && PRE_SHA="$(grep -hoE 'pre-dispatch HEAD: [0-9a-f]{7,40}' "$TASK_FILE" 2>/dev/null | tail -1 | grep -oE '[0-9a-f]{7,40}')"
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

  # Nothing to review is not a failure — don't burn a review run.
  STAT="$(git -C "$PROJ_PATH" diff --stat "$RANGE" 2>/dev/null | tail -1)"
  if [ -z "$STAT" ]; then
    echo "review.sh: no changes in range '$RANGE' — nothing to review" >&2
    event review_skipped ",\"role\":\"$ROLE\",\"range\":\"$RANGE\",\"reason\":\"empty-diff\""
    exit 0
  fi
  [ "$RANGE_SRC" = "fallback" ] && {
    echo "review.sh: WARNING — no pre-dispatch anchor on ${TASK:-?}; range '$RANGE' is a heuristic SUPERSET ($STAT)." >&2
    echo "review.sh:           If this task is one of several unpushed commits, re-run with an explicit <git-range>." >&2
  }
  echo "review.sh: $ROLE reviewing $PROJECT range $RANGE [$RANGE_SRC] ($STAT)" >&2

  # Acceptance criteria the reviewer checks against. The task file lives in the
  # harness, not the repo, so extract Goal + Directive + Verification and inject them.
  CRITERIA=""
  if [ -n "$TASK_FILE" ]; then
    CRITERIA="$(for sec in Goal Directive Verification; do
      body="$("$ROOT/bin/claudex-data" md section "$TASK_FILE" "$sec")"
      [ -n "$body" ] && printf '## %s\n%s\n' "$sec" "$body"
    done | head -c 6000)"
  fi
  [ -n "$CRITERIA" ] || CRITERIA="(no task file found — review against the surrounding code and the project's .agent-memory/ defect classes)"

  MEM_PARA=""
  [ -f "$PROJ_PATH/.agent-memory/MEMORY.md" ] && MEM_PARA="
This project keeps curated memory in .agent-memory/. BEFORE reviewing, read .agent-memory/maintenance/recurring-failures.md and .agent-memory/_index/current.md for this project's known defect classes and architecture, and check the change against those defect classes explicitly."
  TASK_LABEL="${TASK:-?}"

  read -r -d '' PROMPT <<EOF || true
You are running the claudex "$ROLE" review GATE for task $TASK_LABEL in THIS repository ($PROJECT). The review engine is the built-in $SKILL skill; your job is to run it over the landed change, then return a gate verdict.

ENVIRONMENT — read first: your working directory IS the target repository (use plain \`git\`; '.' is the repo). You are in read-only plan mode: report only — do NOT edit, do NOT pass --fix.

STEP 1 — Scope. Run \`git diff $RANGE\` and \`git log --oneline $RANGE\` so you are reviewing ONLY the commits in the git range \`$RANGE\`. That range — not the working tree — is the change under review.

STEP 2 — Run the skill. Invoke the $SKILL skill${SKILL_EFFORT:+ at $SKILL_EFFORT effort} to review exactly that diff. Use the skill's analysis as the substance of your review.
$MEM_PARA

STEP 3 — Apply the claudex gate context on top of the skill's findings. The change was supposed to do this (from the task file):
---
$CRITERIA
---
Treat as a BLOCKER anything the skill flags as a correctness/security defect or regression, anything that violates these acceptance criteria, and any hit on a known defect class above. Everything else (cleanups, style, nits) is a MINOR.

STEP 4 — Final message. Lead with a single concrete verdict line — \`VERDICT: PASS\` or \`VERDICT: FAIL\` (one word; FAIL if there is any blocker; do NOT echo a \`PASS | FAIL\` template) — then list Blockers and Minors with file:line evidence.
EOF
fi

# --- Run (shared) -----------------------------------------------------------
RUNNER=(claude -p "$PROMPT" --permission-mode plan --output-format json)
# Strip session-scoped auth/env injected when this runs from inside a Claude Code
# session, AND inject a long-lived OAuth token so the child never hits the macOS-
# Keychain refresh cliff (~20h → 401). See bin/lib/claude-auth.sh.
claudex_auth_prefix "review.sh"
RUNNER=("${CLAUDEX_ENV_PREFIX[@]}" "${RUNNER[@]}")
if command -v gtimeout >/dev/null; then RUNNER=(gtimeout "$TIMEOUT" "${RUNNER[@]}"); fi

event review_started "${ROLE:+,\"role\":\"$ROLE\"}${RANGE:+,\"range\":\"$RANGE\"}"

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
RESULT="$(echo "$OUT" | jq -r '.result // empty' 2>/dev/null)"

# Derive a coarse gate verdict in --role mode from the reviewer's `VERDICT:` line.
# The CEO records the nuanced verdict under ## Reviews; this is the greppable trail.
# Drop any line carrying the literal `PASS | FAIL` template (from the prompt / role
# doctrine echoed back) BEFORE extracting, so a restated template can't false-PASS.
VERDICT=""
if [ -n "$ROLE" ]; then
  VERDICT="$(printf '%s' "$RESULT" | grep -iE 'VERDICT:[[:space:]]*(PASS|FAIL)' | grep -viE 'PASS[[:space:]]*\|[[:space:]]*FAIL' | head -1 | grep -oiE '(PASS|FAIL)' | head -1 | tr '[:lower:]' '[:upper:]')"
  if [ "$RC" -eq 124 ]; then VERDICT="TIMEOUT"
  elif [ -z "$VERDICT" ]; then VERDICT="UNKNOWN"
  fi
fi

# Full run record (the verdict text matters — keep a generous slice). $$ in
# the name: parallel same-task reviews must not collide (no lock here).
if echo "$OUT" | jq -e . >/dev/null 2>&1; then
  mkdir -p "$ROOT/ledger/runs"
  echo "$OUT" | jq --arg task "${TASK:-$PROJECT}" --arg ts "$(ts)" --arg project "$PROJECT" \
    --arg role "$ROLE" --arg range "$RANGE" --arg verdict "$VERDICT" \
    '{task:$task, project:$project, kind:"review"} + (if $role=="" then {} else {role:$role} end) + (if $range=="" then {} else {range:$range} end) + (if $verdict=="" then {} else {verdict:$verdict} end) + {ts:$ts, session_id, is_error, num_turns, duration_ms, total_cost_usd, usage, modelUsage, result:((.result // "")[0:8000])}' \
    > "$ROOT/ledger/runs/review-${TASK:-$PROJECT}-$(date -u +%Y%m%dT%H%M%SZ)-$$.json" 2>/dev/null || true
fi

event review_run ",\"rc\":$RC${ROLE:+,\"role\":\"$ROLE\"}${RANGE:+,\"range\":\"$RANGE\"}${VERDICT:+,\"verdict\":\"$VERDICT\"}${SESSION_ID:+,\"session\":\"$SESSION_ID\"}${MODEL_USED:+,\"model\":\"$MODEL_USED\"}${COST:+,\"cost_usd\":$COST}"

# Trail on the task file (scripts append to ## Log) so close-out totals summed
# from usage: lines include review costs, matching the dashboard.
if [ -n "$TASK" ] && [ -n "$TASK_FILE" ]; then
  if [ -n "$ROLE" ]; then
    printf -- '- %s review (%s): %s — model=%s cost_usd=%s\n' \
      "$(ts)" "$ROLE" "${VERDICT:-?}" "${MODEL_USED:-?}" "${COST:-?}" >> "$TASK_FILE"
  elif [ -n "$MODEL_USED$COST" ]; then
    printf -- '- %s review usage: model=%s cost_usd=%s\n' \
      "$(ts)" "${MODEL_USED:-?}" "${COST:-?}" >> "$TASK_FILE"
  fi
fi

[ "$RC" -eq 124 ] && echo "review.sh: WARNING — review timed out after ${TIMEOUT}s" >&2
[ -n "$ROLE" ] && echo "review.sh: $ROLE verdict=${VERDICT:-?}  (model=${MODEL_USED:-?} cost_usd=${COST:-?})" >&2
echo "${RESULT:-$OUT}"
exit "$RC"
