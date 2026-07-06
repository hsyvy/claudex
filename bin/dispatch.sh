#!/bin/bash
# dispatch.sh <project> <task-id> [agent]
# dispatch.sh <project> <task-id> --resume <session-id> "<message>"
# The only way work is delegated — or resumed for corrections and answers to
# QUESTIONS.md. Writes ledger events itself (before and after) so the child
# session cannot fail to be recorded. One in-flight dispatch per project.
# The orchestration is driver-neutral; the runner is selected from dossier
# frontmatter (`driver: claude|codex`); when unset it defaults to the harness
# spawn_target (policies.md): codex-* → codex, else claude.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/lib/claude-auth.sh"   # headless OAuth-token injection (no 20h Keychain 401)
USAGE='usage: dispatch.sh <project> <task-id> [agent]  |  dispatch.sh <project> <task-id> --resume <session-id> "<message>"'
PROJECT="${1:?$USAGE}"
TASK="${2:?$USAGE}"
AGENT=""; RESUME_SESSION=""; RESUME_MSG=""
if [ "${3:-}" = "--resume" ]; then
  RESUME_SESSION="${4:?$USAGE}"
  RESUME_MSG="${5:?$USAGE}"
else
  AGENT="${3:-}"
fi
# These get interpolated into events.jsonl — keep them JSON-safe.
PROJECT="${PROJECT//[\"\\]/}"; TASK="${TASK//[\"\\]/}"; AGENT="${AGENT//[\"\\]/}"

TASK_FILE="$ROOT/ledger/tasks/$TASK.md"
DOSSIER="$ROOT/registry/$PROJECT.md"
EVENTS="$ROOT/ledger/events.jsonl"
TIMEOUT="$(grep -E '^dispatch_timeout_secs:' "$ROOT/policies.md" | awk '{print $2}' || echo 3600)"
TIMEOUT="${TIMEOUT:-3600}"

die() { echo "dispatch.sh: $1" >&2; "$ROOT/bin/notify.sh" "$TASK failed to dispatch" "$1"; exit 1; }
ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }
event() {
  "$ROOT/bin/append.sh" "$EVENTS" "{\"ts\":\"$(ts)\",\"event\":\"$1\",\"task\":\"$TASK\",\"project\":\"$PROJECT\"$2}" \
    || echo "dispatch.sh: WARNING — failed to append '$1' event to ledger" >&2
}
set_status() {
  /usr/bin/sed -i '' "s/^status: .*/status: $1/" "$TASK_FILE"
  printf -- '- %s %s\n' "$(ts)" "$2" >> "$TASK_FILE"
  # Regenerate the INDEX from task-file truth in the same path that wrote the
  # status, so the view can never lag the task (docs/claudex-core.md §7).
  "$ROOT/bin/ledger-index.sh" >/dev/null 2>&1 || true
}

[ -f "$TASK_FILE" ] || die "no task file $TASK_FILE"
[ -f "$DOSSIER" ] || die "no dossier for project '$PROJECT' — /onboard it first"
command -v jq >/dev/null || die "jq is required"

# Resolve local path from paths.local.json (project name -> path)
PROJ_PATH="$(jq -r --arg p "$PROJECT" '.[$p] // empty' "$ROOT/paths.local.json" 2>/dev/null)"
[ -n "$PROJ_PATH" ] && [ -d "$PROJ_PATH" ] || die "project '$PROJECT' is ABSENT on this machine (run bin/doctor.sh)"

# Per-project driver / permission / model pins from dossier frontmatter.
# Default driver follows the harness spawn_target (policies.md): codex-* spawn
# targets default headless dispatch to codex; Claude targets (terminal/desktop)
# default to claude. Precedence: CLAUDEX_DRIVER env > dossier driver: > spawn_target.
SPAWN_TARGET="$(grep -E '^spawn_target:' "$ROOT/policies.md" 2>/dev/null | head -1 | awk '{print $2}')"
SPAWN_TARGET="${CLAUDEX_SPAWN_TARGET:-${SPAWN_TARGET:-terminal}}"
case "$SPAWN_TARGET" in codex-*) DRIVER_DEFAULT=codex ;; *) DRIVER_DEFAULT=claude ;; esac
DRIVER="$(grep -E '^driver:' "$DOSSIER" | head -1 | awk '{print $2}')"
DRIVER="${CLAUDEX_DRIVER:-${DRIVER:-$DRIVER_DEFAULT}}"
case "$DRIVER" in claude|codex) ;; *) die "unknown driver '$DRIVER' in $DOSSIER (want: claude | codex)" ;; esac

