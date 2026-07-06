#!/bin/bash
# codex-consult.sh <project|-> <plan|challenge|brainstorm|raw> <body|-> [task-id]
# The general one-shot Codex (gpt-5.5) primitive: read-only, non-interactive
# `codex exec`, captured to ledger/runs/. Powers cross-model PLANNING, CHALLENGE
# (attack a plan), and BRAINSTORM. codex-review.sh is the diff-scoped sibling;
# both share bin/lib/codex-common.sh.
#
#   <project>  managed project name -> Codex runs IN that repo (reads code,
#              read-only sandbox). `-` -> repo-less pure reasoning (clean room).
#   <mode>     plan       — produce an implementation plan for <body>
#              challenge  — adversarially attack the plan in <body>
#              brainstorm — generate distinct approaches to <body>
#              raw        — send <body> verbatim (caller owns the framing)
#   <body>     the problem / plan / question. `-` reads from stdin (use for long
#              inputs like a whole plan to challenge).
#   [task-id]  optional — appends a trail line to that task file if it exists.
#
# Read-only, no lock, no status change. Writes a ledger event + a
# ledger/runs/codex-consult-*.md record; prints Codex's answer to stdout.
# Reasoning effort: CODEX_EFFORT (default high; xhigh for the hardest problems).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
USAGE='usage: codex-consult.sh <project|-> <plan|challenge|brainstorm|raw> <body|-> [task-id]'
PROJECT="${1:?$USAGE}"
MODE="${2:?$USAGE}"
BODY="${3:?$USAGE}"
TASK="${4:-}"
# Interpolated into events.jsonl — keep JSON-safe.
PROJECT="${PROJECT//[\"\\]/}"; TASK="${TASK//[\"\\]/}"
case "$MODE" in plan|challenge|brainstorm|raw) ;; *) echo "$USAGE" >&2; exit 2 ;; esac

EVENTS="$ROOT/ledger/events.jsonl"
EFFORT="${CODEX_EFFORT:-high}"
case "$EFFORT" in low|medium|high|xhigh) ;; *) EFFORT="high" ;; esac
TIMEOUT="$("$ROOT/bin/claudex-data" config get "$ROOT/policies.md" dispatch_timeout_secs --default 3600 --int)"
TIMEOUT="${TIMEOUT:-3600}"
# Label for stderr/runfile names when there is no task and no real project.
TAG="$([ "$PROJECT" = "-" ] && echo strategy || echo "$PROJECT")"

die() { echo "codex-consult.sh: $1" >&2; exit 1; }
ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }
event() {
  "$ROOT/bin/append.sh" "$EVENTS" "{\"ts\":\"$(ts)\",\"event\":\"$1\",\"project\":\"$PROJECT\"${TASK:+,\"task\":\"$TASK\"}$2}" \
    || echo "codex-consult.sh: WARNING — failed to append '$1' event to ledger" >&2
}

source "$ROOT/bin/lib/codex-common.sh" || die "missing bin/lib/codex-common.sh"
command -v jq >/dev/null || die "jq is required"
codex_preflight || die "codex CLI/auth preflight failed (see above)"

# Body from stdin if '-' (long plans to challenge, multi-paragraph problems).
[ "$BODY" = "-" ] && BODY="$(cat)"
[ -n "$(printf '%s' "$BODY" | tr -d '[:space:]')" ] || die "empty body"

# Where Codex runs: a project repo (can read its code) or a clean tmp room.
CLEAN_RUNDIR=0
if [ "$PROJECT" = "-" ]; then
  RUNDIR="$(mktemp -d "${TMPDIR:-/tmp}/codex-consult-XXXXXX")"; CLEAN_RUNDIR=1
else
  RUNDIR="$(jq -r --arg p "$PROJECT" '.[$p] // empty' "$ROOT/paths.local.json" 2>/dev/null)"
  [ -n "$RUNDIR" ] && [ -d "$RUNDIR" ] || die "project '$PROJECT' is ABSENT on this machine (run bin/doctor.sh)"
fi

