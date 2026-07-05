#!/bin/bash
# test/spawn-session.sh — offline acceptance for spawn-session targets.
#
# Sandboxed: a fake `open` captures deeplinks. Nothing launches Terminal, Claude,
# or Codex. Run: bash test/spawn-session.sh
set -uo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "jq required" >&2; exit 2; }

PASS=0; FAIL=0
ok()   { if [ "$2" = "$3" ]; then echo "PASS  $1 ($2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected '$3', got '$2'"; FAIL=$((FAIL+1)); fi; }
okrc() { if [ "$2" = "$3" ]; then echo "PASS  $1 (rc=$2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected rc=$3, got rc=$2"; FAIL=$((FAIL+1)); fi; }
contains() {
  case "$2" in
    *"$3"*) echo "PASS  $1"; PASS=$((PASS+1)) ;;
    *) echo "FAIL  $1: expected '$2' to contain '$3'"; FAIL=$((FAIL+1)) ;;
  esac
}

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
ROOT="$WORK/root"; FAKEBIN="$WORK/bin"
mkdir -p "$ROOT/bin" "$ROOT/inbox" "$FAKEBIN"
cp "$REPO/bin/spawn-session.sh" "$REPO/bin/claudex-data" "$ROOT/bin/"
printf 'spawn_target: terminal\n' > "$ROOT/policies.md"

cat > "$FAKEBIN/open" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$FAKE_OPEN_LOG"
exit "${FAKE_OPEN_RC:-0}"
EOF
chmod +x "$FAKEBIN/open"

new_item() {
  local item="$1"
  cat > "$ROOT/inbox/$item" <<EOF
---
status: new
---
# test item
EOF
}

status_of() {
  grep -E '^status:' "$ROOT/inbox/$1" | sed 's/status:[[:space:]]*//'
}

echo "==================== spawn-session.sh codex-desktop ===================="
ITEM="20260627T000000Z-cli-codex-desktop-test-1234.md"
FAKE_OPEN_LOG="$WORK/open.log"; export FAKE_OPEN_LOG
new_item "$ITEM"
OUT="$(CLAUDEX_SPAWN_TARGET=codex-desktop PATH="$FAKEBIN:$PATH" "$ROOT/bin/spawn-session.sh" "$ITEM" 2>&1)"
RC=$?
URL="$(sed -n '1p' "$FAKE_OPEN_LOG")"
EXPECTED_PROMPT="$(jq -rn --arg s "\$user-task $ITEM" '$s|@uri')"
EXPECTED_PATH="$(jq -rn --arg s "$ROOT" '$s|@uri')"

okrc "codex-desktop spawn succeeds" "$RC" "0"
ok "item moved to spawned" "$(status_of "$ITEM")" "spawned"
ok "output names manual-enter" "$OUT" "spawned (codex-desktop, manual-enter): $ITEM"
contains "uses codex deeplink" "$URL" "codex://new?"
contains "encodes user-task prompt" "$URL" "prompt=$EXPECTED_PROMPT"
contains "encodes workspace path" "$URL" "path=$EXPECTED_PATH"

echo "==================== spawn-session.sh codex-desktop open failure ===================="
ITEM_FAIL="20260627T000001Z-cli-codex-desktop-fail-5678.md"
FAKE_OPEN_LOG="$WORK/open-fail.log"; export FAKE_OPEN_LOG
new_item "$ITEM_FAIL"
OUT="$(CLAUDEX_SPAWN_TARGET=codex-desktop FAKE_OPEN_RC=17 PATH="$FAKEBIN:$PATH" "$ROOT/bin/spawn-session.sh" "$ITEM_FAIL" 2>&1)"
RC=$?
okrc "codex-desktop open failure exits nonzero" "$RC" "1"
ok "failed open leaves item new" "$(status_of "$ITEM_FAIL")" "new"
contains "failure mentions codex scheme" "$OUT" "codex:// scheme not registered"

echo "======================================================================="
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
