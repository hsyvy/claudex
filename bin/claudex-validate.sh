#!/bin/bash
# claudex-validate.sh — fail-loud lint of ledger truth.
#
# A checker's worst bug is a SILENT FALSE-NEGATIVE (the memory-layer lesson), so
# every drift here is a hard failure with a printed reason; this tool never
# silently passes a malformed contract. Non-mutating. Run by /sweep (and CI).
# Spec: docs/claudex-core.md §11.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "claudex-validate.sh: jq required" >&2; exit 2; }
. "$ROOT/bin/claudex-events.sh"
ERR=0
WARNS=0
note() { echo "FAIL: $1" >&2; ERR=1; }
warn() { echo "WARN: $1" >&2; WARNS=$((WARNS+1)); }
fm() { grep -E "^$2:" "$1" 2>/dev/null | head -1 | sed "s/^$2:[[:space:]]*//"; }

VALID="open dispatched review blocked-needs-input stalled failed done"

# 1. Task files: required frontmatter, id matches filename, valid status.
for f in "$ROOT"/ledger/tasks/T-*.md; do
  [ -f "$f" ] || continue
  base="$(basename "$f" .md)"
  id="$(fm "$f" id)"; st="$(fm "$f" status)"; pr="$(fm "$f" project)"
  [ "$id" = "$base" ] || note "$base: id frontmatter '$id' != filename"
  [ -n "$pr" ] || note "$base: missing 'project'"
  case " $VALID " in *" $st "*) ;; *) note "$base: invalid status '$st'";; esac
done

# 2. INDEX must equal a fresh regeneration (the drift class we killed in §7).
TMPIDX="$(mktemp)"
"$ROOT/bin/ledger-index.sh" "$TMPIDX" >/dev/null 2>&1 || note "could not regenerate INDEX for comparison"
if ! diff -q "$TMPIDX" "$ROOT/ledger/INDEX.md" >/dev/null 2>&1; then
  note "ledger/INDEX.md is stale vs regeneration from task files (run: bin/ledger-index.sh)"
fi
rm -f "$TMPIDX"

# 3. events.jsonl: valid JSON, required base fields, known event type.
if [ -f "$ROOT/ledger/events.jsonl" ]; then
  n=0
  while IFS= read -r line; do
    n=$((n+1)); [ -z "$line" ] && continue
    if ! printf '%s' "$line" | jq -e . >/dev/null 2>&1; then note "events.jsonl line $n: invalid JSON"; continue; fi
    printf '%s' "$line" | jq -e '.ts and .event' >/dev/null 2>&1 || note "events.jsonl line $n: missing ts/event"
    ev="$(printf '%s' "$line" | jq -r '.event // ""')"
    case " $CLAUDEX_EVENTS " in *" $ev "*) ;; *) note "events.jsonl line $n: unknown event '$ev'";; esac
    # 'task' required for all but the known non-task-scoped events.
    case " $CLAUDEX_EVENTS_NO_TASK " in
      *" $ev "*) ;;
      *) printf '%s' "$line" | jq -e '.task' >/dev/null 2>&1 || note "events.jsonl line $n: missing task";;
    esac
  done < "$ROOT/ledger/events.jsonl"
fi

# 4. Questions: valid JSON, id matches filename, valid status, has a task.
for f in "$ROOT"/ledger/questions/Q-*.json; do
  [ -f "$f" ] || continue
  base="$(basename "$f" .json)"
  if ! jq -e . "$f" >/dev/null 2>&1; then note "$base: invalid JSON"; continue; fi
  qid="$(jq -r '.id // ""' "$f")"; qst="$(jq -r '.status // ""' "$f")"
  [ "$qid" = "$base" ] || note "$base: id '$qid' != filename"
  case "$qst" in open|answered) ;; *) note "$base: invalid question status '$qst'";; esac
  jq -e '.task' "$f" >/dev/null 2>&1 || note "$base: missing task"
done

# 5. UserTask graph: U records valid + bidirectional T links (no dangling either way).
for f in "$ROOT"/ledger/usertasks/U-*.json; do
  [ -f "$f" ] || continue
  base="$(basename "$f" .json)"
  if ! jq -e . "$f" >/dev/null 2>&1; then note "$base: invalid JSON"; continue; fi
  uid="$(jq -r '.id // ""' "$f")"
  [ "$uid" = "$base" ] || note "$base: id '$uid' != filename"
  for c in $(jq -r '.children[]?' "$f"); do
    cf="$ROOT/ledger/tasks/$c.md"; [ -f "$cf" ] || cf="$ROOT/ledger/archive/$c.md"
    if [ -f "$cf" ]; then
      cp="$(grep -E '^usertask:' "$cf" | head -1 | sed 's/^usertask:[[:space:]]*//')"
      [ "$cp" = "$base" ] || note "$base: child $c declares usertask '$cp' (expected $base)"
    else
      note "$base: child $c has no task file"
    fi
  done