# Mode framing. Each is a different AI family giving an independent angle; the
# value to the caller is divergence (range), not agreement.
case "$MODE" in
  plan)       FRAME="You are an independent planner from a different AI family (gpt-5.5). Produce a concrete implementation plan for the problem below, grounded in this repository: decompose into ordered steps, name the files/components each step touches, and call out risks, edge cases, and the one or two decisions you are LEAST sure about. Be terse and specific. Plan only; do not write code." ;;
  challenge)  FRAME="You are an adversarial reviewer from a different AI family (gpt-5.5). Below is a proposed plan. Try to BREAK it: find wrong assumptions, missing edge cases, risky or incorrect decomposition, and anything that will fail in practice. List the most damaging problems first, each concrete and tied to a step. Do not rewrite the plan; attack it." ;;
  brainstorm) FRAME="You are a sharp thinking partner from a different AI family (gpt-5.5). Brainstorm the prompt below: generate several DISTINCT approaches (not variations of one), each with its single key tradeoff. Favor range over consensus; name the non-obvious option." ;;
  raw)        FRAME="" ;;
esac

PROMPT="$CODEX_BOUNDARY"
[ -n "$FRAME" ] && PROMPT="$PROMPT

$FRAME"
PROMPT="$PROMPT

$BODY"

# --- Run Codex (read-only, stdin closed; capture the clean final message) -----
mkdir -p "$ROOT/.locks" "$ROOT/ledger/runs"
MSGFILE="$(mktemp "${TMPDIR:-/tmp}/codex-consult-msg-XXXXXX")"
# Build the array without expanding an empty one (macOS bash 3.2 + set -u).
RUNNER=(codex exec -s read-only -c "model_reasoning_effort=\"$EFFORT\"" --output-last-message "$MSGFILE")
[ "$PROJECT" = "-" ] && RUNNER+=(--skip-git-repo-check)
RUNNER+=("$PROMPT")
command -v gtimeout >/dev/null && RUNNER=(gtimeout "$TIMEOUT" "${RUNNER[@]}")

event codex_consult_started ",\"mode\":\"$MODE\",\"effort\":\"$EFFORT\""

OUT="$(cd "$RUNDIR" && "${RUNNER[@]}" </dev/null 2>>"$ROOT/.locks/codex-consult-$TAG.stderr")"
RC=$?

# --output-last-message is the clean final answer; fall back to stdout if empty.
ANSWER="$(cat "$MSGFILE" 2>/dev/null)"
[ -n "$(printf '%s' "$ANSWER" | tr -d '[:space:]')" ] || ANSWER="$OUT"

STATUS=ok
[ "$RC" -ne 0 ] && STATUS=error
[ "$RC" -eq 124 ] && STATUS=timeout
[ -n "$(printf '%s' "$ANSWER" | tr -d '[:space:]')" ] || STATUS=empty

# Full record: prompt body + Codex answer (the raw plan/critique the CTO synthesizes from).
RUNFILE="$ROOT/ledger/runs/codex-consult-${TASK:-$TAG}-$(date -u +%Y%m%dT%H%M%SZ)-$$.md"
{
  echo "# Codex consult ($MODE) — ${TASK:+$TASK }$PROJECT"
  echo
  echo "- mode: $MODE   project: $PROJECT   model: gpt-5.5   effort: $EFFORT   rc: $RC   status: $STATUS"
  echo "- ts: $(ts)"
  echo
  echo '## Prompt body'; echo
  printf '%s\n' "$BODY"
  echo; echo '## Codex answer'; echo
  printf '%s\n' "$ANSWER"
} > "$RUNFILE" 2>/dev/null || true

event codex_consult_done ",\"mode\":\"$MODE\",\"effort\":\"$EFFORT\",\"status\":\"$STATUS\",\"rc\":$RC,\"run\":\"$(basename "$RUNFILE")\""

# Optional task trail (scripts write truth; the CTO reads it back).
if [ -n "$TASK" ]; then
  TASK_FILE="$ROOT/ledger/tasks/$TASK.md"; [ -f "$TASK_FILE" ] || TASK_FILE="$ROOT/ledger/archive/$TASK.md"
  [ -f "$TASK_FILE" ] && printf -- '- %s codex consult (%s): %s → runs/%s\n' \
    "$(ts)" "$MODE" "$STATUS" "$(basename "$RUNFILE")" >> "$TASK_FILE"
fi

[ "$CLEAN_RUNDIR" = "1" ] && rm -rf "$RUNDIR"
rm -f "$MSGFILE"

[ "$RC" -eq 124 ] && echo "codex-consult.sh: WARNING — timed out after ${TIMEOUT}s" >&2
echo "codex-consult.sh: $MODE/$STATUS  →  $RUNFILE" >&2
printf '%s\n' "$ANSWER"
exit "$RC"
