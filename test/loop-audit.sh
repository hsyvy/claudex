#!/bin/bash
# test/loop-audit.sh — acceptance for bin/loop-audit.sh (loop engineering law 1).
# The audit is a closure gate for the whole self-improvement machine; lock its
# behavior: what counts as an open loop, what stays clean, flag-only semantics.
# Sandboxed: throwaway root, no live ledger. Run: bash test/loop-audit.sh
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "jq required" >&2; exit 2; }
PASS=0; FAIL=0
okrc() { if [ "$2" = "$3" ]; then echo "PASS  $1 (rc=$2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected rc=$3, got rc=$2"; FAIL=$((FAIL+1)); fi; }
has()  { if echo "$2" | grep -qF "$3"; then echo "PASS  $1"; PASS=$((PASS+1)); else echo "FAIL  $1: '$3' not in output"; FAIL=$((FAIL+1)); fi; }
hasnt(){ if echo "$2" | grep -qF "$3"; then echo "FAIL  $1: unexpected '$3' in output"; FAIL=$((FAIL+1)); else echo "PASS  $1"; PASS=$((PASS+1)); fi; }

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

iso_ago() { # <days> → ISO timestamp <days> ago (BSD date, GNU fallback)
  date -j -u -v-"$1"d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "$1 days ago" +%Y-%m-%dT%H:%M:%SZ
}

mkroot() { # fresh sandbox root
  R="$WORK/root-$RANDOM"
  mkdir -p "$R/bin" "$R/loops" "$R/inbox" "$R/ledger/tasks" "$R/registry" \
           "$R/.agent-memory/maintenance" "$R/.locks"
  cp "$REPO/bin/loop-audit.sh" "$REPO/bin/append.sh" "$R/bin/"
  : > "$R/ledger/events.jsonl"
  printf -- '---\nloop: L0-inner\nmax_open_age_days: 14\n---\n' > "$R/loops/L0-inner.md"
  printf -- '---\nloop: L1-project\nmax_open_age_days: 21\n---\n' > "$R/loops/L1-project.md"
  echo "$R"
}

mkitem() { # <root> <name> <status> <days-ago>
  printf -- '---\nsource: board-meeting\ncaptured: %s\ntitle: t\nstatus: %s\n---\nbody\n' \
    "$(iso_ago "$4")" "$3" > "$1/inbox/$2.md"
}
mktask() { # <root> <id> <status> <created-days-ago>
  printf -- '---\nid: %s\ntitle: t\nstatus: %s\nproject: demo\ncreated: %s\n---\n' \
    "$2" "$3" "$(iso_ago "$4" | cut -c1-10)" > "$1/ledger/tasks/$2.md"
}

# ── clean root ────────────────────────────────────────────────────────────────
R="$(mkroot)"
out="$(bash "$R/bin/loop-audit.sh" --no-event 2>&1)"; rc=$?
okrc "clean root exits 0" "$rc" 0
has  "clean root reports zero" "$out" "open loops: 0"

# ── (a) stale proposals ──────────────────────────────────────────────────────
R="$(mkroot)"
mkitem "$R" old-prop proposed 30
mkitem "$R" new-prop proposed 2
mkitem "$R" old-new  new      40
out="$(bash "$R/bin/loop-audit.sh" --no-event 2>&1)"; rc=$?
okrc  "stale proposal exits 1" "$rc" 1
has   "30d proposal flagged"   "$out" "old-prop"
hasnt "2d proposal not flagged" "$out" "new-prop"
hasnt "status:new never flagged (not this loop's artifact)" "$out" "old-new"
has   "counts: proposals 1"    "$out" "proposals 1"

# ── (b) review decay ─────────────────────────────────────────────────────────
R="$(mkroot)"
mktask "$R" T-9001 review 40   # entered review 20d ago per event (created 40d)
mktask "$R" T-9002 review 40   # entered review 2d ago per event → fresh
mktask "$R" T-9003 review 30   # NO event → falls back to created (30d) → stale
mktask "$R" T-9004 open   40   # open, old → not a review-decay loop
printf '%s\n' \
  "{\"ts\":\"$(iso_ago 20)\",\"event\":\"status_changed\",\"task\":\"T-9001\",\"project\":\"demo\",\"from\":\"dispatched\",\"to\":\"review\"}" \
  "{\"ts\":\"$(iso_ago 2)\",\"event\":\"status_changed\",\"task\":\"T-9002\",\"project\":\"demo\",\"from\":\"dispatched\",\"to\":\"review\"}" \
  > "$R/ledger/events.jsonl"
out="$(bash "$R/bin/loop-audit.sh" --no-event 2>&1)"; rc=$?
okrc  "review decay exits 1" "$rc" 1
has   "20d-in-review flagged"      "$out" "T-9001"
hasnt "2d-in-review not flagged"   "$out" "T-9002"
has   "no-event fallback to created" "$out" "T-9003"
hasnt "old open task not flagged"  "$out" "T-9004"
has   "age from event not created (T-9001 is 20d not 40d)" "$out" "20d  T-9001"

