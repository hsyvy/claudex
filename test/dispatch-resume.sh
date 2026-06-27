#!/bin/bash
# test/dispatch-resume.sh — acceptance for dispatch.sh's --resume UUID resolution.
#
# Regression guard for the T-0074 silent-0-turn bug: `claude --resume` needs the
# FULL 36-char session UUID; the abbreviated 8-char '## Log' form (e.g. 9f2bd629)
# made claude exit rc=1 / 0 turns / $0 with an empty output — a no-run masquerading
# as a /goal bail. dispatch.sh now resolves the full UUID from the task file's
# `session:` field (expand a prefix; fail loud on a conflict / unresolvable id /
# missing transcript) BEFORE spawning claude.
#
# Sandboxed: a fake claude on PATH records the --resume arg it receives and emits a
# minimal run envelope — no network, no real dispatch. Run: bash test/dispatch-resume.sh
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "jq required" >&2; exit 2; }
PASS=0; FAIL=0
ok()   { if [ "$2" = "$3" ]; then echo "PASS  $1 ($2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected '$3', got '$2'"; FAIL=$((FAIL+1)); fi; }
okrc() { if [ "$2" = "$3" ]; then echo "PASS  $1 (rc=$2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected rc=$3, got rc=$2"; FAIL=$((FAIL+1)); fi; }
has()  { if echo "$2" | grep -qiF "$3"; then echo "PASS  $1 (matched: $3)"; PASS=$((PASS+1)); else echo "FAIL  $1: '$3' not found in: $2"; FAIL=$((FAIL+1)); fi; }

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

FULL="aabbccdd-1122-3344-5566-778899aabbcc"   # the real session UUID on file
PREFIX="aabbccdd"                              # the truncated '## Log' form
WRONG="ffffffff-1122-3344-5566-778899aabbcc"   # a different full UUID (conflict)

# ── Build a throwaway claudex root that dispatch.sh can run against ──────────
ROOT="$WORK/root"; PROJ="$WORK/proj"; CFG="$WORK/cfg"; FAKEBIN="$WORK/bin"
mkdir -p "$ROOT/bin/lib" "$ROOT/ledger/tasks" "$ROOT/ledger/runs" "$ROOT/registry" \
         "$PROJ/.claude/state" "$FAKEBIN"
cp "$REPO"/bin/dispatch.sh "$REPO"/bin/append.sh "$REPO"/bin/ledger-index.sh \
   "$REPO"/bin/claudex-resolve.sh "$ROOT/bin/" 2>/dev/null
cp "$REPO"/bin/lib/claude-auth.sh "$ROOT/bin/lib/" 2>/dev/null
printf '#!/bin/bash\nexit 0\n' > "$ROOT/bin/notify.sh"; chmod +x "$ROOT/bin/notify.sh"
: > "$ROOT/ledger/events.jsonl"
printf '{"demo":"%s"}\n' "$PROJ" > "$ROOT/paths.local.json"
cat > "$ROOT/registry/demo.md" <<EOF
---
permission_mode: acceptEdits
---
# demo dossier
EOF

mktask() { # $1=task-id  $2=session-value
  cat > "$ROOT/ledger/tasks/$1.md" <<EOF
---
id: $1
title: resume resolution test
status: dispatched
project: demo
session: $2
retries: 0
---
# resume resolution test
## Directive
noop
EOF
}

# The transcript dir = cwd with every non-alphanumeric char mapped to '-'.
SANITIZED="$(printf '%s' "$PROJ" | sed 's/[^a-zA-Z0-9]/-/g')"
TDIR="$CFG/projects/$SANITIZED"; mkdir -p "$TDIR"
mktranscript() { : > "$TDIR/$1.jsonl"; }
rmtranscript() { rm -f "$TDIR/$1.jsonl"; }