# Claude: acceptEdits | bypassPermissions | plan.
# Codex maps these to sandbox/approval choices in the runner block below.
PERM_MODE="$(grep -E '^permission_mode:' "$DOSSIER" | head -1 | awk '{print $2}')"
PERM_MODE="${PERM_MODE:-acceptEdits}"

# Optional per-project model pin from dossier frontmatter. When empty and the
# driver is claude, inherit the INVOKING session's model (read from its own
# transcript via CLAUDE_CODE_SESSION_ID) so workers run on whatever the CEO
# session runs on; only if that's unavailable fall back to the CLI default.
MODEL="$(grep -E '^model:' "$DOSSIER" | head -1 | awk '{print $2}')"
MODEL="${MODEL//[\"\\]/}"
if [ -z "$MODEL" ] && [ "$DRIVER" = "claude" ] && [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
  SESSION_TRANSCRIPT="$HOME/.claude/projects/${ROOT//\//-}/$CLAUDE_CODE_SESSION_ID.jsonl"
  if [ -f "$SESSION_TRANSCRIPT" ]; then
    SESSION_MODEL="$(grep -o '"model":"[^"]*"' "$SESSION_TRANSCRIPT" | tail -1 | cut -d'"' -f4)"
    # Accept only real claude model ids (skips "<synthetic>" error entries etc.)
    case "$SESSION_MODEL" in claude-*) MODEL="$SESSION_MODEL" ;; esac
  fi
fi

# ── Resume target: resolve the FULL session UUID (T-0074 silent-0-turn fix) ──
# `claude --resume` needs the full 36-char session UUID. The abbreviated 8-char
# form that shows up in '## Log' lines and notifications ("resumed session 9f2bd629")
# makes claude exit rc=1 / 0 turns / $0 with an EMPTY output file — a silent no-run
# that looks exactly like a /goal 0-turn bail. The task file's `session:` frontmatter
# is the authoritative full UUID (written from the run envelope at line ~171), so
# resolve against THAT rather than trusting the passed arg, and fail LOUD here —
# before the lock, events, or spawn — if we cannot produce a real UUID + transcript.
if [ -n "$RESUME_SESSION" ] && [ "$DRIVER" = "claude" ]; then
  UUID_RE='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  RESUME_SESSION="${RESUME_SESSION//[\"\\]/}"   # JSON-safe; also drops stray quotes
  TASK_SESSION="$(grep -E '^session:' "$TASK_FILE" | head -1 | awk '{print $2}')"
  case "$TASK_SESSION" in none|null|pending|'') TASK_SESSION="" ;; esac
  RESOLVED=""
  if [[ "$TASK_SESSION" =~ $UUID_RE ]]; then
    # Task file holds the truth; accept the passed id only if it agrees with it.
    if [ "$RESUME_SESSION" = "$TASK_SESSION" ] || [ "${TASK_SESSION#"$RESUME_SESSION"}" != "$TASK_SESSION" ]; then
      RESOLVED="$TASK_SESSION"                   # exact match, or passed arg is a prefix -> expand
    else
      die "resume id '$RESUME_SESSION' conflicts with task $TASK 'session: $TASK_SESSION' (not equal, not a prefix) — refusing to resume the wrong session. Pass the matching id or fix the task's session: field."
    fi
  elif [[ "$RESUME_SESSION" =~ $UUID_RE ]]; then
    RESOLVED="$RESUME_SESSION"                   # task file has no UUID on record; trust a full passed id
    echo "dispatch.sh: NOTE — task $TASK has no 'session:' UUID on file; using the passed full id $RESUME_SESSION" >&2
  fi
  [[ "$RESOLVED" =~ $UUID_RE ]] || die "cannot resolve a full session UUID to resume (passed '$RESUME_SESSION', task session '${TASK_SESSION:-none}'). claude --resume needs the full 36-char UUID — the 8-char '## Log' form silently runs 0 turns. Pass the full id or fix the task's session: field."
  # The session transcript must exist or --resume also silently 0-turns. Claude Code's
  # project-dir name = the cwd with every non-alphanumeric char mapped to '-'.
  TRANSCRIPT="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$(printf '%s' "$PROJ_PATH" | sed 's/[^a-zA-Z0-9]/-/g')/$RESOLVED.jsonl"
  [ -f "$TRANSCRIPT" ] || die "no session transcript at $TRANSCRIPT — claude --resume would run 0 turns. The id is wrong, or the session was recorded under a different cwd. (resolved id: $RESOLVED)"
  RESUME_SESSION="$RESOLVED"    # downstream RUNNER/event/status all use the full UUID now
