#!/bin/bash
# loop-score.sh — the L3 meta-loop sensor (loop engineering, law 3).
# Spec: docs/proposals/loop-engineering.md #3 · registry: loops/L3-meta.md
#
# Derives PER-LOOP health metrics from the append-only event log — is the
# machine itself net-positive? — into registry/loops.quality.{json,-history.jsonl}.
# Same contract as quality-score.sh: pure derivation, read-only on the ledger,
# sole writer of its outputs, HONEST RAW METRICS (no composite score). Every
# input is an event another script wrote — a loop can never grade itself.
#
# Metrics:
#   L0 closure_rate        tasks done ÷ tasks created (terminal-state discipline)
#   L0 median_days_to_done task_created → status_changed(done), matched pairs
#   L0 cost_per_done_usd   total run_usage cost ÷ tasks done (cost per closed cycle)
#   L1 board_meetings / autonomy runs + reversal_rate (autonomy_run outcome)
#   L1 review pass-rate portfolio-wide (the gate loop's own health)
#   L3 open-loop trend     latest loop_audit counts (falling = discipline works)
# Consumers: /sweep step 5 (regenerate + surface), the monthly L3 pass.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 2   # append.sh resolves its file arg against cwd; anchor it
EVENTS="$ROOT/ledger/events.jsonl"
command -v jq >/dev/null || { echo "loop-score.sh: jq required" >&2; exit 2; }
[ -f "$EVENTS" ] || { echo "loop-score.sh: no events.jsonl yet" >&2; exit 0; }

now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
today="$(date -u +%Y-%m-%d)"

# -n is load-bearing: without it jq consumes the FIRST event as `.` and
# `[ inputs ]` silently drops it from every derivation.
metrics="$(jq -nc --arg ts "$now" '
  [ inputs ] as $e
  # ── L0: creation → done pairs ──
  | ($e | map(select(.event=="task_created" and .task != null)
              | {key:.task, value:.ts}) | from_entries) as $created
  | ($e | map(select(.event=="status_changed" and .to=="done" and .task != null)
              | {task:.task, ts:.ts}) | unique_by(.task)) as $done
  | ($created | length) as $n_created
  | ($done | length) as $n_done
  | ($done
     | map(select($created[.task] != null)
           | ((.ts | fromdateiso8601) - ($created[.task] | fromdateiso8601)) / 86400)
     | sort) as $lat
  | ($lat | length) as $nl
  | (if $nl > 0 then (($lat[($nl-1)/2 | floor] * 10 | floor) / 10) else null end) as $median_days
  | (($e | map(select(.event=="run_usage") | .cost_usd // 0 | numbers) | add // 0)) as $cost
  # ── L1: proposal + autonomy lane ──
  | ($e | map(select(.event=="board_meeting")) | length) as $bm
  | ($e | map(select(.event=="autonomy_run"))) as $ar
  | ($ar | map(select(.outcome=="reverted")) | length) as $rev
  | ($e | map(select(.event=="codex_review_done" or .event=="review_run"))) as $rv
  | ($rv | map(select(.verdict=="PASS")) | length) as $rp
  | ($rv | map(select(.verdict=="FAIL")) | length) as $rf
  # ── L3: last audit snapshot ──
  | ($e | map(select(.event=="loop_audit")) | last) as $audit
  | {
      as_of: $ts,
      l0_tasks_created: $n_created,
      l0_tasks_done: $n_done,
      l0_closure_rate: (if $n_created > 0 then (($n_done*1000/$n_created)|floor)/1000 else null end),
      l0_median_days_to_done: $median_days,
      l0_cost_usd: (($cost * 100 | floor) / 100),
      l0_cost_per_done_usd: (if $n_done > 0 then (($cost / $n_done) * 100 | floor) / 100 else null end),
      l1_board_meetings: $bm,
      l1_autonomy_runs: ($ar | length),
      l1_autonomy_reverted: $rev,
      l1_reversal_rate: (if ($ar|length) > 0 then (($rev*1000/($ar|length))|floor)/1000 else null end),
      l1_reviews_total: ($rp + $rf),
      l1_review_pass_rate: (if ($rp+$rf) > 0 then (($rp*1000/($rp+$rf))|floor)/1000 else null end),
      l3_last_audit: (if $audit != null then {
          ts: $audit.ts,
          open_loops: (($audit.stale_proposals // 0) + ($audit.stuck_review // 0) + ($audit.unanswered_drops // 0)),
          hardening_ratio: ($audit.hardening_ratio // null)
        } else null end)
    }
' < "$EVENTS")"

[ -z "$metrics" ] && { echo "loop-score.sh: derivation failed" >&2; exit 2; }
echo "$metrics" > "$ROOT/registry/loops.quality.json"

# Append-if-changed trend (a real change-series, not one row per /sweep).
hist="$ROOT/registry/loops.quality-history.jsonl"
sig() { jq -Sc 'del(.as_of, .date, .l3_last_audit.ts)'; }
cur_sig="$(printf '%s' "$metrics" | sig)"
prev_sig=""
[ -f "$hist" ] && prev_sig="$(tail -1 "$hist" | sig 2>/dev/null || true)"
if [ "$cur_sig" != "$prev_sig" ]; then
  "$ROOT/bin/append.sh" "registry/loops.quality-history.jsonl" \
    "$(jq -c --arg d "$today" '. + {date:$d}' <<<"$metrics")"
fi

jq -r '
  "loop-score — meta-loop health (as of \(.as_of))",
  "  L0  closure \(.l0_tasks_done)/\(.l0_tasks_created) (rate \(.l0_closure_rate // "—")) · median \(.l0_median_days_to_done // "—")d to done · $\(.l0_cost_per_done_usd // "—")/done",
  "  L1  board-meetings \(.l1_board_meetings) · autonomy runs \(.l1_autonomy_runs) (reverted \(.l1_autonomy_reverted), rate \(.l1_reversal_rate // "—")) · review pass-rate \(.l1_review_pass_rate // "—") of \(.l1_reviews_total)",
  "  L3  last audit: \(if .l3_last_audit then "\(.l3_last_audit.open_loops) open loops · hardening \(.l3_last_audit.hardening_ratio // "—") (\(.l3_last_audit.ts))" else "never run — run bin/loop-audit.sh" end)"
' <<<"$metrics"
