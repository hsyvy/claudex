#!/bin/bash
# loop-audit.sh — read-only open-loop scanner (loop engineering, law 1).
# Spec: docs/proposals/loop-engineering.md #1 · registry: loops/*.md
#
# An open loop is an artifact with no terminal state past its loop's
# max_open_age_days: a stale `status: proposed` inbox item (L1), a ledger task
# stuck in `review` (L0), or a scorecard drop no board-meeting answered (L1).
# It also reports RATCHET DEBT (law 2): recurring-failure classes with no named
# mechanical check — informational, counted in the hardening ratio, never fatal.
#
# FLAG-ONLY by design: this script never mutates, dismisses, or closes anything
# (auto-dismiss is itself an autonomy decision — spec §5.3). Its only write is
# a `loop_audit` event via append.sh, same as sweep_completed.
# Exit: 0 = no open loops · 1 = open loops found · 2 = usage/env error.
# Run it from /sweep step 5, or standalone. `--no-event` skips the event write.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 2   # append.sh resolves its file arg against cwd; anchor it
EVENTS="$ROOT/ledger/events.jsonl"
command -v jq >/dev/null || { echo "loop-audit.sh: jq required" >&2; exit 2; }

WRITE_EVENT=yes
[ "${1:-}" = "--no-event" ] && WRITE_EVENT=no

# ── helpers ──────────────────────────────────────────────────────────────────
# Frontmatter value from a loops/ declaration (default if file/key missing).
loop_cfg() { # <loop-file> <key> <default>
  local v=""
  [ -f "$ROOT/loops/$1" ] && \
    v="$(awk -F': *' -v k="$2" 'NR<=12 && $1==k {print $2; exit}' "$ROOT/loops/$1")"
  v="$(printf '%s' "$v" | tr -cd '0-9')"
  echo "${v:-$3}"
}

# ISO date or timestamp → epoch seconds (BSD date first, GNU fallback).
epoch() {
  local t="$1"
  case "$t" in
    *T*) date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$t" +%s 2>/dev/null \
           || date -u -d "$t" +%s 2>/dev/null ;;
    ??????????) date -j -u -f "%Y-%m-%d" "${t}" +%s 2>/dev/null \
           || date -u -d "$t" +%s 2>/dev/null ;;
    *) return 1 ;;
  esac
}

NOW="$(date -u +%s)"
age_days() { echo $(( (NOW - $1) / 86400 )); }

# Simple frontmatter reader for inbox/task files (first block only).
fm() { # <file> <key>
  awk -F': *' -v k="$2" 'NR==1 && $0!="---" {exit} NR>1 && $0=="---" {exit}
    $1==k {sub(/^[^:]*: */,""); print; exit}' "$1"
}

L0_MAX="$(loop_cfg L0-inner.md    max_open_age_days 14)"
L1_MAX="$(loop_cfg L1-project.md  max_open_age_days 21)"

stale_proposals=0; stuck_review=0; unanswered_drops=0
ratchet_total=0; ratchet_unhardened=0

echo "loop-audit — open-loop scan (L0 max ${L0_MAX}d · L1 max ${L1_MAX}d)"
echo

