#!/bin/bash
# claudex-event.sh <event> <task> <project> [key=val | key:=rawjson ...]
#
# The typed front-door to ledger/events.jsonl. Validates the event type and the
# required base fields, builds JSON-safe payload, then delegates the locked write
# to append.sh (which stays content-agnostic). "Typed events" is enforced HERE,
# not in append.sh. Spec: docs/claudex-core.md §8.
#   key=val     → string field
#   key:=val    → raw JSON field (number/bool/object) e.g. cost_usd:=1.23 retryable:=true
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/bin/claudex-events.sh"
EVENT="${1:?usage: claudex-event.sh <event> <task> <project> [k=v|k:=json ...]}"
TASK="${2:?task required}"
PROJECT="${3:?project required}"
shift 3
case " $CLAUDEX_EVENTS " in *" $EVENT "*) ;; *) echo "claudex-event.sh: unknown event '$EVENT'" >&2; exit 2;; esac
command -v jq >/dev/null || { echo "claudex-event.sh: jq required" >&2; exit 2; }

TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
ARGS=(--arg ts "$TS" --arg event "$EVENT" --arg task "$TASK" --arg project "$PROJECT")
FILTER='{ts:$ts, event:$event, task:$task, project:$project}'
i=0
for kv in "$@"; do
  if [ "${kv#*:=}" != "$kv" ]; then            # key:=rawjson
    k="${kv%%:=*}"; v="${kv#*:=}"; vn="v$i"
    ARGS+=(--argjson "$vn" "$v"); FILTER="$FILTER + {\"$k\":\$$vn}"
  else                                          # key=string
    k="${kv%%=*}"; v="${kv#*=}"; vn="v$i"
    ARGS+=(--arg "$vn" "$v"); FILTER="$FILTER + {\"$k\":\$$vn}"
  fi
  i=$((i+1))
done

LINE="$(jq -nc "${ARGS[@]}" "$FILTER")" || { echo "claudex-event.sh: failed to build event JSON (bad rawjson value?)" >&2; exit 1; }
"$ROOT/bin/append.sh" "$ROOT/ledger/events.jsonl" "$LINE"