fi
if [ -n "$RESUME_SESSION" ] && [ "$DRIVER" = "codex" ]; then
  RESUME_SESSION="${RESUME_SESSION//[\"\\]/}"
  TASK_SESSION="$(grep -E '^session:' "$TASK_FILE" | head -1 | awk '{print $2}')"
  case "$TASK_SESSION" in none|null|pending|'') TASK_SESSION="" ;; esac
  if [ -n "$TASK_SESSION" ]; then
    if [ "$RESUME_SESSION" = "$TASK_SESSION" ] || [ "${TASK_SESSION#"$RESUME_SESSION"}" != "$TASK_SESSION" ]; then
      RESUME_SESSION="$TASK_SESSION"
    else
      die "resume id '$RESUME_SESSION' conflicts with task $TASK 'session: $TASK_SESSION' — refusing to resume the wrong Codex thread."
    fi
  fi
fi

if [ -z "$RESUME_SESSION" ]; then
  # Directive = body between '## Directive' and the next SIBLING section header.
  # Stop only at the known task-template siblings, not at any '## ' — directives
  # routinely embed '## ' subheadings (e.g. a doc to write verbatim), and a bare
  # '/^## /' terminator silently truncates the directive at the first one.
  # ## Fix is an ADDITIONAL sibling — stop Directive there so it doesn't bleed in.
  DIRECTIVE="$(awk '/^## Directive/{f=1;next} /^## (Fix|Verification|Follow-ups|Reviews|Outcome|Log)/{f=0} f' "$TASK_FILE")"
  [ -n "$DIRECTIVE" ] || die "task $TASK has an empty '## Directive' section"
  # ## Fix — correction instructions from a reviewer pass. When present (and not the
  # placeholder 'none'/'pending'), appended to the directive so a FRESH session gets
  # both the original task context + what needs correcting. The CEO populates this
  # section and re-dispatches fresh (no --resume) for review-fix corrections.
  FIX="$(awk '/^## Fix/{f=1;next} /^## (Verification|Follow-ups|Reviews|Outcome|Log)/{f=0} f' "$TASK_FILE" | grep -viE '^[[:space:]]*(none|pending)\b')"
  if [ -n "$FIX" ]; then
    DIRECTIVE="${DIRECTIVE}"$'\n\n'"---"$'\n'"Correction from reviewer:"$'\n\n'"${FIX}"
  fi
fi

# Optional '## Goal' — a /goal completion condition that makes the dispatched
# session LOOP until the goal is verifiably met, instead of doing one step and
# stopping (the headless bail-out we kept hitting). Collapsed to one line; empty
# if the section is absent or still 'pending'/'none'.
GOAL="$(awk '/^## Goal/{f=1;next} /^## (Directive|Verification|Follow-ups|Reviews|Outcome|Log)/{f=0} f' "$TASK_FILE" | grep -viE '^[[:space:]]*(pending|none)\b' | tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ *$//')"
GOAL_MAX_TURNS=80
# /goal hard-caps its condition at 4000 chars. The directive now rides
# --append-system-prompt (below), so only an over-long '## Goal' line can still
# trip that cap. Catch it here — before spawning — with an actionable message,
# rather than burning a 0-turn bail run.
[ "${#GOAL}" -le 3900 ] || die "'## Goal' is ${#GOAL} chars; /goal caps the condition at 4000 — shorten it to a one-line completion criterion (task detail belongs in '## Directive')"
# WIRING — verified empirically; do NOT collapse the directive back into the /goal
# message. The built-in /goal consumes the ENTIRE user message as its condition
# (hard 4000-char cap → a real ~4KB directive bails the run at 0 turns before any
# work), and the loop fires ONLY in the single-message `claude -p "text"` form —
# stream-json multi-message input and `--resume` hand-offs each run exactly one
# turn and silently drop the loop. So when a Goal is set, the /goal user message
# carries ONLY the short condition and the (unbounded) directive is delivered via
# --append-system-prompt (added at each RUNNER below). No Goal → directive rides
# as the plain user message as before.
goal_prompt() {  # $1 = body (directive or resume message)
  if [ -n "$GOAL" ]; then
    printf '/goal %s — or stop after %s turns' "$GOAL" "$GOAL_MAX_TURNS"
  else
    printf '%s' "$1"
  fi
}