done
# Every task that declares a usertask: back-ref must be listed by that U as a child.
# (`parent:` is the officer task->task key — out of scope here, left untouched.)
for f in "$ROOT"/ledger/tasks/T-*.md "$ROOT"/ledger/archive/T-*.md; do
  [ -f "$f" ] || continue
  p="$(grep -E '^usertask:' "$f" | head -1 | sed 's/^usertask:[[:space:]]*//')"
  if [ -z "$p" ] || [ "$p" = none ]; then continue; fi
  tid="$(basename "$f" .md)"; uf="$ROOT/ledger/usertasks/$p.json"
  if [ -f "$uf" ]; then
    jq -e --arg t "$tid" '.children | index($t)' "$uf" >/dev/null 2>&1 || note "$tid: parent $p does not list it as a child"
  else
    note "$tid: parent $p has no user-task record"
  fi
done

# 6. .agent-memory curated files: the memory contract must be structurally sound
#    (structural-index spec D2). A source_commit that is a branch name / foreign
#    sha makes staleness UNDETECTABLE — trusted-but-unverifiable memory is the
#    silent-false-clean class this tool exists to kill. Staleness itself is
#    memory-sync's job (drift, not defect); this lints only malformed contracts.
if [ -d "$ROOT/.agent-memory" ]; then
  while IFS= read -r f; do
    rel="${f#"$ROOT"/}"
    sc="$(grep -E '^[[:space:]]*source_commit:' "$f" 2>/dev/null | head -1 | sed 's/.*source_commit:[[:space:]]*//' | tr -d '"' | sed 's/[[:space:]]*#.*//; s/[[:space:]]*$//')"
    [ -n "$sc" ] || continue   # no frontmatter / no key → memory-sync's concern, not a malformed value
    if ! printf '%s' "$sc" | grep -qE '^[0-9a-f]{40}$'; then
      note "$rel: source_commit '$sc' is not a full 40-hex commit sha (branch names / short shas defeat staleness detection)"
    elif ! git -C "$ROOT" cat-file -e "$sc^{commit}" 2>/dev/null; then
      note "$rel: source_commit $sc not reachable in this repo's history"
    fi
  done < <(find "$ROOT/.agent-memory" -name '*.md' -not -path '*/journal/*' 2>/dev/null)
  # Vacuous tracks: globs that can never flag stale. Reuse memory-sync's parser
  # (it reads BOTH the flat and metadata:-nested frontmatter shapes agents write
  # — do NOT reimplement; a second, naiver parser is the recorded defect class)
  # and promote its structural advisories to hard failures.
  MEMSYNC="$ROOT/templates/agent-memory-kit/bin/memory-sync.sh"
  if [ -x "$MEMSYNC" ]; then
    MS_OUT="$("$MEMSYNC" "$ROOT" 2>/dev/null || true)"
    while IFS= read -r w; do
      [ -n "$w" ] && note "memory contract: ${w#- }"
    done < <(printf '%s\n' "$MS_OUT" | grep -E 'matches no path in repo history|parsed to no globs' || true)
  fi
fi

# 7. Dossier hygiene (WARN, not FAIL — the thin-pointer migration is in flight):
#    DESIGN §4 wants dossiers as thin pointers into each project's .agent-memory.
#    A ballooning Routing-notes log and unflushed 'for-flush' tags are open flush
#    loops — lessons captured CEO-side that the project's memory never absorbed.
for f in "$ROOT"/registry/*.md; do
  [ -f "$f" ] || continue
  base="$(basename "$f")"
  [ "$base" = "INDEX.md" ] && continue
  rn="$(awk '/^## Routing notes/{f=1;next} /^## /{f=0} f' "$f" | grep -c '^- ' || true)"
  [ "${rn:-0}" -gt 30 ] && warn "$base: Routing notes has $rn entries (DESIGN §4 thin-pointer cap ~30) — flush lessons into the project's .agent-memory and prune"
  ff="$(grep -ci 'for-flush' "$f" || true)"
  [ "${ff:-0}" -gt 0 ] && warn "$base: $ff unflushed 'for-flush' tag(s) — open flush loop; schedule a memory flush at next dispatch to this project"
done

if [ "$WARNS" -gt 0 ]; then echo "claudex validate: $WARNS warning(s)" >&2; fi
if [ "$ERR" = 0 ]; then echo "claudex validate: OK"; else echo "claudex validate: FAILED" >&2; fi
exit $ERR
