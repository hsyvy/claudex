#!/bin/bash
# claudex-set-status.sh <task> <new-status> [reason]
#
# Validated lifecycle transition for OUT-OF-BAND status changes (CLI, /sweep,
# later the dashboard). Rejects any edge not in the graph, updates the task-file
# frontmatter + log, emits a typed status_changed event, and regenerates
# ledger/INDEX.md from truth so the view can never lag the task.
#
# NOTE: dispatch.sh keeps its own inline status writes (its transitions are valid
# by construction) but also regenerates the index — this primitive is the guarded
# path for everything else. Spec: docs/claudex-core.md §6–§7.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TASK="${1:?usage: claudex-set-status.sh <task> <status> [reason]}"
NEW="${2:?status required}"
REASON="${3:-}"
F="$ROOT/ledger/tasks/$TASK.md"
[ -f "$F" ] || { echo "claudex-set-status.sh: no task file $F" >&2; exit 1; }

VALID="open dispatched review blocked-needs-input stalled failed done"
# Lifecycle graph — "from>to" edges. Mirrors docs/claudex-core.md §6.
EDGES="open>dispatched dispatched>review dispatched>blocked-needs-input dispatched>stalled dispatched>failed blocked-needs-input>dispatched stalled>dispatched failed>dispatched review>done review>dispatched"

CUR="$(grep -E '^status:' "$F" | head -1 | sed 's/^status:[[:space:]]*//')"
PROJECT="$(grep -E '^project:' "$F" | head -1 | sed 's/^project:[[:space:]]*//')"

case " $VALID " in *" $NEW "*) ;; *) echo "claudex-set-status.sh: '$NEW' is not a valid status" >&2; exit 2;; esac
if [ "$CUR" != "$NEW" ]; then
  case " $EDGES " in
    *" $CUR>$NEW "*) ;;
    *) echo "claudex-set-status.sh: invalid transition '$CUR' -> '$NEW' for $TASK" >&2; exit 2;;
  esac
fi

TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
/usr/bin/sed -i '' "s/^status: .*/status: $NEW/" "$F"
printf -- '- %s status -> %s%s\n' "$TS" "$NEW" "${REASON:+ ($REASON)}" >> "$F"
"$ROOT/bin/claudex-event.sh" status_changed "$TASK" "${PROJECT:-unknown}" "from=$CUR" "to=$NEW" "reason=$REASON" >/dev/null 2>&1 || \
  echo "claudex-set-status.sh: WARNING — failed to append status_changed event" >&2
"$ROOT/bin/ledger-index.sh" >/dev/null
echo "$TASK: $CUR -> $NEW"