# One in-flight dispatch per project (mkdir lock; reclaim if the holder died)
LOCKDIR="$ROOT/.locks/dispatch-$PROJECT.lock"
mkdir -p "$ROOT/.locks"
if ! mkdir "$LOCKDIR" 2>/dev/null; then
  HOLDER="$(cat "$LOCKDIR/pid" 2>/dev/null || true)"
  if [ -n "$HOLDER" ] && kill -0 "$HOLDER" 2>/dev/null; then
    die "a dispatch to '$PROJECT' is already in flight (pid $HOLDER)"
  fi
  rm -rf "$LOCKDIR"
  mkdir "$LOCKDIR" 2>/dev/null || die "a dispatch to '$PROJECT' is already in flight"
fi
echo $$ > "$LOCKDIR/pid"
trap 'rm -rf "$LOCKDIR" 2>/dev/null' EXIT

QUESTIONS="$PROJ_PATH/.claude/state/QUESTIONS.md"
Q_BEFORE=$({ wc -l < "$QUESTIONS"; } 2>/dev/null || echo 0)

# Staleness guard: delete any prior run's delivery receipt BEFORE this run, so a
# stale receipt can never be mistaken for this run's outcome. The post-run read
# (claudex-resolve.sh) also requires the receipt's session_id to match this run.
# Spec: docs/claudex-core.md §4.
RECEIPT="$PROJ_PATH/.claude/state/result.json"
ALT_RECEIPT="$PROJ_PATH/.agent-state/claudex/result.json"
rm -f "$RECEIPT" "$ALT_RECEIPT" 2>/dev/null || true

# Anchor for cross-model review (bin/codex-review.sh): the exact HEAD before
# this dispatch touches anything, so the reviewed range is precisely what the
# session lands — works whether the project commits to a branch or straight
# to main. Recorded on the task file (tail -1 wins) and in the run record.
PRE_SHA="$(git -C "$PROJ_PATH" rev-parse HEAD 2>/dev/null || true)"
[ -n "$PRE_SHA" ] && printf -- '- %s pre-dispatch HEAD: %s\n' "$(ts)" "$PRE_SHA" >> "$TASK_FILE"

# Delivery-receipt instruction injected into EVERY dispatch's system prompt so the
# worker self-reports a typed outcome (docs/claudex-core.md §4). Works regardless
# of whether a project's committed CLAUDE.md predates receipts — no fleet rollout.
# Known-trap injection — memory as an INPUT CONTRACT, not a suggestion. A fresh
# headless worker cannot be relied on to go read the project's defect classes,
# so the harness delivers them with the directive (the CEO-side analog of the
# project-side review-gate injection). Fresh dispatches only: a resumed session
# already carries its context. Capped so a bloated file can't blow the prompt;
# the worker is told where the full file lives in-repo.
MEMORY_SP=""
RF_FILE="$PROJ_PATH/.agent-memory/maintenance/recurring-failures.md"
RF_CAP=8000
if [ -z "$RESUME_SESSION" ] && [ -f "$RF_FILE" ]; then
  MEMORY_SP=$'\n\n''Known defect classes for this repo — from .agent-memory/maintenance/recurring-failures.md. Read these BEFORE changing anything; if your change touches one of these classes, say so in your work and verify against it:'$'\n\n'"$(head -c "$RF_CAP" "$RF_FILE")"
  if [ "$(wc -c < "$RF_FILE")" -gt "$RF_CAP" ]; then
    MEMORY_SP="$MEMORY_SP"$'\n\n'"[truncated at ${RF_CAP} chars — the full file is in-repo at .agent-memory/maintenance/recurring-failures.md]"
  fi
fi

RECEIPT_SP='claudex delivery receipt — REQUIRED as your final action before you finish: write a JSON receipt describing what you delivered so the harness can classify this run without guessing.
Preferred path: .agent-state/claudex/result.json when that directory exists. Compatibility path: .claude/state/result.json. If both directories exist, write the same receipt to both.
JSON shape: {"outcome":"<review_ready|done_no_code|blocked_needs_input|failed_retryable|failed_terminal>","summary":"<one line>","evidence":[{"kind":"commit","value":"<sha>"},{"kind":"test","command":"<cmd>","exit_code":0},{"kind":"pr","value":"<url>"}],"questions":[{"text":"<question>","blocking":true}]}
Rules: review_ready = you landed code/artifacts; done_no_code = ran but nothing needed changing; blocked_needs_input = you need a human decision (fill questions[] AND also append the question to .claude/state/QUESTIONS.md as before); failed_retryable/terminal = you could not finish. Include only evidence you actually have (omit test evidence if you lack Bash permission). The receipt does NOT mark the task done — the harness still verifies.'

