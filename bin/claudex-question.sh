#!/bin/bash
# claudex-question.sh — first-class Question (Q-NNNN) objects. Spec: docs/claudex-core.md §9.
#   open   <task> <session_id> <text> [blocking]   mint Q-NNNN + emit event (silent); echoes the id
#   answer <Q-id> <answer...>                       record answer + event, then resume the bound session
#   list   [--open]                                 list questions
# Storage: ledger/questions/Q-NNNN.json (one file per question, merge-friendly).
# Resume binds to the question's session_id — that's why it lives on the Q, not just the task.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "claudex-question.sh: jq required" >&2; exit 2; }
QDIR="$ROOT/ledger/questions"
ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }
fm() { grep -E "^$2:" "$1" 2>/dev/null | head -1 | sed "s/^$2:[[:space:]]*//"; }

cmd="${1:?usage: claudex-question.sh open|answer|list ...}"; [ $# -gt 0 ] && shift

case "$cmd" in
  open)
    TASK="${1:?usage: open <task> <session_id> <text> [blocking]}"
    SID="${2:-}"; TEXT="${3:?question text required}"; BLOCK="${4:-true}"
    case "$BLOCK" in true|false) ;; *) BLOCK=true;; esac
    PROJECT="$(fm "$ROOT/ledger/tasks/$TASK.md" project)"; PROJECT="${PROJECT:-unknown}"
    mkdir -p "$QDIR" "$ROOT/.locks"
    # Allocate Q-NNNN under lock (concurrent dispatches can mint at once).
    LOCK="$ROOT/.locks/q-id.lock"; acq=no
    for _ in $(seq 1 50); do
      if mkdir "$LOCK" 2>/dev/null; then acq=yes; break; fi
      pid="$(cat "$LOCK/pid" 2>/dev/null || echo)"; [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null && rm -rf "$LOCK" && continue
      sleep 0.1
    done
    [ "$acq" = yes ] || { echo "claudex-question.sh: could not acquire q-id lock" >&2; exit 1; }
    echo $$ > "$LOCK/pid"; trap 'rm -rf "$LOCK"' EXIT
    LAST="$(ls "$QDIR" 2>/dev/null | grep -E '^Q-[0-9]{4}\.json$' | sort | tail -1 | sed 's/^Q-0*//; s/\.json$//')"
    ID="$(printf 'Q-%04d' "$(( ${LAST:-0} + 1 ))")"
    NOW="$(ts)"
    jq -n --arg id "$ID" --arg task "$TASK" --arg project "$PROJECT" --arg sid "$SID" \
          --arg text "$TEXT" --argjson blocking "$BLOCK" --arg created "$NOW" \
      '{id:$id, task:$task, project:$project, session_id:$sid, text:$text, blocking:$blocking, status:"open", answer:null, created:$created, answered:null}' \
      > "$QDIR/$ID.json"
    rm -rf "$LOCK"; trap - EXIT
    "$ROOT/bin/claudex-event.sh" question_opened "$TASK" "$PROJECT" "question=$ID" >/dev/null 2>&1 || true
    echo "$ID"
    ;;
  answer)
    ID="${1:?usage: answer <Q-id> <answer...>}"; shift
    ANS="${*:?answer text required}"
    F="$QDIR/$ID.json"; [ -f "$F" ] || { echo "claudex-question.sh: no question $ID" >&2; exit 1; }
    TASK="$(jq -r '.task' "$F")"; PROJECT="$(jq -r '.project' "$F")"; SID="$(jq -r '.session_id // ""' "$F")"
    NOW="$(ts)"
    tmp="$(mktemp)"; jq --arg a "$ANS" --arg t "$NOW" '.status="answered" | .answer=$a | .answered=$t' "$F" > "$tmp" && mv "$tmp" "$F"
    "$ROOT/bin/claudex-event.sh" question_answered "$TASK" "$PROJECT" "question=$ID" >/dev/null 2>&1 || true
    if [ -n "$SID" ] && [ "${CLAUDEX_NO_RESUME:-}" != 1 ]; then
      exec "$ROOT/bin/dispatch.sh" "$PROJECT" "$TASK" --resume "$SID" "$ANS"
    fi
    echo "$ID answered${SID:+ (resume: bin/dispatch.sh $PROJECT $TASK --resume $SID \"...\")}"
    ;;
  list)
    OPENONLY=""; [ "${1:-}" = "--open" ] && OPENONLY=1
    [ -d "$QDIR" ] || { echo "(no questions)"; exit 0; }
    found=0
    for f in "$QDIR"/Q-*.json; do
      [ -f "$f" ] || continue
      st="$(jq -r '.status' "$f")"; [ -n "$OPENONLY" ] && [ "$st" != open ] && continue
      printf '%s  [%s]  %s  %s\n' "$(jq -r '.id' "$f")" "$st" "$(jq -r '.task' "$f")" "$(jq -r '.text' "$f")"; found=1
    done
    if [ "$found" = 0 ]; then echo "(no questions)"; fi
    ;;
  *) echo "claudex-question.sh: unknown subcommand '$cmd'" >&2; exit 2;;
esac
