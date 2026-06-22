#!/usr/bin/env bash
# memory-sync-bump.sh — regression test for `memory-sync.sh --bump-to-head`.
#
#   tests/memory-sync-bump.sh
#
# --bump-to-head is the ONE mutating mode: it re-stamps `source_commit`->HEAD and
# `last_verified`->today across all tracked curated files (or the named ones) in a
# single shot, so a round of curation can't half-miss one file and leave a residual
# STALE flag (the friction this exists to kill). This guards: the half-miss is
# cleared in one shot, the write is surgical (only the two value lines change,
# indentation preserved), report mode stays read-only, the bump is idempotent, a
# named bump is scoped, paths outside .agent-memory/ are refused, and a repo with no
# HEAD errors cleanly. Builds a throwaway git repo per case. Pure bash + git.
# Exit 0 = all pass, 1 = a failure (so it can gate a pre-vendor check).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SYNC="${MEMORY_SYNC:-$SCRIPT_DIR/../bin/memory-sync.sh}"
[ -x "$SYNC" ] || { echo "test: cannot find memory-sync.sh at $SYNC" >&2; exit 2; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t memsync-bump)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { printf 'PASS: %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL: %s\n' "$1"; fail=$((fail+1)); }
has()    { case "$1" in *"$2"*) ok "$3";;  *) bad "$3 — expected: $2";; esac; }
hasnt()  { case "$1" in *"$2"*) bad "$3 — unexpected: $2";;  *) ok "$3";; esac; }

# A curated file in the metadata-nested shape agents actually write, tracking <glob>.
write_nested() {  # write_nested <path> <source_commit> <glob> [last_verified]
  cat > "$1" <<EOF
---
metadata:
  last_verified: ${4:-2026-06-01}
  source_commit: $2
  tracks:
    - $3
  owner: agent
---
# curated
EOF
}

REPO="$TMP/repo"
git -C "$TMP" init -q repo
git -C "$REPO" config user.email t@t; git -C "$REPO" config user.name t
mkdir -p "$REPO/social" "$REPO/strategy"
printf 'v1\n' > "$REPO/social/a.md"
printf 'v1\n' > "$REPO/strategy/b.md"
git -C "$REPO" add -A && git -C "$REPO" commit -qm c1
BASE="$(git -C "$REPO" rev-parse HEAD)"

MEM="$REPO/.agent-memory"
mkdir -p "$MEM/codebase" "$MEM/journal"
# Two tracking files pinned at BASE (the "half-miss" pair). A third file tracks []
# (opt-out) — it must be LEFT ALONE by a no-arg bump (not a staleness participant).
mkdir -p "$MEM/_index"
write_nested "$MEM/codebase/social.md"   "$BASE" 'social/**'
write_nested "$MEM/codebase/strategy.md" "$BASE" 'strategy/**'
cat > "$MEM/_index/optout.md" <<EOF
---
metadata:
  source_commit: $BASE
  tracks: []
  owner: agent
---
# opt-out index file
EOF

# Move BOTH tracked paths -> both files are now stale (the half-miss setup).
printf 'v2\n' >> "$REPO/social/a.md"
printf 'v2\n' >> "$REPO/strategy/b.md"
git -C "$REPO" add -A && git -C "$REPO" commit -qm c2
HEAD="$(git -C "$REPO" rev-parse HEAD)"

run() { set +e; OUT="$("$SYNC" "$@" 2>&1)"; RC=$?; set -e; }

# --- 1. BEFORE: both files stale -------------------------------------------------
run "$REPO"
{ [ "$RC" -eq 1 ] \
  && printf '%s' "$OUT" | grep -q 'social.md' \
  && printf '%s' "$OUT" | grep -q 'strategy.md'; } \
  && ok "before: both tracked files flagged stale" \
  || bad "before: expected 2 stale (rc=$RC): $OUT"

# --- 2. report mode is read-only -------------------------------------------------
DIRTY="$(git -C "$REPO" status --porcelain)"
[ -z "$DIRTY" ] && ok "report run left git status clean (read-only)" \
                || bad "report mode wrote to the tree: $DIRTY"

