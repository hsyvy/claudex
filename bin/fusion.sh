#!/bin/bash
# fusion.sh <project|-> <mode> <body|-> [task-id]
# The scriptable-leg runner for the Fusion primitive (panel -> judge -> synthesis).
# Reads fusion/panel.json, fans out every ENABLED kind:script leg CONCURRENTLY
# over the same prompt, aggregates per-leg status, and writes ONE script-owned
# ledger/runs/fusion-*.md envelope + fusion_* events.
#
# It runs ONLY the scriptable legs (Codex today). The kind:agent Claude leg is
# spawned by the /fusion skill via the Agent tool (context-richer than any
# `claude -p`), and the CEO records the fusion-judge verdict + the winner-per-
# decision synthesis on the task (## Reviews) or to the user -- NOT into this
# envelope. That split is deliberate: append.sh is append-only/line-level, so a
# co-authored file would break single-writer (CLAUDE.md rule #5/#6). The envelope
# is the scriptable-leg record; each leg also writes its own codex-consult-*.md.
#
#   <project>  managed project -> legs run grounded in that repo (read-only);
#              `-` -> repo-less clean room (each leg handles its own).
#   <mode>     forwarded to each leg cmd as {mode}; codex legs accept
#              plan|challenge|brainstorm|raw.
#   <body>     the question/prompt. `-` reads stdin (long prompts).
#   [task-id]  optional -- appends a trail line to that task file if it exists.
#
# Read-only, takes no project lock (legs are read-only). Recursion-guarded
# (depth-1). Graceful degradation: exits 0 if >=1 leg succeeds, non-zero if all
# fail. CODEX_EFFORT is inherited by codex legs (default high; xhigh hardest).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
USAGE='usage: fusion.sh <project|-> <plan|challenge|brainstorm|raw> <body|-> [task-id]'
PROJECT="${1:?$USAGE}"
MODE="${2:?$USAGE}"
BODY="${3:?$USAGE}"
TASK="${4:-}"
# Interpolated into events.jsonl -- keep JSON-safe.
PROJECT="${PROJECT//[\"\\]/}"; TASK="${TASK//[\"\\]/}"
case "$MODE" in plan|challenge|brainstorm|raw) ;; *) echo "$USAGE" >&2; exit 2 ;; esac

# Recursion guard (depth-1): never fuse inside a fusion. Exported so any child
# leg that re-invokes fusion.sh is refused.
[ -n "${FUSION_IN_PROGRESS:-}" ] && { echo "fusion.sh: refusing to recurse (FUSION_IN_PROGRESS set)" >&2; exit 3; }
export FUSION_IN_PROGRESS=1

EVENTS="$ROOT/ledger/events.jsonl"
ROSTER="$ROOT/fusion/panel.json"
TAG="$([ "$PROJECT" = "-" ] && echo strategy || echo "$PROJECT")"

die() { echo "fusion.sh: $1" >&2; exit 1; }
ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }
event() {
  "$ROOT/bin/append.sh" "$EVENTS" "{\"ts\":\"$(ts)\",\"event\":\"$1\",\"project\":\"$PROJECT\"${TASK:+,\"task\":\"$TASK\"}$2}" \
    || echo "fusion.sh: WARNING -- failed to append '$1' event to ledger" >&2
}

command -v jq >/dev/null || die "jq is required"
[ -f "$ROSTER" ] || die "missing roster $ROSTER (fusion/panel.json)"

# Body from stdin if '-' (long prompts).
[ "$BODY" = "-" ] && BODY="$(cat)"
[ -n "$(printf '%s' "$BODY" | tr -d '[:space:]')" ] || die "empty body"

# Enabled scriptable legs: id<TAB>family<TAB>model<TAB>cmd-template
LEGS="$(jq -r '.legs[] | select(.kind=="script" and .enabled==true) | [.id, (.family // "-"), (.model // "-"), .cmd] | @tsv' "$ROSTER" 2>/dev/null)" \
  || die "could not parse roster $ROSTER"
[ -n "$LEGS" ] || die "no enabled kind:script legs in roster $ROSTER"
NLEGS="$(printf '%s\n' "$LEGS" | wc -l | tr -d ' ')"

