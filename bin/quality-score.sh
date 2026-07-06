#!/bin/bash
# quality-score.sh [<project>] — derive a per-project quality scorecard from the
# append-only event log (ledger/events.jsonl) and write it to registry/.
#
# Roadmap #2 (docs/proposals/self-improving-factory.md): the signal that proves
# quality COMPOUNDS rather than drifts over many (eventually autonomous) edits.
# Review verdicts otherwise evaporate into ledger/archive — nothing aggregates them.
#
# Pure derivation over events the harness already writes: read-only on the ledger,
# the SOLE writer of registry/<project>.quality.{json,-history.jsonl}. A worker can
# never write its own score (the events are script-written), so the signal is
# gaming-resistant by construction. We emit HONEST RAW METRICS — no composite
# "score" (fake precision); inputs (resumes, blockers, fails) sit beside outputs
# (pass-rate) so a gamed output is visible next to its cost.
#
# Consumers: /board-meeting (a falling pass-rate / high resume-ratio seeds a
# proposal), /sweep (regenerates all), and the future autonomy dial (a floor).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EVENTS="$ROOT/ledger/events.jsonl"
command -v jq >/dev/null || { echo "quality-score.sh: jq required" >&2; exit 2; }
[ -f "$EVENTS" ] || { echo "quality-score.sh: no events.jsonl yet" >&2; exit 0; }

ONLY="${1:-}"   # optional single project; default = every project seen in the log

# Project list: distinct .project in the log, excluding the repo-less "-" sentinel
# (fusion/consult runs) and empties.
projects() {
  jq -r 'select(.project != null and .project != "-") | .project' "$EVENTS" \
    | sort -u
}

now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
today="$(date -u +%Y-%m-%d)"
printf '%-32s %8s %7s %6s %6s %8s %9s %9s\n' project reviews pass% resume blockers tasks cost_usd '$/done'

for p in $(projects); do
  [ -n "$ONLY" ] && [ "$p" != "$ONLY" ] && continue

  # One jq pass per project → a compact metrics object. Defensive against missing
  # fields/nulls. Verdicts come from BOTH review families (codex cross-review +
  # the built-in /code-review|/security-review run). blockers/minors are numeric
  # only on codex_review_done; sum where present.
  # -n is load-bearing: without it jq consumes the FIRST event as `.` and
  # `[ inputs ]` silently drops it from every derivation.
  metrics="$(jq -nc --arg p "$p" --arg ts "$now" '
    [ inputs ] | map(select(.project == $p)) as $e
    | ($e | map(select(.event=="codex_review_done" or .event=="review_run"))) as $rv
    | ($rv | map(select(.verdict=="PASS")) | length) as $pass
    | ($rv | map(select(.verdict=="FAIL")) | length) as $fail
    | ($e | map(select(.event=="dispatch_started")) | length) as $ds
    | ($e | map(select(.event=="dispatch_resumed")) | length) as $dr
    | ($e | map(select(.event=="status_changed" and .to=="done") | .task) | unique | length) as $done
    | (($e | map(select(.event=="run_usage") | .cost_usd // 0 | numbers) | add // 0)) as $cost
    | {
        project: $p,
        as_of: $ts,
        reviews_total: ($pass + $fail),
        reviews_pass: $pass,
        reviews_fail: $fail,
        review_pass_rate: (if ($pass+$fail) > 0 then (($pass*1000/($pass+$fail))|floor)/1000 else null end),
        blockers_total: ($rv | map(.blockers // 0 | numbers) | add // 0),
        minors_total:   ($rv | map(.minors   // 0 | numbers) | add // 0),
        dispatch_started: $ds,
        dispatch_resumed: $dr,
        resume_ratio: (if $ds > 0 then (($dr*1000/$ds)|floor)/1000 else null end),
        tasks_touched: ($e | map(.task // empty) | unique | length),
        tasks_done: $done,
        cost_usd: (($cost * 100 | floor) / 100),
        cost_per_done_usd: (if $done > 0 then (($cost / $done) * 100 | floor) / 100 else null end),
        last_event: ($e | map(.ts) | max)
      }
  ' < "$EVENTS")"

  [ -z "$metrics" ] && continue
  echo "$metrics" > "$ROOT/registry/$p.quality.json"

  # Append a trend snapshot only when the metrics changed since the last one, so
  # the history is a real change-series, not one row per /sweep. Compare on all
  # fields except the as_of/last_event timestamps.
  hist="$ROOT/registry/$p.quality-history.jsonl"
  sig() { jq -Sc 'del(.as_of, .last_event, .date)'; }
  cur_sig="$(printf '%s' "$metrics" | sig)"
  prev_sig=""
  [ -f "$hist" ] && prev_sig="$(tail -1 "$hist" | sig 2>/dev/null || true)"
  if [ "$cur_sig" != "$prev_sig" ]; then
    "$ROOT/bin/append.sh" "registry/$p.quality-history.jsonl" "$(jq -c --arg d "$today" '. + {date:$d}' <<<"$metrics")"
  fi

  printf '%-32s %8s %6s%% %6s %8s %5s %9s %9s\n' \
    "$p" \
    "$(jq -r '.reviews_total' <<<"$metrics")" \
    "$(jq -r '.review_pass_rate // "—" | if type=="number" then (.*100|floor) else . end' <<<"$metrics")" \
    "$(jq -r '.resume_ratio // "—"' <<<"$metrics")" \
    "$(jq -r '.blockers_total' <<<"$metrics")" \
    "$(jq -r '.tasks_touched' <<<"$metrics")" \
    "$(jq -r '.cost_usd' <<<"$metrics")" \
    "$(jq -r '.cost_per_done_usd // "—"' <<<"$metrics")"
done