if [ "$DRIVER" = "claude" ]; then
  if [ -n "$RESUME_SESSION" ]; then
    RUNNER=(claude -p "$(goal_prompt "$RESUME_MSG")" --resume "$RESUME_SESSION" --permission-mode "$PERM_MODE" --output-format json)
    if [ -n "$GOAL" ]; then RUNNER+=(--append-system-prompt "$RESUME_MSG"$'\n\n'"$RECEIPT_SP"); else RUNNER+=(--append-system-prompt "$RECEIPT_SP"); fi   # always inject the receipt; GOAL body also rides the system prompt (under the 4000-char /goal cap)
    [ -n "$MODEL" ] && RUNNER+=(--model "$MODEL")
    event dispatch_resumed ",\"driver\":\"claude\",\"session\":\"$RESUME_SESSION\",\"permission_mode\":\"$PERM_MODE\"${MODEL:+,\"model\":\"$MODEL\"}"
    set_status dispatched "resumed session $RESUME_SESSION (driver=claude, mode=$PERM_MODE${MODEL:+, model=$MODEL})"
  else
    RUNNER=(claude -p "$(goal_prompt "$DIRECTIVE")" --permission-mode "$PERM_MODE" --output-format json)
    if [ -n "$GOAL" ]; then RUNNER+=(--append-system-prompt "$DIRECTIVE"$'\n\n'"$RECEIPT_SP$MEMORY_SP"); else RUNNER+=(--append-system-prompt "$RECEIPT_SP$MEMORY_SP"); fi    # always inject the receipt + known defect classes; GOAL body also rides the system prompt (under the 4000-char /goal cap)
    [ -n "$AGENT" ] && RUNNER+=(--agent "$AGENT")
    [ -n "$MODEL" ] && RUNNER+=(--model "$MODEL")
    event dispatch_started ",\"driver\":\"claude\",\"agent\":\"${AGENT:-default}\",\"permission_mode\":\"$PERM_MODE\"${MODEL:+,\"model\":\"$MODEL\"}"
    set_status dispatched "dispatched (driver=claude, agent=${AGENT:-default}, mode=$PERM_MODE${MODEL:+, model=$MODEL})"
  fi
  # Strip session-scoped auth/env injected when dispatch runs from inside a Claude
  # Code session, AND inject a long-lived OAuth token so the detached child never
  # hits the macOS-Keychain refresh cliff (~20h → 401). See bin/lib/claude-auth.sh.
  claudex_auth_prefix "dispatch.sh"
  RUNNER=("${CLAUDEX_ENV_PREFIX[@]}" "${RUNNER[@]}")
  command -v gtimeout >/dev/null && RUNNER=(gtimeout "$TIMEOUT" "${RUNNER[@]}")

  OUT="$(cd "$PROJ_PATH" && "${RUNNER[@]}" 2>>"$ROOT/.locks/dispatch-$PROJECT.stderr")"
  RC=$?
