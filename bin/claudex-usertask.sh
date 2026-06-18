#!/bin/bash
# claudex-usertask.sh — UserTask (U-NNNN) graph: the unit of user intent, parent
# of its T-NNNN children. Spec: docs/claudex-core.md §9.
#   new [--inbox <file>] <source> <title...>   mint U-NNNN, echo id
#   link <U-id> <T-id>                          add child + set task's parent + recompute status
#   status <U-id>                               recompute status from children (persist + echo)
#   set <U-id> <status>                         set an independent status (new|triaging|needs_input|dismissed|done)
#   show <U-id>                                 show the user task + its children
#   list [--open]                               list user tasks
#
# Storage: ledger/usertasks/U-NNNN.json (ledger-side, like tasks/ and questions/,
# so the record survives the inbox->processed move). The inbox file may carry a
# `usertask: U-NNNN` back-reference. Rollup = derive, blocked wins (user decision):
# all children done -> done; else any blocked -> needs_input; else any failed/
# stalled -> failed; else in_progress. Independent states apply only with 0 children.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "claudex-usertask.sh: jq required" >&2; exit 2; }
UDIR="$ROOT/ledger/usertasks"
LOCK="$ROOT/.locks/usertask.lock"
USTATUS="new triaging needs_input in_progress failed done dismissed"
ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }

acquire() { mkdir -p "$ROOT/.locks"
  for _ in $(seq 1 50); do
    if mkdir "$LOCK" 2>/dev/null; then echo $$ > "$LOCK/pid"; return 0; fi
    pid="$(cat "$LOCK/pid" 2>/dev/null || echo)"; [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null && rm -rf "$LOCK"
    sleep 0.1
  done
  echo "claudex-usertask.sh: could not acquire lock" >&2; return 1
}
release() { rm -rf "$LOCK"; }

# child task status — tasks/ first, then archive/ (done tasks move there).
child_status() {
  local t="$1" f
  f="$ROOT/ledger/tasks/$t.md"; [ -f "$f" ] || f="$ROOT/ledger/archive/$t.md"
  [ -f "$f" ] || { echo "missing"; return; }
  grep -E '^status:' "$f" | head -1 | sed 's/^status:[[:space:]]*//'
}

# derive status from a children JSON array; echoes "" when there are no children.
derive() {
  local kids="$1" all_done=true any_block=false any_fail=false n c st i=0
  n="$(echo "$kids" | jq 'length')"
  [ "$n" -eq 0 ] && { echo ""; return; }
  while [ "$i" -lt "$n" ]; do
    c="$(echo "$kids" | jq -r ".[$i]")"; st="$(child_status "$c")"
    [ "$st" != done ] && all_done=false
    [ "$st" = blocked-needs-input ] && any_block=true
    case "$st" in failed|stalled) any_fail=true;; esac
    i=$((i+1))
  done
  if   $all_done;  then echo done
  elif $any_block; then echo needs_input
  elif $any_fail;  then echo failed
  else echo in_progress; fi
}

