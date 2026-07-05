#!/bin/bash
# test/auto-close.sh — the review→done auto-close gate is a safety gate; lock its
# behavior. Sandboxed (mktemp root, copied bin/, stubbed gh) — no live ledger, no
# network. Asserts exit codes (0=PASS, 1=GATE, 2=error) + --apply mutations.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0; FAIL=0
okrc(){ if [ "$2" = "$3" ]; then echo "PASS  $1 (rc=$2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected rc=$3, got rc=$2"; FAIL=$((FAIL+1)); fi; }
ok()  { if [ "$2" = "$3" ]; then echo "PASS  $1"; PASS=$((PASS+1)); else echo "FAIL  $1: expected '$3', got '$2'"; FAIL=$((FAIL+1)); fi; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

# Sandbox root: copied bin/ + empty ledger + policies + a gh stub whose answer
# comes from $WORK/gh-state (MERGED/OPEN/CLOSED/absent=empty).
S="$WORK/root"
mkdir -p "$S/bin" "$S/ledger/tasks" "$S/ledger/archive" "$S/stubbin"
cp "$REPO/bin/auto-close-check.sh" "$REPO/bin/claudex-set-status.sh" \
   "$REPO/bin/claudex-event.sh" "$REPO/bin/claudex-events.sh" \
   "$REPO/bin/append.sh" "$REPO/bin/ledger-index.sh" "$REPO/bin/claudex-data" "$S/bin/"
printf '#!/bin/bash\nexit 0\n' > "$S/bin/notify.sh"; chmod +x "$S/bin/notify.sh"
: > "$S/ledger/events.jsonl"
printf 'autoclose: on\n' > "$S/policies.md"
cat > "$S/stubbin/gh" <<'EOF'
#!/bin/bash
cat "$GH_STATE_FILE" 2>/dev/null
EOF
chmod +x "$S/stubbin/gh"
export PATH="$S/stubbin:$PATH"
export GH_STATE_FILE="$WORK/gh-state"
AC="$S/bin/auto-close-check.sh"

# mktask <id> <status> <extra-frontmatter> <body>
mktask() {
  { printf -- '---\nid: %s\ntitle: t\nstatus: %s\nproject: demo\nsession: none\nretries: 0\n' "$1" "$2"
    [ -n "$3" ] && printf '%s\n' "$3"
    printf -- '---\n# t\n\n%s\n' "$4"
  } > "$S/ledger/tasks/$1.md"
}
GREEN_REVIEWS=$'## Reviews\n- verifier (2026-07-01): **VERIFIED** — all items evidenced.\n- code-reviewer (2026-07-01): **PASS**, no blockers.\n\n## Outcome\nDelivered and verified.'

echo "==================== gate conditions ===================="
# Master switch off → GATE.
printf 'autoclose: off\n' > "$S/policies.md"
mktask T-9001 review "" "$GREEN_REVIEWS"
"$AC" T-9001 >/dev/null 2>&1; okrc "switch off gates" $? 1
printf 'autoclose: on\n' > "$S/policies.md"

# Missing task → error; non-review status → GATE.
"$AC" T-9999 >/dev/null 2>&1; okrc "missing task errors" $? 2
mktask T-9002 dispatched "" "$GREEN_REVIEWS"
"$AC" T-9002 >/dev/null 2>&1; okrc "non-review gates" $? 1

# No Reviews section / no verifier / verifier not VERIFIED → GATE.
mktask T-9003 review "" "just a body"
"$AC" T-9003 >/dev/null 2>&1; okrc "no reviews gates" $? 1
mktask T-9004 review "" $'## Reviews\n- code-reviewer: **PASS**'
"$AC" T-9004 >/dev/null 2>&1; okrc "no verifier gates" $? 1
mktask T-9005 review "" $'## Reviews\n- verifier: could not verify, evidence missing'
"$AC" T-9005 >/dev/null 2>&1; okrc "unverified gates" $? 1

# officer cto with no code-reviewer → GATE; last-mention-wins on FAIL→PASS.
mktask T-9006 review "officer: cto" $'## Reviews\n- verifier: **VERIFIED**'
"$AC" T-9006 >/dev/null 2>&1; okrc "cto needs code-reviewer" $? 1
mktask T-9007 review "officer: cto" $'## Reviews\n- verifier: **VERIFIED**\n- code-reviewer: **FAIL** (2 blockers)\n- code-reviewer re-review: **PASS** after corrections'
"$AC" T-9007 >/dev/null 2>&1; okrc "FAIL-then-PASS passes (last wins)" $? 0
mktask T-9008 review "officer: cto" $'## Reviews\n- verifier: **VERIFIED**\n- code-reviewer: **PASS**\n- code-reviewer re-review: **FAIL** (regression)'
"$AC" T-9008 >/dev/null 2>&1; okrc "PASS-then-FAIL gates (last wins)" $? 1

# security-reviewer: optional, but a recorded last-FAIL gates; "skipped" passes.
mktask T-9009 review "" $'## Reviews\n- verifier: **VERIFIED**\n- security-reviewer: **FAIL** (1 blocker)'
"$AC" T-9009 >/dev/null 2>&1; okrc "security FAIL gates" $? 1
mktask T-9010 review "" $'## Reviews\n- verifier: **VERIFIED**\n- security-reviewer: skipped — no security surface'
"$AC" T-9010 >/dev/null 2>&1; okrc "security skipped passes" $? 0

echo "==================== human-gate markers ===================="
mktask T-9011 review "" $'## Reviews\n- verifier: **VERIFIED** [NEEDS-HUMAN]'
"$AC" T-9011 >/dev/null 2>&1; okrc "NEEDS-HUMAN gates" $? 1
mktask T-9012 review "" $'## Reviews\n- verifier: **VERIFIED** — code fine; on-device behavior gate remains (user)'
"$AC" T-9012 >/dev/null 2>&1; okrc "on-device gates" $? 1
mktask T-9013 review "" $'## Reviews\n- verifier: **VERIFIED**\n\n## Outcome\nDone, but human smoke test pending.'
"$AC" T-9013 >/dev/null 2>&1; okrc "human smoke gates" $? 1
mktask T-9014 review "" $'## Reviews\n- verifier: **VERIFIED**\n\n## Open decision (blocks done)\nMerge strategy needs the user.'
"$AC" T-9014 >/dev/null 2>&1; okrc "open decision gates" $? 1
mktask T-9015 review "" $'## Reviews\n- verifier: **VERIFIED**\n\n## Open decision\nnone'
"$AC" T-9015 >/dev/null 2>&1; okrc "empty open decision passes" $? 0
mktask T-9022 review "" $'## Reviews\n- verifier: **VERIFIED** — item 9 (visual feel) = PENDING user play-test.'
"$AC" T-9022 >/dev/null 2>&1; okrc "pending-user play-test gates" $? 1
mktask T-9023 review "" $'## Reviews\n- verifier: **VERIFIED** — item 9 PENDING-USER as designed.'
"$AC" T-9023 >/dev/null 2>&1; okrc "PENDING-USER gates" $? 1
mktask T-9024 review "" $'## Reviews\n- verifier: **VERIFIED**\n\n## Outcome\nAwaiting user confirmation of the fix.'
"$AC" T-9024 >/dev/null 2>&1; okrc "awaiting-user gates" $? 1

echo "==================== PR ground truth ===================="
mktask T-9016 review "delivery: branch-pr" "$GREEN_REVIEWS"
"$AC" T-9016 >/dev/null 2>&1; okrc "branch-pr without PR URL gates" $? 1
PRBODY="$GREEN_REVIEWS"$'\n\n## Log\n- PR https://github.com/o/r/pull/7 opened'
mktask T-9017 review "delivery: branch-pr" "$PRBODY"
echo OPEN > "$GH_STATE_FILE";   "$AC" T-9017 >/dev/null 2>&1; okrc "open PR gates" $? 1
echo CLOSED > "$GH_STATE_FILE"; "$AC" T-9017 >/dev/null 2>&1; okrc "closed-unmerged PR gates" $? 1
: > "$GH_STATE_FILE";           "$AC" T-9017 >/dev/null 2>&1; okrc "unverifiable PR state gates" $? 1
echo MERGED > "$GH_STATE_FILE"; "$AC" T-9017 >/dev/null 2>&1; okrc "merged PR passes" $? 0
# A merged PR clears stale pending-merge prose (PR-hold, not a hard gate).
mktask T-9018 review "delivery: branch-pr" "$PRBODY"$'\n\n## Outcome\npending-merge — awaiting user merge of PR #7.'
"$AC" T-9018 >/dev/null 2>&1; okrc "stale pending-merge prose cleared by MERGED" $? 0
# delivery: main with no PR mention never touches gh.
mktask T-9019 review "delivery: main" "$GREEN_REVIEWS"
: > "$GH_STATE_FILE"; "$AC" T-9019 >/dev/null 2>&1; okrc "delivery main, no PR: passes" $? 0

echo "==================== --apply ===================="
echo MERGED > "$GH_STATE_FILE"
mktask T-9020 review "delivery: branch-pr" "$PRBODY"
"$AC" T-9020 --apply >/dev/null 2>&1; okrc "apply on PASS succeeds" $? 0
[ -f "$S/ledger/archive/T-9020.md" ] && A=yes || A=no; ok "applied task archived" "$A" "yes"
ST="$(grep -E '^status:' "$S/ledger/archive/T-9020.md" | sed 's/^status:[[:space:]]*//')"
ok "applied task status done" "$ST" "done"
grep -q 'T-9020' "$S/ledger/INDEX.md" && I=listed || I=gone; ok "INDEX row removed" "$I" "gone"
grep -q '"event":"status_changed".*T-9020' "$S/ledger/events.jsonl" && E=yes || E=no
ok "status_changed event emitted" "$E" "yes"
# --apply on a GATE mutates nothing.
mktask T-9021 review "" $'## Reviews\n- verifier: not run'
"$AC" T-9021 --apply >/dev/null 2>&1; okrc "apply on GATE fails" $? 1
[ -f "$S/ledger/tasks/T-9021.md" ] && K=kept || K=moved; ok "gated task not archived" "$K" "kept"

echo "=================="
echo "PASS=$PASS  FAIL=$FAIL"
[ "$FAIL" = 0 ] && { echo "auto-close: ALL GREEN"; exit 0; } || { echo "auto-close: FAILED" >&2; exit 1; }