else
  source "$ROOT/bin/lib/codex-common.sh" || die "missing bin/lib/codex-common.sh"
  codex_preflight || die "codex CLI/auth preflight failed"

  CODEX_PROMPT="$CODEX_BOUNDARY"$'\n\n'
  [ -n "$AGENT" ] && CODEX_PROMPT="$CODEX_PROMPT""Harness role request: $AGENT. Follow the matching project guidance if present."$'\n\n'
  if [ -n "$GOAL" ]; then CODEX_PROMPT="$CODEX_PROMPT""Completion goal: $GOAL"$'\n\n'; fi
  if [ -n "$RESUME_SESSION" ]; then
    CODEX_PROMPT="$CODEX_PROMPT$RESUME_MSG"$'\n\n'"$RECEIPT_SP"
  else
    CODEX_PROMPT="$CODEX_PROMPT$DIRECTIVE"$'\n\n'"$RECEIPT_SP$MEMORY_SP"
  fi

  MSGFILE="$(mktemp "${TMPDIR:-/tmp}/claudex-codex-msg-XXXXXX")"
  JSONFILE="$(mktemp "${TMPDIR:-/tmp}/claudex-codex-json-XXXXXX")"
  case "$PERM_MODE" in
    bypassPermissions)
      CODEX_SANDBOX="danger-full-access"
      RUNNER=(codex exec --dangerously-bypass-approvals-and-sandbox --json --output-last-message "$MSGFILE")
      ;;
    plan|readOnly|readonly)
      CODEX_SANDBOX="read-only"
      RUNNER=(codex exec --sandbox read-only --ask-for-approval never --json --output-last-message "$MSGFILE")
      ;;
    *)
      CODEX_SANDBOX="workspace-write"
      RUNNER=(codex exec --sandbox workspace-write --ask-for-approval never --json --output-last-message "$MSGFILE")
      ;;
  esac
  [ "${CODEX_BYPASS_HOOK_TRUST:-0}" = "1" ] && RUNNER+=(--dangerously-bypass-hook-trust)
  [ -n "$MODEL" ] && RUNNER+=(-m "$MODEL")

  if [ -n "$RESUME_SESSION" ]; then
    RUNNER=(codex exec resume --json --output-last-message "$MSGFILE")
    [ "${CODEX_BYPASS_HOOK_TRUST:-0}" = "1" ] && RUNNER+=(--dangerously-bypass-hook-trust)
    [ -n "$MODEL" ] && RUNNER+=(-m "$MODEL")
    RUNNER+=("$RESUME_SESSION" "$CODEX_PROMPT")
    event dispatch_resumed ",\"driver\":\"codex\",\"session\":\"$RESUME_SESSION\",\"permission_mode\":\"$PERM_MODE\"${MODEL:+,\"model\":\"$MODEL\"}"
    set_status dispatched "resumed session $RESUME_SESSION (driver=codex, mode=$PERM_MODE${MODEL:+, model=$MODEL})"
  else
    RUNNER+=("$CODEX_PROMPT")
    event dispatch_started ",\"driver\":\"codex\",\"agent\":\"${AGENT:-default}\",\"permission_mode\":\"$PERM_MODE\",\"sandbox\":\"$CODEX_SANDBOX\"${MODEL:+,\"model\":\"$MODEL\"}"
    set_status dispatched "dispatched (driver=codex, agent=${AGENT:-default}, mode=$PERM_MODE, sandbox=$CODEX_SANDBOX${MODEL:+, model=$MODEL})"
  fi
  command -v gtimeout >/dev/null && RUNNER=(gtimeout "$TIMEOUT" "${RUNNER[@]}")

  (cd "$PROJ_PATH" && "${RUNNER[@]}" >"$JSONFILE" 2>>"$ROOT/.locks/dispatch-$PROJECT.stderr")
  RC=$?
  ANSWER="$(cat "$MSGFILE" 2>/dev/null)"
  CODEX_MODEL="${MODEL:-codex}"
  OUT="$(jq -s --arg answer "$ANSWER" --arg model "$CODEX_MODEL" --argjson rc "$RC" '
    def last_usage: ([.[] | select(.type=="turn.completed" and .usage) | .usage] | last // {});
    {
      session_id: ([.[] | select(.thread_id) | .thread_id][0] // ""),
      is_error: (($rc != 0) or (([.[] | select(.type=="turn.failed" or .type=="error")] | length) > 0)),
      num_turns: ([.[] | select(.type=="turn.started")] | length),
      result: $answer,
      total_cost_usd: null,
      usage: {
        input_tokens: (last_usage.input_tokens // 0),
        cache_read_input_tokens: (last_usage.cached_input_tokens // 0),
        cache_creation_input_tokens: (last_usage.cache_creation_input_tokens // 0),
        output_tokens: (last_usage.output_tokens // 0)
      },
      modelUsage: {($model): {}},
      duration_ms: null
    }
  ' "$JSONFILE" 2>/dev/null)"
  [ -n "$OUT" ] || OUT="$(jq -n --arg answer "$ANSWER" --arg model "$CODEX_MODEL" --argjson rc "$RC" '{session_id:"",is_error:($rc != 0),num_turns:0,result:$answer,total_cost_usd:null,usage:{input_tokens:0,cache_read_input_tokens:0,cache_creation_input_tokens:0,output_tokens:0},modelUsage:{($model):{}},duration_ms:null}')"
  rm -f "$MSGFILE" "$JSONFILE"
fi

SESSION_ID="$(echo "$OUT" | jq -r '.session_id // empty' 2>/dev/null | head -1)"
SESSION_ID="${SESSION_ID//[\"\\]/}"   # JSON-safe: interpolated into events.jsonl
COST="$(echo "$OUT" | jq -r '.total_cost_usd // empty' 2>/dev/null)"
case "$COST" in (''|*[!0-9.]*) COST="" ;; esac   # only a plain number may enter the JSON event
IS_ERROR="$(echo "$OUT" | jq -r '.is_error // false' 2>/dev/null)"
# On a pre-run bail the error text sits in .result (e.g. "Goal condition is limited
# to 4000 characters") — keep a one-line copy to surface in the no-run failure below.
RESULT_MSG="$(echo "$OUT" | jq -r '.result // empty' 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g' | cut -c1-200)"
[ -n "$SESSION_ID" ] && /usr/bin/sed -i '' "s/^session: .*/session: $SESSION_ID/" "$TASK_FILE"

# Per-run usage capture: model, tokens, turns, duration — plus a full run
# record under ledger/runs/ (ground truth for cost/usage reporting).
MODEL_USED=""; TOK_IN=""; TOK_OUT=""; NUM_TURNS=""; DURATION_S=""
if echo "$OUT" | jq -e . >/dev/null 2>&1; then
  MODEL_USED="$(echo "$OUT" | jq -r '(.modelUsage // {}) | keys | join("+")' 2>/dev/null | head -1)"
  MODEL_USED="${MODEL_USED//[\"\\]/}"   # JSON-safe: interpolated into events.jsonl
  TOK_IN="$(echo "$OUT" | jq -r '(.usage // {}) | ((.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0))' 2>/dev/null)"
  TOK_OUT="$(echo "$OUT" | jq -r '(.usage // {}).output_tokens // empty' 2>/dev/null)"
  NUM_TURNS="$(echo "$OUT" | jq -r '.num_turns // empty' 2>/dev/null)"
  DURATION_S="$(echo "$OUT" | jq -r 'if .duration_ms then (.duration_ms/1000|floor) else empty end' 2>/dev/null)"
  mkdir -p "$ROOT/ledger/runs"
  echo "$OUT" | jq --arg task "$TASK" --arg ts "$(ts)" --arg pre "$PRE_SHA" \
    '{task:$task, ts:$ts, pre_sha:$pre, session_id, is_error, num_turns, duration_ms, total_cost_usd, usage, modelUsage, result:((.result // "")[0:2000])}' \
    > "$ROOT/ledger/runs/$TASK-$(date -u +%Y%m%dT%H%M%SZ).json" 2>/dev/null || true
fi
case "$TOK_IN"  in (''|*[!0-9]*) TOK_IN=""  ;; esac
case "$TOK_OUT" in (''|*[!0-9]*) TOK_OUT="" ;; esac

Q_AFTER=$({ wc -l < "$QUESTIONS"; } 2>/dev/null || echo 0)
# NOTE: the "did the child actually run?" check (>=1 turn) now lives in
# claudex-resolve.sh as Tier 1 (no_run), keeping the liveness logic in one place.

# Two-tier resolution: the run envelope decides liveness; the worker's delivery
# receipt (if present and session-matched) refines a live-and-clean run. The
# decision is computed by claudex-resolve.sh (pure, unit-tested); this block owns
# only the user-facing status text, events, and notifications. The result is a
# strict superset of the previous classifier — no receipt => identical behaviour.
# Spec: docs/claudex-core.md §5.
QDELTA=$(( Q_AFTER - Q_BEFORE ))
RES="$("$ROOT/bin/claudex-resolve.sh" --rc "$RC" --turns "${NUM_TURNS:-}" --is-error "${IS_ERROR:-false}" --session "${SESSION_ID:-}" --proj "$PROJ_PATH" --qdelta "$QDELTA" 2>/dev/null)"
ST="$(echo "$RES"        | jq -r '.status    // "review"'     2>/dev/null)"
OUTCOME="$(echo "$RES"   | jq -r '.outcome   // "no_receipt"' 2>/dev/null)"
RETRYABLE="$(echo "$RES" | jq -r '.retryable // false'        2>/dev/null)"
SUMMARY="$(echo "$RES"   | jq -r '.summary   // ""'           2>/dev/null)"
EVIDENCE="$(echo "$RES"  | jq -rc '.evidence // []'           2>/dev/null)"
case "$RETRYABLE" in true|false) ;; *) RETRYABLE=false ;; esac

case "$ST" in
  stalled)
    set_status stalled "timed out after ${TIMEOUT}s"
    event dispatch_finished ",\"outcome\":\"timeout\",\"status\":\"stalled\",\"session\":\"$SESSION_ID\""
    "$ROOT/bin/notify.sh" "$TASK stalled" "$PROJECT dispatch timed out" ;;
  blocked-needs-input)
    set_status blocked-needs-input "session asked a question${SUMMARY:+ — $SUMMARY} (see $QUESTIONS)"
    event dispatch_finished ",\"outcome\":\"$OUTCOME\",\"status\":\"blocked-needs-input\",\"session\":\"$SESSION_ID\""
    # Mint a first-class Q-NNNN per receipt question (docs/claudex-core.md §9). The
    # legacy QUESTIONS.md path carries no structured questions and is unchanged.
    QCOUNT="$(echo "$RES" | jq '(.questions // []) | length' 2>/dev/null || echo 0)"
    qi=0; while [ "${QCOUNT:-0}" -gt 0 ] && [ "$qi" -lt "$QCOUNT" ]; do
      qtext="$(echo "$RES" | jq -r ".questions[$qi].text // empty" 2>/dev/null)"
      qblock="$(echo "$RES" | jq -r "if .questions[$qi].blocking==false then \"false\" else \"true\" end" 2>/dev/null)"
      [ -n "$qtext" ] && "$ROOT/bin/claudex-question.sh" open "$TASK" "$SESSION_ID" "$qtext" "$qblock" >/dev/null 2>&1 || true
      qi=$((qi+1))
    done
    "$ROOT/bin/notify.sh" "$TASK needs input" "${SUMMARY:-$PROJECT has a question}" ;;
  failed)
    case "$OUTCOME" in
      no_run)
        if [ "$DRIVER" = "claude" ] && [ -n "$RESUME_SESSION" ]; then
          HINT=" — resume of session $RESUME_SESSION produced no turns; the transcript exists but claude --resume still bailed (corrupt/locked session or a CLI-version mismatch), not a generic /goal bail"
        elif [ "$DRIVER" = "codex" ] && [ -n "$RESUME_SESSION" ]; then
          HINT=" — Codex resume of thread $RESUME_SESSION produced no turns"
        else
          HINT=""
        fi
        MSG="dispatch NEVER RAN — 0 turns (driver=$DRIVER, model=${MODEL_USED:-?}, cost=\$${COST:-0}, rc=$RC)${RESULT_MSG:+ — $RESULT_MSG}$HINT";;
      run_error) MSG="run errored (rc=$RC)${RESULT_MSG:+ — $RESULT_MSG}";;
      *)         MSG="worker reported failure (outcome=$OUTCOME, retryable=$RETRYABLE)${SUMMARY:+ — $SUMMARY}";;
    esac
    set_status failed "$MSG"
    event dispatch_finished ",\"outcome\":\"$OUTCOME\",\"status\":\"failed\",\"retryable\":$RETRYABLE,\"session\":\"$SESSION_ID\""
    "$ROOT/bin/notify.sh" "$TASK FAILED" "$MSG" ;;
  review|*)
    set_status review "session claims done (outcome=$OUTCOME)${SUMMARY:+ — $SUMMARY} — verify against git log + CHANGELOG.agent.md${COST:+ (cost \$$COST)}"
    [ "$EVIDENCE" != "[]" ] && [ -n "$EVIDENCE" ] && printf -- '- %s receipt evidence: %s\n' "$(ts)" "$EVIDENCE" >> "$TASK_FILE"
    event dispatch_finished ",\"outcome\":\"$OUTCOME\",\"status\":\"review\",\"session\":\"$SESSION_ID\"${COST:+,\"cost_usd\":$COST}"
    "$ROOT/bin/notify.sh" "$TASK ready for review" "${SUMMARY:-$PROJECT finished — verify before marking done}" ;;
esac

# Usage trail: one script-written line in the task file + one ledger event.
if [ -n "$MODEL_USED$TOK_IN$TOK_OUT$COST" ]; then
  printf -- '- %s usage: model=%s tokens_in=%s tokens_out=%s cost_usd=%s turns=%s duration_s=%s\n' \
    "$(ts)" "${MODEL_USED:-?}" "${TOK_IN:-?}" "${TOK_OUT:-?}" "${COST:-?}" "${NUM_TURNS:-?}" "${DURATION_S:-?}" >> "$TASK_FILE"
  event run_usage ",\"session\":\"$SESSION_ID\",\"model\":\"$MODEL_USED\",\"tokens_in\":${TOK_IN:-0},\"tokens_out\":${TOK_OUT:-0}${COST:+,\"cost_usd\":$COST}"
fi

echo "$OUT" | jq -r '.result // empty' 2>/dev/null || echo "$OUT"
