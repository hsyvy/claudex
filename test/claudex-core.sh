#!/bin/bash
# test/claudex-core.sh — offline acceptance suite for claudex core (M0–M4).
#
# Pure + sandboxed: no live-ledger dependency, no network, no real dispatch. Every
# mutation happens in a throwaway `mktemp -d` root with a copy of bin/. Run:
#     bash test/claudex-core.sh
# Exits non-zero if any case fails. Spec: docs/claudex-core.md.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "jq required" >&2; exit 2; }
PASS=0; FAIL=0
ok()  { if [ "$2" = "$3" ]; then echo "PASS  $1 ($2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected '$3', got '$2'"; FAIL=$((FAIL+1)); fi; }
okrc(){ if [ "$2" = "$3" ]; then echo "PASS  $1 (rc=$2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected rc=$3, got rc=$2"; FAIL=$((FAIL+1)); fi; }
field(){ echo "$1" | jq -r ".$2"; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

# A fake claudex root: copy of bin/ + empty ledger dirs + a no-op notify.
mksandbox() {
  local s="$1"
  mkdir -p "$s/bin" "$s/ledger/tasks" "$s/ledger/archive" "$s/ledger/usertasks" "$s/ledger/questions"
  cp "$REPO"/bin/claudex* "$REPO"/bin/append.sh "$REPO"/bin/ledger-index.sh "$s/bin/"
  printf '#!/bin/bash\nexit 0\n' > "$s/bin/notify.sh"; chmod +x "$s/bin/notify.sh"
  : > "$s/ledger/events.jsonl"
}
mktask() { cat > "$1/ledger/tasks/$2.md" <<EOF
---
id: $2
title: $3
status: $4
project: demo
session: none
retries: 0
---
# $3
EOF
}
setst() { /usr/bin/sed -i '' "s/^status: .*/status: $3/" "$1/ledger/tasks/$2.md"; }

echo "==================== M1: claudex-resolve (the triplet + more) ===================="
R="$REPO/bin/claudex-resolve.sh"; P="$WORK/m1proj"; mkdir -p "$P/.claude/state"; RJ="$P/.claude/state/result.json"
echo '{"session_id":"S1","outcome":"review_ready","summary":"shipped","evidence":[{"kind":"commit","value":"abc"}]}' > "$RJ"
out="$("$R" --rc 0 --turns 3 --is-error false --session S1 --proj "$P" --qdelta 0)"
ok "clean -> status"  "$(field "$out" status)"  "review"
ok "clean -> outcome" "$(field "$out" outcome)" "review_ready"
ok "clean -> evidence carried" "$(echo "$out" | jq -r '.evidence[0].value')" "abc"
out="$("$R" --rc 0 --turns 4 --is-error true --session S1 --proj "$P" --qdelta 0)"
ok "crashed -> status"  "$(field "$out" status)"  "failed"
ok "crashed -> outcome" "$(field "$out" outcome)" "run_error"
out="$("$R" --rc 124 --turns 0 --is-error false --session S1 --proj "$P" --qdelta 0)"
ok "timeout -> status"  "$(field "$out" status)"  "stalled"
ok "timeout -> outcome" "$(field "$out" outcome)" "timeout"
out="$("$R" --rc 0 --turns 0 --is-error false --session S1 --proj "$P" --qdelta 0)"
ok "no_run -> status"  "$(field "$out" status)"  "failed"
ok "no_run -> outcome" "$(field "$out" outcome)" "no_run"
out="$("$R" --rc 0 --turns 2 --is-error false --session S2 --proj "$P" --qdelta 0)"
ok "stale (session mismatch) -> ignored" "$(field "$out" outcome)" "no_receipt"
echo '{"session_id":"S1","outcome":"blocked_needs_input","questions":[{"text":"art or logo?","blocking":true}]}' > "$RJ"
out="$("$R" --rc 0 --turns 2 --is-error false --session S1 --proj "$P" --qdelta 0)"
ok "blocked receipt -> status" "$(field "$out" status)" "blocked-needs-input"
ok "blocked receipt -> question carried" "$(echo "$out" | jq -r '.questions[0].text')" "art or logo?"
echo '{"session_id":"S1","outcome":"done_no_code"}' > "$RJ"
ok "done_no_code -> review" "$("$R" --rc 0 --turns 2 --is-error false --session S1 --proj "$P" --qdelta 0 | jq -r .status)" "review"
echo '{"session_id":"S1","outcome":"failed_retryable"}' > "$RJ"
out="$("$R" --rc 0 --turns 2 --is-error false --session S1 --proj "$P" --qdelta 0)"
ok "failed_retryable -> retryable" "$(field "$out" retryable)" "true"
rm -f "$RJ"
out="$("$R" --rc 0 --turns 2 --is-error false --session S3 --proj "$P" --qdelta 1)"
ok "legacy q-delta -> blocked" "$(field "$out" status)" "blocked-needs-input"
out="$("$R" --rc 0 --turns 2 --is-error false --session S3 --proj "$P" --qdelta 0)"
ok "no-receipt clean -> review" "$(field "$out" outcome)" "no_receipt"
# M3 relax: receipt with NO session_id is trusted (pre-delete + lock guarantee freshness)
echo '{"outcome":"review_ready"}' > "$RJ"
ok "no-session receipt -> trusted" "$("$R" --rc 0 --turns 3 --is-error false --session ANY --proj "$P" --qdelta 0 | jq -r .outcome)" "review_ready"

echo ""
echo "==================== M0/M2: validate, set-status, event ===================="
S="$WORK/m02"; mksandbox "$S"
mktask "$S" T-0001 "first"  open
mktask "$S" T-0002 "second" review
"$S/bin/ledger-index.sh" >/dev/null
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate clean ledger" "$?" "0"
mktask "$S" T-0003 "bogus" notastatus; "$S/bin/ledger-index.sh" >/dev/null
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate rejects bad status" "$?" "1"
rm -f "$S/ledger/tasks/T-0003.md"; "$S/bin/ledger-index.sh" >/dev/null
echo "garbage" >> "$S/ledger/INDEX.md"
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate detects stale INDEX" "$?" "1"
"$S/bin/ledger-index.sh" >/dev/null
echo 'not json' >> "$S/ledger/events.jsonl"
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate rejects bad event JSON" "$?" "1"
: > "$S/ledger/events.jsonl"
"$S/bin/claudex-set-status.sh" T-0001 dispatched "kick" >/dev/null 2>&1; okrc "set-status open->dispatched" "$?" "0"
ok "  frontmatter updated" "$(grep -E '^status:' "$S/ledger/tasks/T-0001.md" | sed 's/status:[[:space:]]*//')" "dispatched"
ok "  INDEX reflects status" "$(grep T-0001 "$S/ledger/INDEX.md" | grep -c dispatched)" "1"
ok "  status_changed event" "$(grep -c '"event":"status_changed"' "$S/ledger/events.jsonl")" "1"
"$S/bin/claudex-set-status.sh" T-0001 done "skip" >/dev/null 2>&1; okrc "set-status rejects dispatched->done" "$?" "2"
"$S/bin/claudex-set-status.sh" T-0002 done "verified" >/dev/null 2>&1; okrc "set-status review->done" "$?" "0"
ok "  done dropped from INDEX" "$(grep -c T-0002 "$S/ledger/INDEX.md")" "0"
"$S/bin/claudex-event.sh" run_usage T-0001 demo cost_usd:=1.23 model=opus >/dev/null 2>&1; okrc "event run_usage (raw json)" "$?" "0"
ok "  cost_usd is number" "$(grep '"event":"run_usage"' "$S/ledger/events.jsonl" | tail -1 | jq -r '.cost_usd|type')" "number"
"$S/bin/claudex-event.sh" bogus_event T-0001 demo >/dev/null 2>&1; okrc "event rejects unknown type" "$?" "2"

echo ""
echo "==================== M3: Questions (Q-NNNN) lifecycle ===================="
S="$WORK/m3"; mksandbox "$S"
mktask "$S" T-0001 "demo" blocked-needs-input; "$S/bin/ledger-index.sh" >/dev/null
q1="$("$S/bin/claudex-question.sh" open T-0001 S1 "Art or logo?" true 2>/dev/null)"
ok "open mints Q-0001" "$q1" "Q-0001"
ok "  session bound" "$(jq -r .session_id "$S/ledger/questions/Q-0001.json")" "S1"
ok "  question_opened event" "$(grep -c '"event":"question_opened"' "$S/ledger/events.jsonl")" "1"
q2="$("$S/bin/claudex-question.sh" open T-0001 S1 "Second?" false 2>/dev/null)"
ok "open mints Q-0002" "$q2" "Q-0002"
ok "  blocking=false honoured" "$(jq -r .blocking "$S/ledger/questions/Q-0002.json")" "false"
ok "list --open shows 2" "$("$S/bin/claudex-question.sh" list --open | grep -c '^Q-')" "2"
CLAUDEX_NO_RESUME=1 "$S/bin/claudex-question.sh" answer Q-0001 "Use the logo" >/dev/null 2>&1; okrc "answer (no-resume)" "$?" "0"
ok "  status answered" "$(jq -r .status "$S/ledger/questions/Q-0001.json")" "answered"
ok "  question_answered event" "$(grep -c '"event":"question_answered"' "$S/ledger/events.jsonl")" "1"
ok "list --open now 1" "$("$S/bin/claudex-question.sh" list --open | grep -c '^Q-')" "1"
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate OK with Q files" "$?" "0"
tmp="$(mktemp)"; jq '.status="bogus"' "$S/ledger/questions/Q-0002.json" > "$tmp" && mv "$tmp" "$S/ledger/questions/Q-0002.json"
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate rejects bad Q status" "$?" "1"

echo ""
echo "==================== M4: UserTask (U-NNNN) graph ===================="
S="$WORK/m4"; mksandbox "$S"; U="$S/bin/claudex-usertask.sh"
uid="$("$U" new --inbox inbox/foo.md reminders "Polish bundle" 2>/dev/null)"
ok "new mints U-0001" "$uid" "U-0001"
ok "  starts new" "$(jq -r .status "$S/ledger/usertasks/U-0001.json")" "new"
ok "  inbox back-ref" "$(jq -r .inbox "$S/ledger/usertasks/U-0001.json")" "inbox/foo.md"
mktask "$S" T-0001 "polish" review
mktask "$S" T-0002 "onboard" open
"$U" link U-0001 T-0001 >/dev/null 2>&1; "$U" link U-0001 T-0002 >/dev/null 2>&1
ok "  children linked" "$(jq -r '.children|join(",")' "$S/ledger/usertasks/U-0001.json")" "T-0001,T-0002"
ok "  usertask: back-ref set" "$(grep -E '^usertask:' "$S/ledger/tasks/T-0001.md" | sed 's/usertask:[[:space:]]*//')" "U-0001"
ok "  officer parent: untouched" "$(grep -c '^parent:' "$S/ledger/tasks/T-0001.md")" "0"
ok "review+open -> in_progress" "$("$U" status U-0001)" "in_progress"
setst "$S" T-0002 done; setst "$S" T-0001 failed
ok "failed+done -> failed" "$("$U" status U-0001)" "failed"
setst "$S" T-0001 blocked-needs-input
ok "blocked beats failed -> needs_input" "$("$U" status U-0001)" "needs_input"
setst "$S" T-0001 done
ok "all done -> done" "$("$U" status U-0001)" "done"
mv "$S/ledger/tasks/T-0002.md" "$S/ledger/archive/T-0002.md"
ok "archive fallback resolves" "$("$U" status U-0001)" "done"
"$U" new siri "Direct question" >/dev/null 2>&1; "$U" set U-0002 dismissed >/dev/null 2>&1
ok "independent set honoured" "$("$U" status U-0002)" "dismissed"
"$S/bin/ledger-index.sh" >/dev/null
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate OK on sound graph" "$?" "0"
/usr/bin/sed -i '' '/^usertask:/d' "$S/ledger/tasks/T-0001.md"
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate catches broken back-link" "$?" "1"
"$U" link U-0001 T-0001 >/dev/null 2>&1
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate OK after relink" "$?" "0"
tmp="$(mktemp)"; jq '.children += ["T-9999"]' "$S/ledger/usertasks/U-0001.json" > "$tmp" && mv "$tmp" "$S/ledger/usertasks/U-0001.json"
"$S/bin/claudex-validate.sh" >/dev/null 2>&1; okrc "validate catches dangling child" "$?" "1"

echo ""
echo "==================== SUMMARY ===================="
echo "PASS=$PASS  FAIL=$FAIL"
[ "$FAIL" = 0 ] && echo "claudex-core: ALL GREEN" || echo "claudex-core: FAILURES" >&2
[ "$FAIL" = 0 ]
