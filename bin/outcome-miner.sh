#!/bin/bash
# outcome-miner.sh — mine archived task files for lessons that never reached memory.
#
# The archive's ## Outcome / ## Reviews / ## Follow-ups prose is the richest
# outcome record the harness writes — and until this script, nothing ever read
# it back (quality-score.sh reads only events). This is the read-side of the
# memory loop: surface candidate defect classes / deferred work / process
# lessons per project, for /board-meeting seeds and memory-keeper flush specs.
#
# READ-ONLY. Never writes memory itself — admission into recurring-failures.md
# stays gated (memory-governance D6: recurring, expensive, surprising, or
# safety-critical), by the memory-keeper or a human. This script only mines.
#
#   outcome-miner.sh [<project>] [--limit N]
#
#   <project>   restrict to one project (registry name); default: all
#   --limit N   scan only the N newest archived tasks (default 50)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

PROJECT=""
LIMIT=50
while [ $# -gt 0 ]; do
  case "$1" in
    --limit) LIMIT="${2:-50}"; shift 2;;
    -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0;;
    *) PROJECT="$1"; shift;;
  esac
done

ARCHIVE="$ROOT/ledger/archive"
[ -d "$ARCHIVE" ] || { echo "outcome-miner: no archive at $ARCHIVE (nothing done yet?)" >&2; exit 0; }

fm() { grep -E "^$2:" "$1" 2>/dev/null | head -1 | sed "s/^$2:[[:space:]]*//" | tr -d '"'; }

# Section body between a header and the next KNOWN sibling — never a bare
# '/^## /' terminator (directives/outcomes embed '## ' subheadings).
section() { # $1=file $2=header
  awk -v h="^## $2" '$0 ~ h {f=1;next} /^## (Goal|Directive|Fix|Verification|Follow-ups|Reviews|Outcome|Log)/{f=0} f' "$1"
}

# A line is lesson-bearing if it names a defect class, a review failure, or
# work knowingly left behind. Tuned for recall over precision — a human/keeper
# triages; missing a real lesson is the worse error (silent-false-clean class).
LESSON_RE='DEFECT CLASS|defect class|LESSON|lesson|trap|residual|deferred|FAIL|blocker|regression|follow-up|left behind|workaround|flaky'

echo "# Outcome miner — candidate lessons from ledger/archive (read-only)"
echo
echo "Scope: ${PROJECT:-all projects} · newest $LIMIT archived tasks · source: ## Outcome / ## Reviews / ## Follow-ups"
echo "Admission into a project's recurring-failures.md stays gated (memory-keeper / human); this is raw ore, not curated memory."
echo

SCANNED=0; HITS=0
# Newest first: T-NNNN ids are monotonic, so reverse-sort by filename.
while IFS= read -r f; do
  [ -f "$f" ] || continue
  proj="$(fm "$f" project)"
  [ -n "$PROJECT" ] && [ "$proj" != "$PROJECT" ] && continue
  [ "$SCANNED" -ge "$LIMIT" ] && break
  SCANNED=$((SCANNED+1))

  LINES="$({ section "$f" Outcome; section "$f" Reviews; section "$f" Follow-ups; } \
    | grep -iE "$LESSON_RE" \
    | grep -viE '^[[:space:]]*(none|none yet|pending)[[:space:]]*$' \
    | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep -v '^$' | cut -c1-400)"
  [ -n "$LINES" ] || continue

  HITS=$((HITS+1))
  id="$(basename "$f" .md)"
  title="$(fm "$f" title)"
  echo "## $id · $proj — ${title:-untitled}"
  printf '%s\n' "$LINES" | while IFS= read -r l; do printf -- '- %s\n' "$l"; done
  echo
done < <(ls -1 "$ARCHIVE"/T-*.md 2>/dev/null | sort -r)

echo "---"
echo "Scanned $SCANNED archived task(s)${PROJECT:+ for $PROJECT}; $HITS with candidate lessons."
exit 0
