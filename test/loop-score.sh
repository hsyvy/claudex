#!/bin/bash
# test/loop-score.sh — acceptance for bin/loop-score.sh (loop engineering law 3).
# The meta-loop sensor must derive honest numbers from events alone; lock the
# derivations (closure, latency, cost, reversal) + append-if-changed history.
# Sandboxed: throwaway root, no live ledger. Run: bash test/loop-score.sh
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "jq required" >&2; exit 2; }
PASS=0; FAIL=0
ok()  { if [ "$2" = "$3" ]; then echo "PASS  $1 ($2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected '$3', got '$2'"; FAIL=$((FAIL+1)); fi; }
okrc(){ ok "$1" "$2" "$3"; }

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
R="$WORK/root"
mkdir -p "$R/bin" "$R/ledger" "$R/registry" "$R/.locks"
cp "$REPO/bin/loop-score.sh" "$REPO/bin/append.sh" "$R/bin/"

# ── fixture: a tiny but complete event history ───────────────────────────────
# 2 tasks created; T-0001 done 2 days later; T-0002 never done.
# $10 total spend → $10/done. 1 board meeting. 2 autonomy runs, 1 reverted.
# 3 reviews: 2 PASS + 1 FAIL → 0.666. One loop_audit with 3 open loops.
cat > "$R/ledger/events.jsonl" <<'EOF'
{"ts":"2026-06-01T00:00:00Z","event":"task_created","task":"T-0001","project":"a"}
{"ts":"2026-06-01T00:00:00Z","event":"task_created","task":"T-0002","project":"a"}
{"ts":"2026-06-02T00:00:00Z","event":"run_usage","task":"T-0001","project":"a","cost_usd":10.0}
{"ts":"2026-06-03T00:00:00Z","event":"status_changed","task":"T-0001","project":"a","from":"review","to":"done"}
{"ts":"2026-06-04T00:00:00Z","event":"board_meeting","project":"a"}
{"ts":"2026-06-05T00:00:00Z","event":"autonomy_run","project":"claudex","outcome":"landed"}
{"ts":"2026-06-06T00:00:00Z","event":"autonomy_run","project":"claudex","outcome":"reverted"}
{"ts":"2026-06-07T00:00:00Z","event":"review_run","task":"T-0001","project":"a","verdict":"PASS"}
{"ts":"2026-06-08T00:00:00Z","event":"codex_review_done","task":"T-0001","project":"a","verdict":"PASS"}
{"ts":"2026-06-09T00:00:00Z","event":"review_run","task":"T-0002","project":"a","verdict":"FAIL"}
{"ts":"2026-06-10T00:00:00Z","event":"loop_audit","stale_proposals":1,"stuck_review":2,"unanswered_drops":0,"ratchet_unhardened":3,"ratchet_total":6,"hardening_ratio":0.5}
EOF

bash "$R/bin/loop-score.sh" >/dev/null 2>&1; rc=$?
okrc "runs clean" "$rc" 0
J="$R/registry/loops.quality.json"
[ -f "$J" ] && { echo "PASS  writes loops.quality.json"; PASS=$((PASS+1)); } \
  || { echo "FAIL  loops.quality.json missing"; FAIL=$((FAIL+1)); }

ok "l0_tasks_created"        "$(jq -r .l0_tasks_created "$J")" 2
ok "l0_tasks_done"           "$(jq -r .l0_tasks_done "$J")" 1
ok "l0_closure_rate"         "$(jq -r .l0_closure_rate "$J")" 0.5
ok "l0_median_days_to_done"  "$(jq -r .l0_median_days_to_done "$J")" 2
ok "l0_cost_per_done_usd"    "$(jq -r .l0_cost_per_done_usd "$J")" 10
ok "l1_board_meetings"       "$(jq -r .l1_board_meetings "$J")" 1
ok "l1_autonomy_runs"        "$(jq -r .l1_autonomy_runs "$J")" 2
ok "l1_reversal_rate"        "$(jq -r .l1_reversal_rate "$J")" 0.5
ok "l1_reviews_total"        "$(jq -r .l1_reviews_total "$J")" 3
ok "l1_review_pass_rate"     "$(jq -r .l1_review_pass_rate "$J")" 0.666
ok "l3 open_loops = sum of audit counts" "$(jq -r .l3_last_audit.open_loops "$J")" 3
ok "l3 hardening_ratio"      "$(jq -r .l3_last_audit.hardening_ratio "$J")" 0.5

# ── history: append-if-changed, not one-row-per-run ──────────────────────────
H="$R/registry/loops.quality-history.jsonl"
ok "first run wrote one history row" "$(grep -c . "$H")" 1
bash "$R/bin/loop-score.sh" >/dev/null 2>&1
ok "unchanged re-run appends nothing" "$(grep -c . "$H")" 1
echo '{"ts":"2026-06-11T00:00:00Z","event":"status_changed","task":"T-0002","project":"a","from":"review","to":"done"}' \
  >> "$R/ledger/events.jsonl"
bash "$R/bin/loop-score.sh" >/dev/null 2>&1
ok "changed metrics append a row" "$(grep -c . "$H")" 2
ok "closure rises to 1 after second done" "$(jq -r .l0_closure_rate "$J")" 1

# ── degenerate inputs ────────────────────────────────────────────────────────
R2="$WORK/root2"; mkdir -p "$R2/bin" "$R2/ledger" "$R2/registry" "$R2/.locks"
cp "$REPO/bin/loop-score.sh" "$REPO/bin/append.sh" "$R2/bin/"
bash "$R2/bin/loop-score.sh" >/dev/null 2>&1
okrc "no events.jsonl exits 0 (nothing to derive)" "$?" 0
: > "$R2/ledger/events.jsonl"
bash "$R2/bin/loop-score.sh" >/dev/null 2>&1; rc=$?
okrc "empty events exits 0" "$rc" 0
ok "empty events → null rates, no division blowup" \
   "$(jq -r '.l0_closure_rate' "$R2/registry/loops.quality.json")" null

echo "=================="
echo "PASS=$PASS  FAIL=$FAIL"
[ "$FAIL" = 0 ] && { echo "loop-score: ALL GREEN"; exit 0; } || { echo "loop-score: FAILED" >&2; exit 1; }