# ── (a) L1: stale proposals — `status: proposed` older than L1_MAX ───────────
for f in "$ROOT"/inbox/*.md; do
  [ -f "$f" ] || continue
  [ "$(fm "$f" status)" = "proposed" ] || continue
  cap="$(fm "$f" captured)"; ep="$(epoch "${cap:-}")" || ep=""
  [ -z "$ep" ] && continue
  a="$(age_days "$ep")"
  if [ "$a" -gt "$L1_MAX" ]; then
    stale_proposals=$((stale_proposals+1))
    echo "OPEN-LOOP proposal  ${a}d  $(basename "$f")  — promote via /inbox or dismiss with a reason"
  fi
done

# ── (b) L0: review decay — tasks in `review` older than L0_MAX ───────────────
# Age = last status_changed→review event for the task; fallback: task created:.
for t in "$ROOT"/ledger/tasks/T-*.md; do
  [ -f "$t" ] || continue
  [ "$(fm "$t" status)" = "review" ] || continue
  id="$(fm "$t" id)"; proj="$(fm "$t" project)"
  ts=""
  [ -f "$EVENTS" ] && ts="$(jq -r --arg t "$id" \
    'select(.event=="status_changed" and .task==$t and .to=="review") | .ts' \
    "$EVENTS" 2>/dev/null | tail -1)"
  [ -z "$ts" ] && ts="$(fm "$t" created)"
  ep="$(epoch "${ts:-}")" || ep=""
  [ -z "$ep" ] && continue
  a="$(age_days "$ep")"
  if [ "$a" -gt "$L0_MAX" ]; then
    stuck_review=$((stuck_review+1))
    echo "OPEN-LOOP review    ${a}d  $id ($proj)  — decide in /sweep: close, re-dispatch, or fail-with-reason"
  fi
done

# ── (c) L1: scorecard drop with no board-meeting answer ──────────────────────
# A falling review_pass_rate between the last two history snapshots is a sensor
# firing; a `board_meeting` event for that project AFTER the drop closes it.
for h in "$ROOT"/registry/*.quality-history.jsonl; do
  [ -f "$h" ] || continue
  proj="$(basename "$h" .quality-history.jsonl)"
  [ "$(grep -c . "$h")" -ge 2 ] || continue
  pair="$(tail -2 "$h" | jq -s -c \
    'map({r:(.review_pass_rate // null), d:(.date // .as_of)}) | {p:.[0], l:.[1]}' 2>/dev/null)"
  [ -z "$pair" ] && continue
  prev="$(jq -r '.p.r' <<<"$pair")"; last="$(jq -r '.l.r' <<<"$pair")"
  dropd="$(jq -r '.l.d' <<<"$pair")"
  case "$prev$last" in *null*) continue ;; esac
  awk -v a="$last" -v b="$prev" 'BEGIN{exit !(a<b)}' || continue
  answered=0
  [ -f "$EVENTS" ] && answered="$(jq -r --arg p "$proj" --arg d "$dropd" \
    '[select(.event=="board_meeting" and .project==$p and .ts >= $d)] | length' \
    "$EVENTS" 2>/dev/null | awk '{s+=$1} END{print s+0}')"
  if [ "${answered:-0}" -eq 0 ]; then
    unanswered_drops=$((unanswered_drops+1))
    echo "OPEN-LOOP scorecard  $proj  pass-rate ${prev}→${last} on $dropd, no board_meeting since  — run /board-meeting $proj"
  fi
done

# ── (d) law 2: ratchet debt — recurring-failure classes without a guard ──────
# A class entry (top-level `- **Name.**` bullet) is hardened when its block
# names a mechanical check: `Guard:`/`Guarded by`, a test/ path, or `claudex
# validate` — an explicit guard reference, not any prose containing "guard"
# ("escape-guarded", "Unguarded" must not count).
scan_failures() { # <file> <label>
  local file="$1" label="$2"
  [ -f "$file" ] || return 0
  local out
  out="$(awk '
    /^- \*\*/ { if (name != "") print (hard ? "H" : "U") "\t" name
                name=$0; sub(/^- \*\*/,"",name); sub(/\*\*.*/,"",name); hard=0 }
    name != "" && (/[Gg]uard(ed by|s)?:/ || /Guarded by/ || /tests?\// || /claudex validate/) { hard=1 }
    END { if (name != "") print (hard ? "H" : "U") "\t" name }
  ' "$file")"
  [ -z "$out" ] && return 0
  local n_all n_un
  n_all="$(printf '%s\n' "$out" | grep -c .)"
  n_un="$(printf '%s\n' "$out" | grep -c '^U' || true)"
  ratchet_total=$((ratchet_total + n_all))
  ratchet_unhardened=$((ratchet_unhardened + n_un))
  if [ "$n_un" -gt 0 ]; then
    printf '%s\n' "$out" | awk -F'\t' -v l="$label" '$1=="U"{print "RATCHET-DEBT " l ": " $2 " — no named mechanical check (Guard:/test/validate)"}'
  fi
}

scan_failures "$ROOT/.agent-memory/maintenance/recurring-failures.md" "claudex"
if [ -f "$ROOT/paths.local.json" ]; then
  while IFS=$'\t' read -r proj path; do
    scan_failures "$path/.agent-memory/maintenance/recurring-failures.md" "$proj"
  done < <(jq -r 'to_entries[] | [.key, .value] | @tsv' "$ROOT/paths.local.json" 2>/dev/null)
fi

# ── summary + event ───────────────────────────────────────────────────────────
open=$((stale_proposals + stuck_review + unanswered_drops))
ratio="null"
[ "$ratchet_total" -gt 0 ] && \
  ratio="$(awk -v t="$ratchet_total" -v u="$ratchet_unhardened" 'BEGIN{printf "%.3f",(t-u)/t}')"

echo
echo "open loops: $open (proposals $stale_proposals · review $stuck_review · scorecard $unanswered_drops)"
echo "ratchet: $((ratchet_total - ratchet_unhardened))/$ratchet_total classes hardened (ratio ${ratio})"

if [ "$WRITE_EVENT" = yes ]; then
  "$ROOT/bin/append.sh" ledger/events.jsonl "$(jq -nc \
    --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --argjson sp "$stale_proposals" --argjson sr "$stuck_review" \
    --argjson ud "$unanswered_drops" --argjson ru "$ratchet_unhardened" \
    --argjson rt "$ratchet_total" --argjson ratio "$ratio" \
    '{ts:$ts, event:"loop_audit", stale_proposals:$sp, stuck_review:$sr,
      unanswered_drops:$ud, ratchet_unhardened:$ru, ratchet_total:$rt,
      hardening_ratio:$ratio}')"
fi

[ "$open" -eq 0 ] && exit 0 || exit 1