mkdir -p "$ROOT/ledger/runs"
WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/fusion-XXXXXX")"
trap 'rm -rf "$WORKDIR"' EXIT

event fusion_started ",\"mode\":\"$MODE\",\"legs\":$NLEGS"

# --- Fan out: launch every leg concurrently, capture stdout/stderr per leg -----
i=0
declare -a PIDS IDS FAMS MODELS OUTS
while IFS=$'\t' read -r id family model cmd; do
  [ -n "$id" ] || continue
  runcmd="${cmd//\{project\}/$PROJECT}"
  runcmd="${runcmd//\{mode\}/$MODE}"
  out="$WORKDIR/leg-$i.out"
  # Each leg reads BODY on stdin (its cmd template ends in `-`). The roster is a
  # trusted local config, so `eval` of the templated cmd is acceptable here.
  ( cd "$ROOT" && printf '%s' "$BODY" | eval "$runcmd" >"$out" 2>"$WORKDIR/leg-$i.err" ) &
  PIDS[$i]=$!; IDS[$i]="$id"; FAMS[$i]="$family"; MODELS[$i]="$model"; OUTS[$i]="$out"
  i=$((i+1))
done <<< "$LEGS"

# --- Join: collect each leg's rc and derive its status ------------------------
STATUSES=""; OK=0; j=0
while [ "$j" -lt "$i" ]; do
  wait "${PIDS[$j]}"; rc=$?
  ans="$(cat "${OUTS[$j]}" 2>/dev/null)"
  status=ok
  [ "$rc" -ne 0 ] && status=error
  [ "$rc" -eq 124 ] && status=timeout
  [ -n "$(printf '%s' "$ans" | tr -d '[:space:]')" ] || status=empty
  [ "$status" = ok ] && OK=$((OK+1))
  STATUSES="$STATUSES ${IDS[$j]}:$status"
  j=$((j+1))
done
STATUSES="${STATUSES# }"

# --- Envelope: the script owns this file completely (single-writer) -----------
RUNFILE="$ROOT/ledger/runs/fusion-${TASK:-$TAG}-$(date -u +%Y%m%dT%H%M%SZ)-$$.md"
{
  echo "# Fusion panel -- ${TASK:+$TASK }$PROJECT"
  echo
  echo "- mode: $MODE   project: $PROJECT   legs: $i   ok: $OK   ts: $(ts)"
  echo "- statuses: $STATUSES"
  echo
  echo '## Prompt'; echo
  printf '%s\n' "$BODY"
  j=0
  while [ "$j" -lt "$i" ]; do
    echo; echo "## Panel leg: ${IDS[$j]} (${FAMS[$j]}, ${MODELS[$j]})"; echo
    printf '%s\n' "$(cat "${OUTS[$j]}" 2>/dev/null)"
    j=$((j+1))
  done
  echo; echo '## Judge + synthesis'
  echo '_Not in this file (single-writer). The /fusion skill runs the `fusion-judge` agent over these legs (plus the Agent-tool Claude leg) and the CEO records the winner-per-decision synthesis on the task `## Reviews` or to the user._'
} > "$RUNFILE" 2>/dev/null || true

event fusion_done ",\"mode\":\"$MODE\",\"legs\":$i,\"ok\":$OK,\"statuses\":\"$STATUSES\",\"run\":\"$(basename "$RUNFILE")\""

# Optional task trail (scripts write truth; the CEO reads it back).
if [ -n "$TASK" ]; then
  TASK_FILE="$ROOT/ledger/tasks/$TASK.md"; [ -f "$TASK_FILE" ] || TASK_FILE="$ROOT/ledger/archive/$TASK.md"
  [ -f "$TASK_FILE" ] && printf -- '- %s fusion panel (%s): %d/%d ok -> runs/%s\n' \
    "$(ts)" "$MODE" "$OK" "$i" "$(basename "$RUNFILE")" >> "$TASK_FILE"
fi

[ "$OK" -gt 0 ] || echo "fusion.sh: WARNING -- ALL $i legs failed ($STATUSES)" >&2
echo "fusion.sh: $OK/$i legs ok ($STATUSES)  ->  $RUNFILE" >&2
cat "$RUNFILE"
[ "$OK" -gt 0 ]