# Fake claude: record the --resume arg, mark that it ran, emit a 1-turn envelope.
cat > "$FAKEBIN/claude" <<'EOF'
#!/bin/bash
prev=""; rid=""
for a in "$@"; do [ "$prev" = "--resume" ] && rid="$a"; prev="$a"; done
echo "$rid" > "$CLAUDE_CAPTURE/resume_arg"
echo 1 >> "$CLAUDE_CAPTURE/calls"
printf '{"session_id":"%s","is_error":false,"num_turns":1,"result":"ok","total_cost_usd":0,"usage":{"input_tokens":1,"output_tokens":1},"modelUsage":{"claude-test":{}},"duration_ms":10}\n' "$rid"
EOF
chmod +x "$FAKEBIN/claude"

# Run dispatch.sh --resume with the fake claude on PATH and a per-case capture dir.
run() { # $1=task-id  $2=resume-id ; sets RC, ERR, CAP
  CAP="$WORK/cap.$RANDOM"; mkdir -p "$CAP"
  ERR="$(CLAUDE_CONFIG_DIR="$CFG" CLAUDE_CAPTURE="$CAP" PATH="$FAKEBIN:$PATH" \
         "$ROOT/bin/dispatch.sh" demo "$1" --resume "$2" "fix it" 2>&1 >/dev/null)"
  RC=$?
}

echo "==================== dispatch.sh --resume UUID resolution ===================="

# A) Truncated id (prefix of session:) + transcript present -> expand to FULL UUID.
mktask T-0001 "$FULL"; mktranscript "$FULL"
run T-0001 "$PREFIX"
okrc "A truncated-id resume succeeds"        "$RC" "0"
ok   "A claude received the FULL UUID"        "$(cat "$CAP/resume_arg" 2>/dev/null)" "$FULL"
ok   "A claude actually ran"                  "$(cat "$CAP/calls" 2>/dev/null | wc -l | tr -d ' ')" "1"

# B) Truncated id resolves, but the transcript is MISSING -> fail loud, no spawn.
mktask T-0002 "$FULL"; rmtranscript "$FULL"
run T-0002 "$PREFIX"
okrc "B missing transcript fails loud"        "$RC" "1"
has  "B message names the transcript"         "$ERR" "no session transcript"
ok   "B claude was NOT spawned"               "$(cat "$CAP/calls" 2>/dev/null | wc -l | tr -d ' ')" "0"

# C) A different FULL id than session: -> conflict, fail loud, no spawn.
mktask T-0003 "$FULL"; mktranscript "$FULL"
run T-0003 "$WRONG"
okrc "C conflicting id fails loud"            "$RC" "1"
has  "C message says conflicts"               "$ERR" "conflicts"
ok   "C claude was NOT spawned"               "$(cat "$CAP/calls" 2>/dev/null | wc -l | tr -d ' ')" "0"

# D) session: none + a non-UUID truncated id -> unresolvable, fail loud, no spawn.
mktask T-0004 "none"; mktranscript "$FULL"
run T-0004 "$PREFIX"
okrc "D unresolvable id fails loud"           "$RC" "1"
has  "D message says cannot resolve"          "$ERR" "cannot resolve"
ok   "D claude was NOT spawned"               "$(cat "$CAP/calls" 2>/dev/null | wc -l | tr -d ' ')" "0"

# E) Exact FULL id on file + transcript present -> passes through unchanged.
mktask T-0005 "$FULL"; mktranscript "$FULL"
run T-0005 "$FULL"
okrc "E exact full id succeeds"               "$RC" "0"
ok   "E claude received the FULL UUID"        "$(cat "$CAP/resume_arg" 2>/dev/null)" "$FULL"

# F) session: none but caller passes a valid FULL id + transcript -> trust it.
mktask T-0006 "none"; mktranscript "$FULL"
run T-0006 "$FULL"
okrc "F full id with empty session: succeeds" "$RC" "0"
ok   "F claude received the FULL UUID"        "$(cat "$CAP/resume_arg" 2>/dev/null)" "$FULL"

echo "============================================================================"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