# ── (c) scorecard drop ───────────────────────────────────────────────────────
R="$(mkroot)"
printf '%s\n' \
  '{"review_pass_rate":0.9,"date":"2026-06-01"}' \
  '{"review_pass_rate":0.5,"date":"2026-06-20"}' > "$R/registry/alpha.quality-history.jsonl"
out="$(bash "$R/bin/loop-audit.sh" --no-event 2>&1)"; rc=$?
okrc "unanswered drop exits 1" "$rc" 1
has  "drop flagged with projects + rates" "$out" "alpha  pass-rate 0.9→0.5"

# answered: a board_meeting event after the drop closes it
printf '%s\n' \
  '{"ts":"2026-06-21T00:00:00Z","event":"board_meeting","project":"alpha"}' > "$R/ledger/events.jsonl"
out="$(bash "$R/bin/loop-audit.sh" --no-event 2>&1)"; rc=$?
okrc  "answered drop exits 0" "$rc" 0
hasnt "answered drop not flagged" "$out" "OPEN-LOOP scorecard"

# rising pass-rate is never a drop
R="$(mkroot)"
printf '%s\n' \
  '{"review_pass_rate":0.5,"date":"2026-06-01"}' \
  '{"review_pass_rate":0.9,"date":"2026-06-20"}' > "$R/registry/beta.quality-history.jsonl"
out="$(bash "$R/bin/loop-audit.sh" --no-event 2>&1)"; rc=$?
okrc "rising rate exits 0" "$rc" 0

# null rates (no review history) are skipped, not compared
R="$(mkroot)"
printf '%s\n' \
  '{"review_pass_rate":null,"date":"2026-06-01"}' \
  '{"review_pass_rate":null,"date":"2026-06-20"}' > "$R/registry/gamma.quality-history.jsonl"
out="$(bash "$R/bin/loop-audit.sh" --no-event 2>&1)"; rc=$?
okrc "null rates exit 0" "$rc" 0

# ── (d) ratchet debt — informational, never fatal ────────────────────────────
R="$(mkroot)"
cat > "$R/.agent-memory/maintenance/recurring-failures.md" <<'EOF'
# Recurring failures
- **Guarded class.** Bad thing. Guard: test/guarded.sh keeps it out.
- **Unguarded class.** Other bad thing with no check yet.
EOF
out="$(bash "$R/bin/loop-audit.sh" --no-event 2>&1)"; rc=$?
okrc  "ratchet debt alone exits 0 (law-2 debt is not a law-1 open loop)" "$rc" 0
has   "unguarded class reported" "$out" "RATCHET-DEBT claudex: Unguarded class."
hasnt "guarded class not reported" "$out" "RATCHET-DEBT claudex: Guarded class."
has   "hardening ratio 1/2" "$out" "ratchet: 1/2 classes hardened"

# ── flag-only + event semantics ──────────────────────────────────────────────
R="$(mkroot)"
mkitem "$R" prop proposed 30
before="$(cat "$R/inbox/prop.md")"
bash "$R/bin/loop-audit.sh" >/dev/null 2>&1
[ "$(cat "$R/inbox/prop.md")" = "$before" ] \
  && { echo "PASS  audit never mutates the artifact"; PASS=$((PASS+1)); } \
  || { echo "FAIL  audit mutated an inbox item"; FAIL=$((FAIL+1)); }
ev="$(grep -c '"event":"loop_audit"' "$R/ledger/events.jsonl")"
okrc "default run appends exactly one loop_audit event" "$ev" 1
jq -e 'select(.event=="loop_audit") | .stale_proposals==1 and .stuck_review==0' \
  "$R/ledger/events.jsonl" >/dev/null \
  && { echo "PASS  event carries the counts"; PASS=$((PASS+1)); } \
  || { echo "FAIL  event counts wrong"; FAIL=$((FAIL+1)); }
R="$(mkroot)"
bash "$R/bin/loop-audit.sh" --no-event >/dev/null 2>&1
okrc "--no-event writes nothing" "$(grep -c '"event":"loop_audit"' "$R/ledger/events.jsonl" || true)" 0

# ── missing loops/ declarations → built-in defaults still work ───────────────
R="$(mkroot)"; rm -f "$R/loops/"*.md
mkitem "$R" prop proposed 30
out="$(bash "$R/bin/loop-audit.sh" --no-event 2>&1)"; rc=$?
okrc "defaults without loops/ files" "$rc" 1
has  "default thresholds in banner" "$out" "L0 max 14d · L1 max 21d"

echo "=================="
echo "PASS=$PASS  FAIL=$FAIL"
[ "$FAIL" = 0 ] && { echo "loop-audit: ALL GREEN"; exit 0; } || { echo "loop-audit: FAILED" >&2; exit 1; }
