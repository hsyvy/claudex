#!/usr/bin/env bash
# memory-sync-frontmatter.sh — regression test for the frontmatter parser.
#
#   tests/memory-sync-frontmatter.sh
#
# Guards the dual-schema contract documented at the top of bin/memory-sync.sh:
# the staleness parser MUST read BOTH the flat (kit-canonical) frontmatter AND the
# `metadata:`-nested block-list variant that agents commonly write. A parser that
# reads only the flat form silently skips every block-nested file and reports a
# false "0 stale" for an entire project — the exact bug this test prevents.
#
# Builds a throwaway git repo, plants curated files in every shape, lands a commit
# touching one tracked path, runs memory-sync, and asserts the right files are
# flagged stale / left clean / not spuriously warned. Pure bash + git. Exit 0 = all
# pass, 1 = a failure (so it can gate CI / a pre-vendor check).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Override with MEMORY_SYNC=<path> to test a different copy (used for negative
# controls); defaults to the sibling bin/memory-sync.sh.
SYNC="${MEMORY_SYNC:-$SCRIPT_DIR/../bin/memory-sync.sh}"
[ -x "$SYNC" ] || { echo "test: cannot find memory-sync.sh at $SYNC" >&2; exit 2; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t memsync)"
trap 'rm -rf "$TMP"' EXIT

# ---- build a repo with two commits -----------------------------------------
git -C "$TMP" init -q
git -C "$TMP" config user.email test@example.com
git -C "$TMP" config user.name  test
mkdir -p "$TMP/src" "$TMP/other"
printf 'v1\n' > "$TMP/src/foo.txt"
printf 'v1\n' > "$TMP/other/bar.txt"
git -C "$TMP" add -A
git -C "$TMP" commit -qm c1
C1="$(git -C "$TMP" rev-parse HEAD)"          # source_commit for every curated file

MEM="$TMP/.agent-memory"
mkdir -p "$MEM/codebase" "$MEM/_index" "$MEM/journal"

# flat schema, tracks the path that WILL change -> must be flagged stale
cat > "$MEM/codebase/flat-tracked.md" <<EOF
---
last_verified: 2026-01-01
source_commit: $C1
tracks: ["src/**"]
owner: agent
---
# flat tracked
EOF

# block / metadata-nested schema, block-list tracks the changing path -> stale.
# THIS is the case the original parser missed (false "0 stale").
cat > "$MEM/codebase/block-tracked.md" <<EOF
---
name: ""
metadata:
  node_type: memory
  last_verified: 2026-01-01
  source_commit: $C1
  tracks:
    - src/**
  owner: agent
---
# block tracked
EOF

# block schema tracking an UNCHANGED path -> must NOT be stale (proves the parser
# really runs the git window per-glob, not a blanket flag).
cat > "$MEM/codebase/block-untouched.md" <<EOF
---
name: ""
metadata:
  source_commit: $C1
  tracks:
    - other/**
  owner: agent
---
# block untouched
EOF

# empty opt-out, inline form -> not stale, not warned
cat > "$MEM/_index/optout-inline.md" <<EOF
---
metadata:
  source_commit: $C1
  tracks: []
  owner: agent
---
# inline opt-out
EOF

# empty opt-out, block-scalar form (the real example-app shape) -> not stale, not warned
cat > "$MEM/_index/optout-block.md" <<EOF
---
metadata:
  source_commit: $C1
  tracks:
    []
  owner: agent
---
# block-scalar opt-out
EOF

# block-list item with a trailing YAML "# comment" tracking the changing path ->
# must still PARSE the glob and flag stale. An un-stripped comment would make the
# glob (`src/** # ...`) match nothing -> stale SILENTLY hidden (the worst case).
cat > "$MEM/codebase/block-comment-tracked.md" <<EOF
---
metadata:
  source_commit: $C1
  tracks:
    - src/** # the source tree
  owner: agent
---
# block comment tracked
EOF

# bare-label tracks (block list) -> globs that match NO path -> vacuity WARNING.
# The example-brand bug: `tracks:` written as labels (`content`, `marketing`)
# instead of pathspecs. They parse to globs, but match nothing, so staleness for
# them is silently vacuous (false-clean) — memory-sync must warn loudly.
cat > "$MEM/codebase/bare-labels.md" <<EOF
---
metadata:
  source_commit: $C1
  tracks:
    - content
    - marketing
  owner: agent
---
# bare labels, not pathspecs
EOF

# land a commit touching ONLY src/ (after C1)
printf 'v2\n' > "$TMP/src/foo.txt"
git -C "$TMP" add -A
git -C "$TMP" commit -qm c2

# ---- run + assert ----------------------------------------------------------
# memory-sync exits non-zero when it finds drift (it will: stale files), so guard
# the capture from set -e.
REPORT="$("$SYNC" "$TMP" 2>&1 || true)"

section() { printf '%s\n' "$REPORT" | awk -v h="## $1" '$0==h{f=1;next} /^## /{f=0} f'; }
STALE="$(section Stale)"
WARN="$(section 'Warnings (non-fatal)')"

pass=0; fail=0
ok()  { printf 'PASS: %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL: %s\n' "$1"; fail=$((fail+1)); }
has()    { case "$1" in *"$2"*) ok "$3";;  *) bad "$3 — expected to find: $2";; esac; }
hasnt()  { case "$1" in *"$2"*) bad "$3 — unexpected: $2";;  *) ok "$3";; esac; }

has   "$STALE" "flat-tracked.md"     "flat schema: tracked file flagged stale"
has   "$STALE" "block-tracked.md"    "block/metadata schema: tracked file flagged stale (the fix)"
hasnt "$STALE" "block-untouched.md"  "block schema: file tracking unchanged path is NOT stale"
hasnt "$STALE" "optout-inline.md"    "inline tracks: [] opt-out is NOT stale"
hasnt "$STALE" "optout-block.md"     "block-scalar tracks: [] opt-out is NOT stale"
has   "$STALE" "block-comment-tracked.md" "block item w/ trailing # comment: parsed + stale (not silently clean)"
hasnt "$WARN"  "optout-inline.md"    "inline [] opt-out is NOT warned as malformed"
hasnt "$WARN"  "optout-block.md"     "block-scalar [] opt-out is NOT warned as malformed"
hasnt "$WARN"  "block-comment-tracked.md" "commented block item: no spurious malformed warning"
has   "$WARN"  "bare-labels.md"     "bare-label tracks entry warned (matches no path in history)"
has   "$WARN"  "matches no path"    "vacuity warning names the failure mode"
hasnt "$WARN"  "flat-tracked.md"    "valid glob src/** is NOT vacuity-warned (real path)"
hasnt "$STALE" "bare-labels.md"     "bare-label file is not (and cannot be) flagged stale"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || { printf '\n--- full report ---\n%s\n' "$REPORT"; exit 1; }
