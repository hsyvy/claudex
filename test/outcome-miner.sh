#!/bin/bash
# test/outcome-miner.sh — the outcome miner is the read-side of the memory loop
# (/board-meeting seeds + memory-keeper flush specs read its report); a silent
# parse break would re-blind the harness to its own archive. Sandboxed: mktemp
# root, copied bin/, fixture archive.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0; FAIL=0
ok() { if [ "$2" = "$3" ]; then echo "PASS  $1"; PASS=$((PASS+1)); else echo "FAIL  $1: expected '$3', got '$2'"; FAIL=$((FAIL+1)); fi; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

S="$WORK/root"
mkdir -p "$S/bin" "$S/ledger/archive"
cp "$REPO/bin/outcome-miner.sh" "$S/bin/"

# Task with a defect class in Outcome + a review FAIL — must surface.
cat > "$S/ledger/archive/T-0001.md" <<'EOF'
---
id: T-0001
title: "Fix widget"
status: done
project: alpha
---
# Fix widget

## Directive
Do the thing. Note this ## Reviews mention inline must not terminate sections.

## Reviews
- **code-review** — FAIL, 1 blocker: unguarded nil deref in parser.
- **verifier** — VERIFIED.

## Outcome
**DONE.** DEFECT CLASS: parser trusts unvalidated frontmatter. Residual: block-list shape deferred.

## Log
- created
EOF

# Task with nothing lesson-bearing — must NOT appear.
cat > "$S/ledger/archive/T-0002.md" <<'EOF'
---
id: T-0002
title: "Rename button"
status: done
project: alpha
---
# Rename button

## Reviews
- **verifier** — VERIFIED. Clean rename.

## Outcome
**DONE.** Renamed the button. All green.

## Log
- created
EOF

# Different project — must be excluded by the project filter.
cat > "$S/ledger/archive/T-0003.md" <<'EOF'
---
id: T-0003
title: "Beta lesson"
status: done
project: beta
---
# Beta lesson

## Outcome
**DONE.** LESSON: beta-only trap, never inject into alpha runs.

## Log
- created
EOF

OUT_ALL="$("$S/bin/outcome-miner.sh")"; RC=$?
ok "exit 0" "$RC" "0"
ok "T-0001 surfaces" "$(printf '%s' "$OUT_ALL" | grep -c '^## T-0001')" "1"
ok "defect-class line mined" "$(printf '%s' "$OUT_ALL" | grep -c 'DEFECT CLASS: parser trusts')" "1"
ok "review FAIL mined" "$(printf '%s' "$OUT_ALL" | grep -c 'unguarded nil deref')" "1"
ok "clean task excluded" "$(printf '%s' "$OUT_ALL" | grep -c '^## T-0002')" "0"
ok "summary counts hits" "$(printf '%s' "$OUT_ALL" | grep -c '3 archived task(s); 2 with candidate lessons')" "1"

OUT_ALPHA="$("$S/bin/outcome-miner.sh" alpha)"
ok "project filter keeps alpha" "$(printf '%s' "$OUT_ALPHA" | grep -c '^## T-0001')" "1"
ok "project filter drops beta" "$(printf '%s' "$OUT_ALPHA" | grep -c 'beta-only trap')" "0"

OUT_LIM="$("$S/bin/outcome-miner.sh" --limit 1)"
ok "--limit 1 scans newest only (T-0003)" "$(printf '%s' "$OUT_LIM" | grep -c '^## T-0003')" "1"
ok "--limit 1 excludes older" "$(printf '%s' "$OUT_LIM" | grep -c '^## T-0001')" "0"

# No archive dir at all → graceful, exit 0 (a fresh install has nothing done).
rm -rf "$S/ledger/archive"
"$S/bin/outcome-miner.sh" >/dev/null 2>&1
ok "missing archive is graceful" "$?" "0"

echo
echo "outcome-miner: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
