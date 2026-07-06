#!/bin/bash
# portfolio-snapshot.sh [--md] — assemble the cross-project portfolio snapshot.
#
# Roadmap #6 (docs/proposals/self-improving-factory.md) + the "measure outcomes,
# not process" lever: one deterministic, script-written view of every registered
# project — its declared NORTH STAR (dossier frontmatter `north_star:`, the
# outcome the project exists to move), quality scorecard, open-task pressure,
# rolling spend, and staleness. Writes gitignored registry/portfolio.json
# (--md prints a human table to stdout instead of/alongside).
#
# The script gathers FACTS ONLY (rule 5: scripts write truth). Ranking, focus,
# and kill/pause calls are CEO judgment made in /sweep and /board-meeting ON
# TOP of this snapshot — a script cannot judge impact; it can make the inputs
# undeniable (e.g. "90 days idle, $40 spent, north star unmoved").
# Read-only w.r.t. the ledger + registry prose. Idempotent.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EVENTS="$ROOT/ledger/events.jsonl"
INDEX="$ROOT/registry/INDEX.md"
OUT="$ROOT/registry/portfolio.json"
command -v jq >/dev/null || { echo "portfolio-snapshot.sh: jq required" >&2; exit 2; }
[ -f "$INDEX" ] || { echo "portfolio-snapshot.sh: no registry INDEX at $INDEX" >&2; exit 2; }

MD=0; [ "${1:-}" = "--md" ] && MD=1
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
CUT30="$(date -u -v-30d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '-30 days' +%Y-%m-%dT%H:%M:%SZ)"

fm() { grep -E "^$2:" "$1" 2>/dev/null | head -1 | sed -E "s/^$2:[[:space:]]*//; s/[[:space:]]+$//"; }

# Projects + status from the INDEX table (skip header/separator rows).
ROWS="$(grep -E '^\| [a-zA-Z0-9]' "$INDEX" | grep -v '^| project ')"

TMP="$(mktemp)"
echo "[]" > "$TMP"
while IFS='|' read -r _ proj _remote _purpose pstatus _rest; do
  proj="$(echo "$proj" | xargs)"; pstatus="$(echo "$pstatus" | xargs)"
  [ -n "$proj" ] || continue
  DOSSIER="$ROOT/registry/$proj.md"
  NS="$(fm "$DOSSIER" north_star)"
  QF="$ROOT/registry/$proj.quality.json"
  QUALITY="null"; [ -f "$QF" ] && QUALITY="$(cat "$QF")"

  # Task pressure from the live ledger (archive = done, excluded by location).
  COUNTS="$(grep -hE '^(status|project):' "$ROOT"/ledger/tasks/T-*.md 2>/dev/null \
    | paste - - 2>/dev/null | grep -F "project: $proj" \
    | grep -oE 'status: [a-z-]+' | sed 's/status: //' | sort | uniq -c \
    | awk '{printf "{\"%s\":%s}\n", $2, $1}' | jq -s 'add // {}')"
  [ -n "$COUNTS" ] || COUNTS="{}"

  # Spend + activity from the append-only event log.
  SPEND30=0; LASTTS="null"
  if [ -f "$EVENTS" ]; then
    SPEND30="$(jq -r --arg p "$proj" --arg cut "$CUT30" '
      select(.event=="run_usage" and .project==$p and .ts >= $cut) | .cost_usd // 0 | numbers
    ' "$EVENTS" | jq -s 'add // 0')"
    LASTTS="$(jq -r --arg p "$proj" 'select(.project==$p) | .ts' "$EVENTS" | sort | tail -1)"
    [ -n "$LASTTS" ] && LASTTS="\"$LASTTS\"" || LASTTS="null"
  fi

  jq --arg p "$proj" --arg st "$pstatus" --arg ns "$NS" \
     --argjson q "$QUALITY" --argjson tc "$COUNTS" \
     --argjson sp "$SPEND30" --argjson last "$LASTTS" --arg now "$NOW" '
    . + [{
      project: $p, status: $st,
      north_star: (if $ns == "" then null else $ns end),
      quality: $q, tasks: $tc, spend_30d_usd: ($sp | . * 100 | round / 100),
      last_activity: $last,
      days_idle: (if $last == null then null
        else (($now | sub("Z$";"") | strptime("%Y-%m-%dT%H:%M:%S") | mktime)
            - ($last | sub("Z$";"") | strptime("%Y-%m-%dT%H:%M:%S") | mktime)) / 86400 | floor
        end)
    }]' "$TMP" > "$TMP.new" && mv "$TMP.new" "$TMP"
done <<EOF
$ROWS
EOF

jq --arg now "$NOW" '{generated: $now, projects: .}' "$TMP" > "$OUT"
rm -f "$TMP"
N="$(jq '.projects | length' "$OUT")"
echo "portfolio-snapshot: $N project(s) -> $OUT"

if [ "$MD" = 1 ]; then
  echo
  jq -r '
    ["project","status","north star","pass","open/rev","$30d","idle d"],
    ["---","---","---","---","---","---","---"],
    (.projects[] | [
      .project, .status,
      ((.north_star // "—") | if length > 44 then .[:44] + "…" else . end),
      (.quality.review_pass_rate // "—" | tostring),
      "\(.tasks.open // 0)/\(.tasks.review // 0)",
      (.spend_30d_usd | tostring),
      (.days_idle // "—" | tostring)
    ]) | "| " + join(" | ") + " |"' "$OUT"
fi
