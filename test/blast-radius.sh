#!/bin/bash
# test/blast-radius.sh — the autonomy classifier is a safety gate; lock its
# behavior. Pure function, no sandbox needed. Asserts exit codes (0=auto, 1=gate).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BR="$ROOT/bin/blast-radius.sh"
PASS=0; FAIL=0

# want: 0 = auto-eligible, 1 = human-gated
check() {
  local name="$1" want="$2" body="$3"
  printf '%s' "$body" | "$BR" - >/dev/null 2>&1; local got=$?
  if [ "$got" = "$want" ]; then PASS=$((PASS+1)); printf 'PASS  %s\n' "$name"
  else FAIL=$((FAIL+1)); printf 'FAIL  %s (want exit %s, got %s)\n' "$name" "$want" "$got"; fi
}

# Auto-eligible: clean low-blast-radius classes with no one-way-door signal.
check "docs"        0 $'T\n\n**Blast-radius:** docs\n**Proposed action:** edit the readme'
check "tests"       0 $'T\n\n**Blast-radius:** tests\n**Proposed action:** add a unit test for the parser'
check "lint"        0 $'T\n\n**Blast-radius:** lint\n**Proposed action:** fix a shellcheck warning'
check "dead-code"   0 $'T\n\n**Blast-radius:** dead-code\n**Proposed action:** remove an unused helper'
check "dep-patch"   0 $'T\n\n**Blast-radius:** dep-patch\n**Proposed action:** bump a patch version'

# One-way-door override: declared low, but body names a one-way door → gated.
check "body:auth"     1 $'T\n\n**Blast-radius:** lint\n**Proposed action:** tweak the auth check'
check "body:secret"   1 $'T\n\n**Blast-radius:** docs\n**Proposed action:** rotate the api_key in the secret store'
check "body:schema"   1 $'T\n\n**Blast-radius:** tests\n**Proposed action:** alter_table to add a column'
check "body:migration" 1 $'T\n\n**Blast-radius:** docs\n**Proposed action:** run a db migration'
check "body:release"  1 $'T\n\n**Blast-radius:** docs\n**Proposed action:** publish and deploy to prod'
check "body:delete"   1 $'T\n\n**Blast-radius:** lint\n**Proposed action:** delete the old table'

# Default-deny: no/unknown class → gated.
check "missing field" 1 $'T\n\n**Proposed action:** do something useful'
check "unknown class" 1 $'T\n\n**Blast-radius:** moderate\n**Proposed action:** a medium change'
check "freeform new"  1 $'T\n\n**Blast-radius:** new skill + script\n**Proposed action:** build it'
check "empty body"    1 ''

echo "=================="
echo "PASS=$PASS  FAIL=$FAIL"
[ "$FAIL" = 0 ] && { echo "blast-radius: ALL GREEN"; exit 0; } || { echo "blast-radius: FAILED" >&2; exit 1; }