# --- 3. one --bump-to-head clears the WHOLE half-miss ----------------------------
run "$REPO" --bump-to-head
{ [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -q 'bumped 2/2'; } \
  && ok "bump: re-stamped both tracked files in one shot (2/2)" \
  || bad "bump summary wrong (rc=$RC): $OUT"
grep -q "source_commit: $HEAD" "$MEM/codebase/social.md"   && \
grep -q "source_commit: $HEAD" "$MEM/codebase/strategy.md" && \
  ok "bump: source_commit re-stamped to HEAD in both files" \
  || bad "bump: source_commit not at HEAD"

# --- 4. the opt-out (tracks: []) file was NOT touched ----------------------------
grep -q "source_commit: $BASE" "$MEM/_index/optout.md" \
  && ok "no-arg bump leaves tracks:[] opt-out files alone" \
  || bad "no-arg bump touched a non-participant opt-out file"

# --- 5. AFTER: report is clean (residual stale gone) -----------------------------
run "$REPO"
{ [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -q 'clean (no drift)'; } \
  && ok "after: report clean, exit 0 (residual stale cleared)" \
  || bad "after: expected clean (rc=$RC): $OUT"

# --- 6. surgical write: ONLY source_commit + last_verified lines changed ---------
# (.agent-memory files are untracked here, so diff against a snapshot, not git.)
write_nested "$MEM/codebase/social.md" "$BASE" 'social/**' '2026-06-01'
cp "$MEM/codebase/social.md" "$TMP/social.before"
run "$REPO" --bump-to-head .agent-memory/codebase/social.md
# normal `diff` prints a '<' for each old line and a '>' for each new line; two
# single-value changes (source_commit + last_verified) => 2 + 2 = 4 marker lines.
# (diff exits 1 on differences; with set -o pipefail, route through a temp + guard.)
diff "$TMP/social.before" "$MEM/codebase/social.md" > "$TMP/d.out" 2>&1 || true
MARKERS="$(grep -cE '^[<>]' "$TMP/d.out" || true)"
[ "$MARKERS" = "4" ] && ok "surgical: exactly the 2 value lines changed (source_commit + last_verified)" \
                     || bad "surgical: expected 4 diff markers (2 lines), got $MARKERS"
grep -q '    - social/\*\*' "$MEM/codebase/social.md" \
  && ok "surgical: tracks block-list + indentation preserved" \
  || bad "surgical: indentation/body damaged"

# --- 7. named bump is scoped (strategy.md untouched) -----------------------------
write_nested "$MEM/codebase/social.md"   "$BASE" 'social/**'
write_nested "$MEM/codebase/strategy.md" "$BASE" 'strategy/**'
run "$REPO" --bump-to-head .agent-memory/codebase/social.md
grep -q "source_commit: $HEAD" "$MEM/codebase/social.md"     && \
grep -q "source_commit: $BASE" "$MEM/codebase/strategy.md"   && \
  ok "named bump touches only the named file" \
  || bad "named bump leaked to other files"

# --- 8. idempotent: a second bump reports unchanged ------------------------------
write_nested "$MEM/codebase/social.md"   "$HEAD" 'social/**' "$(date -u +%Y-%m-%d)"
run "$REPO" --bump-to-head .agent-memory/codebase/social.md
printf '%s' "$OUT" | grep -q 'unchanged: .agent-memory/codebase/social.md' \
  && ok "idempotent: already-at-HEAD file reports unchanged" \
  || bad "idempotent: expected unchanged: $OUT"

# --- 9. refuse to bump a path outside .agent-memory/ -----------------------------
printf 'secret\n' > "$REPO/outside.txt"
run "$REPO" --bump-to-head ../outside.txt
{ [ "$RC" -eq 2 ] && printf '%s' "$OUT" | grep -q 'refusing to bump outside'; } \
  && ok "refuses to bump a path outside .agent-memory/ (exit 2)" \
  || bad "path-escape not refused (rc=$RC): $OUT"
grep -q '^secret$' "$REPO/outside.txt" && ok "out-of-tree file untouched" \
                                        || bad "out-of-tree file was modified"

# --- 9b. refuse a symlinked final component (write-through escape) ---------------
ln -s "$REPO/outside.txt" "$MEM/codebase/link.md"
run "$REPO" --bump-to-head .agent-memory/codebase/link.md
{ [ "$RC" -eq 2 ] && printf '%s' "$OUT" | grep -q 'refusing to bump a symlink'; } \
  && ok "refuses to bump a symlinked curated file (exit 2)" \
  || bad "symlink not refused (rc=$RC): $OUT"
grep -q '^secret$' "$REPO/outside.txt" && ok "symlink target untouched (no write-through)" \
                                        || bad "wrote through a symlink"
rm -f "$MEM/codebase/link.md"

# --- 10. no-HEAD repo -> clean error, exit 2 ------------------------------------
EMPTY="$TMP/empty"; git -C "$TMP" init -q empty; mkdir -p "$EMPTY/.agent-memory"
run "$EMPTY" --bump-to-head
{ [ "$RC" -eq 2 ] && printf '%s' "$OUT" | grep -q 'no HEAD commit'; } \
  && ok "no-HEAD repo errors cleanly (exit 2)" \
  || bad "no-HEAD not handled (rc=$RC): $OUT"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || { printf '\n--- last report ---\n%s\n' "$OUT"; exit 1; }
