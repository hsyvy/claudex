#!/bin/bash
# test/codex-dispatch.sh — offline acceptance for `driver: codex` dispatch.
#
# Sandboxed: a fake codex on PATH emits JSONL events, writes the final-message
# file, and drops a delivery receipt in the project repo. No network or real
# Codex session. Run: bash test/codex-dispatch.sh
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "jq required" >&2; exit 2; }
PASS=0; FAIL=0
ok()   { if [ "$2" = "$3" ]; then echo "PASS  $1 ($2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected '$3', got '$2'"; FAIL=$((FAIL+1)); fi; }
okrc() { if [ "$2" = "$3" ]; then echo "PASS  $1 (rc=$2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected rc=$3, got rc=$2"; FAIL=$((FAIL+1)); fi; }

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
ROOT="$WORK/root"; PROJ="$WORK/proj"; FAKEBIN="$WORK/bin"; CODEX_HOME="$WORK/codex-home"
mkdir -p "$ROOT/bin/lib" "$ROOT/ledger/tasks" "$ROOT/ledger/runs" "$ROOT/registry" \
         "$PROJ/.claude/state" "$FAKEBIN" "$CODEX_HOME"
cp "$REPO"/bin/dispatch.sh "$REPO"/bin/append.sh "$REPO"/bin/ledger-index.sh \
   "$REPO"/bin/claudex-resolve.sh "$ROOT/bin/" 2>/dev/null
cp "$REPO"/bin/lib/claude-auth.sh "$REPO"/bin/lib/codex-common.sh "$ROOT/bin/lib/" 2>/dev/null
printf '#!/bin/bash\nexit 0\n' > "$ROOT/bin/notify.sh"; chmod +x "$ROOT/bin/notify.sh"
: > "$ROOT/ledger/events.jsonl"
printf '{"demo":"%s"}\n' "$PROJ" > "$ROOT/paths.local.json"
cat > "$ROOT/registry/demo.md" <<EOF
---
driver: codex
permission_mode: acceptEdits
model: gpt-test
---
# demo dossier
EOF
cat > "$ROOT/ledger/tasks/T-1000.md" <<'EOF'
---
id: T-1000
title: codex driver test
status: open
project: demo
session: none
agent: cto
retries: 0
---
# codex driver test

## Goal
commit exists

## Directive
Make the test change and commit it.

## Verification
receipt exists

## Log
- created
EOF

cat > "$FAKEBIN/codex" <<'EOF'
#!/bin/bash
msgfile=""
prev=""
for a in "$@"; do
  if [ "$prev" = "--output-last-message" ]; then msgfile="$a"; fi
  prev="$a"
done
[ -n "$msgfile" ] && printf 'codex final ok\n' > "$msgfile"
mkdir -p .claude/state
printf '{"outcome":"review_ready","summary":"codex shipped","evidence":[{"kind":"commit","value":"abc123"}]}\n' > .claude/state/result.json
printf '{"type":"thread.started","thread_id":"codex-thread-123"}\n'
printf '{"type":"turn.started"}\n'
printf '{"type":"turn.completed","usage":{"input_tokens":10,"cached_input_tokens":2,"output_tokens":3}}\n'
EOF
chmod +x "$FAKEBIN/codex"

echo "==================== dispatch.sh driver: codex ===================="
ERR="$(CODEX_API_KEY=fake CODEX_HOME="$CODEX_HOME" PATH="$FAKEBIN:$PATH" \
       "$ROOT/bin/dispatch.sh" demo T-1000 cto 2>&1 >/dev/null)"
RC=$?
okrc "codex dispatch succeeds" "$RC" "0"
ok "task moved to review" "$(grep -E '^status:' "$ROOT/ledger/tasks/T-1000.md" | sed 's/status:[[:space:]]*//')" "review"
ok "session id recorded" "$(grep -E '^session:' "$ROOT/ledger/tasks/T-1000.md" | sed 's/session:[[:space:]]*//')" "codex-thread-123"
ok "usage captured" "$(grep -c 'usage: model=gpt-test tokens_in=12 tokens_out=3' "$ROOT/ledger/tasks/T-1000.md")" "1"
ok "driver event recorded" "$(grep -c '"driver":"codex"' "$ROOT/ledger/events.jsonl")" "1"
ok "receipt evidence carried" "$(grep -c 'abc123' "$ROOT/ledger/tasks/T-1000.md")" "1"

echo "===================================================================="
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