cmd="${1:?usage: claudex-usertask.sh new|link|status|set|show|list ...}"; [ $# -gt 0 ] && shift

case "$cmd" in
  new)
    INBOX=""; [ "${1:-}" = "--inbox" ] && { INBOX="$2"; shift 2; }
    SOURCE="${1:?usage: new [--inbox <file>] <source> <title...>}"; shift
    TITLE="${*:?title required}"
    mkdir -p "$UDIR"
    acquire || exit 1; trap release EXIT
    LAST="$(ls "$UDIR" 2>/dev/null | grep -E '^U-[0-9]{4}\.json$' | sort | tail -1 | sed 's/^U-0*//; s/\.json$//')"
    ID="$(printf 'U-%04d' "$(( ${LAST:-0} + 1 ))")"
    NOW="$(ts)"
    jq -n --arg id "$ID" --arg src "$SOURCE" --arg title "$TITLE" --arg inbox "$INBOX" --arg created "$NOW" \
      '{id:$id, source:$src, title:$title, status:"new", children:[], inbox:$inbox, created:$created, updated:$created}' \
      > "$UDIR/$ID.json"
    release; trap - EXIT
    "$ROOT/bin/claudex-event.sh" usertask_created "$ID" "-" >/dev/null 2>&1 || true
    echo "$ID"
    ;;
  link)
    U="${1:?usage: link <U-id> <T-id>}"; T="${2:?T-id required}"
    UF="$UDIR/$U.json"; [ -f "$UF" ] || { echo "claudex-usertask.sh: no $U" >&2; exit 1; }
    TF="$ROOT/ledger/tasks/$T.md"; [ -f "$TF" ] || TF="$ROOT/ledger/archive/$T.md"
    [ -f "$TF" ] || { echo "claudex-usertask.sh: no task $T" >&2; exit 1; }
    acquire || exit 1; trap release EXIT
    tmp="$(mktemp)"; jq --arg t "$T" '.children = (.children + [$t] | unique)' "$UF" > "$tmp" && mv "$tmp" "$UF"
    # Back-reference on the task file via `usertask:` — NOT `parent:`, which the
    # officer layer (DESIGN §6) already uses for task->task hierarchy. Replace if
    # present, else insert right after the id: line.
    awk -v u="$U" '
      /^usertask:[[:space:]]/ { next }
      { print }
      /^id:[[:space:]]/ && !ins { print "usertask: " u; ins=1 }
    ' "$TF" > "$TF.tmp" && mv "$TF.tmp" "$TF"
    release; trap - EXIT
    "$0" status "$U" >/dev/null 2>&1 || true     # children changed -> recompute (own lock)
    echo "$U <- $T"
    ;;
  status)
    U="${1:?usage: status <U-id>}"; UF="$UDIR/$U.json"; [ -f "$UF" ] || { echo "no $U" >&2; exit 1; }
    d="$(derive "$(jq -c '.children // []' "$UF")")"
    if [ -n "$d" ]; then
      acquire || exit 1; trap release EXIT
      tmp="$(mktemp)"; jq --arg s "$d" --arg t "$(ts)" '.status=$s | .updated=$t' "$UF" > "$tmp" && mv "$tmp" "$UF"
      release; trap - EXIT
      "$ROOT/bin/claudex-event.sh" usertask_status "$U" "-" "to=$d" >/dev/null 2>&1 || true
      echo "$d"
    else
      jq -r '.status' "$UF"     # no children -> independent status, left as-is
    fi
    ;;
  set)
    U="${1:?usage: set <U-id> <status>}"; NEW="${2:?status required}"
    UF="$UDIR/$U.json"; [ -f "$UF" ] || { echo "no $U" >&2; exit 1; }
    case " $USTATUS " in *" $NEW "*) ;; *) echo "claudex-usertask.sh: invalid status '$NEW'" >&2; exit 2;; esac
    acquire || exit 1; trap release EXIT
    tmp="$(mktemp)"; jq --arg s "$NEW" --arg t "$(ts)" '.status=$s | .updated=$t' "$UF" > "$tmp" && mv "$tmp" "$UF"
    release; trap - EXIT
    "$ROOT/bin/claudex-event.sh" usertask_status "$U" "-" "to=$NEW" >/dev/null 2>&1 || true
    echo "$U -> $NEW"
    ;;
  show)
    U="${1:?usage: show <U-id>}"; UF="$UDIR/$U.json"; [ -f "$UF" ] || { echo "no $U" >&2; exit 1; }
    jq -r '"\(.id)  [\(.status)]  \(.title)\n  source: \(.source)   inbox: \(.inbox // "-")"' "$UF"
    for c in $(jq -r '.children[]?' "$UF"); do printf '  - %s  [%s]\n' "$c" "$(child_status "$c")"; done
    ;;
  list)
    OPENONLY=""; [ "${1:-}" = "--open" ] && OPENONLY=1
    [ -d "$UDIR" ] || { echo "(no user tasks)"; exit 0; }
    found=0
    for f in "$UDIR"/U-*.json; do
      [ -f "$f" ] || continue
      st="$(jq -r '.status' "$f")"
      if [ -n "$OPENONLY" ] && { [ "$st" = done ] || [ "$st" = dismissed ]; }; then continue; fi
      printf '%s  [%s]  (%s children)  %s\n' "$(jq -r '.id' "$f")" "$st" "$(jq -r '.children|length' "$f")" "$(jq -r '.title' "$f")"; found=1
    done
    if [ "$found" = 0 ]; then echo "(no user tasks)"; fi
    ;;
  *) echo "claudex-usertask.sh: unknown subcommand '$cmd'" >&2; exit 2;;
esac
