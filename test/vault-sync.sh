#!/bin/bash
# test/vault-sync.sh — offline acceptance suite for the Obsidian REFERENCE lane
# (bin/vault-sync.sh + the poll-obsidian.sh collision fix).
#
# Pure + sandboxed: a throwaway vault + a throwaway git repo + a temp project map
# (CLAUDEX_PATHS_FILE). No real vault, no real project, no network. Run:
#     bash test/vault-sync.sh
# Exits non-zero if any case fails.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "jq required" >&2; exit 2; }
PASS=0; FAIL=0
chk() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; PASS=$((PASS+1)); else echo "FAIL  $1"; FAIL=$((FAIL+1)); fi; }
no()  { if eval "$2" >/dev/null 2>&1; then echo "FAIL  $1"; FAIL=$((FAIL+1)); else echo "PASS  $1"; PASS=$((PASS+1)); fi; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

VAULT="$WORK/vault"; REPO_T="$WORK/repo"; PATHS="$WORK/paths.json"
mkdir -p "$VAULT/sub" "$REPO_T"
git -C "$REPO_T" init -q
git -C "$REPO_T" config user.email t@t; git -C "$REPO_T" config user.name t
( cd "$REPO_T" && : > .keep && git add .keep && git commit -qm init )
printf '%s' '{"smoketest":"'"$REPO_T"'"}' > "$PATHS"

# A reference note: image embed must be rewritten, a wikilink must stay verbatim,
# and it carries a #claudex checkbox line that the TASK lane must NOT pick up.
cat > "$VAULT/Vision.md" <<'EOF'
---
claudex: reference
project: smoketest
tags: [product]
---
# Product Vision

Bank-shot mechanic. See ![[shot.png]] and also [[Some Other Note]].
- [ ] looks like a task #claudex
EOF
printf 'PNGDATA' > "$VAULT/sub/shot.png"
printf -- '---\nclaudex: reference-draft\nproject: smoketest\n---\nnot ready\n' > "$VAULT/Draft.md"
printf -- '---\nclaudex: new\nproject: smoketest\n---\na task\n'              > "$VAULT/Task.md"
printf -- '---\nclaudex: reference\n---\nno project line\n'                   > "$VAULT/NoProj.md"

run()    { CLAUDEX_OBSIDIAN_DIR="$VAULT" CLAUDEX_PATHS_FILE="$PATHS" bash "$REPO/bin/vault-sync.sh" "$@"; }
commits(){ git -C "$REPO_T" rev-list --count HEAD; }
D="$REPO_T/docs/product/Vision.md"

# --- RUN 1: initial sync -------------------------------------------------------
run smoketest >/dev/null 2>&1
chk "materializes the note"             "[ -f '$D' ]"
chk "writes a provenance header"        "grep -q 'SYNCED FROM OBSIDIAN' '$D'"
chk "records the source path"           "grep -q 'source: Vision.md' '$D'"
chk "rewrites image embed to relative"  "grep -qF '![shot.png](_assets/shot.png)' '$D'"
chk "leaves [[wikilinks]] verbatim"     "grep -qF '[[Some Other Note]]' '$D'"
no  "strips source frontmatter"         "grep -q 'tags: \[product\]' '$D'"
chk "copies the embedded asset"         "[ -f '$REPO_T/docs/product/_assets/shot.png' ]"
no  "ignores claudex:reference-draft"   "[ -f '$REPO_T/docs/product/Draft.md' ]"
no  "ignores the task lane (claudex:new)" "[ -f '$REPO_T/docs/product/Task.md' ]"
no  "skips a note with no project:"     "[ -f '$REPO_T/docs/product/NoProj.md' ]"
chk "makes exactly one commit"          "[ '$(commits)' = 2 ]"

# --- RUN 2: idempotency --------------------------------------------------------
C2="$(commits)"; run smoketest >/dev/null 2>&1
chk "no new commit when source unchanged" "[ '$(commits)' = '$C2' ]"

# --- RUN 3: re-sync on edit ----------------------------------------------------
printf '\nNew paragraph from the vault.\n' >> "$VAULT/Vision.md"
run smoketest >/dev/null 2>&1
chk "edit produces a new commit"        "[ '$(commits)' = $((C2+1)) ]"
chk "edit is reflected in the repo copy" "grep -q 'New paragraph from the vault' '$D'"

# --- RUN 4: --dry-run writes nothing -------------------------------------------
C4="$(commits)"; printf '\nAnother edit.\n' >> "$VAULT/Vision.md"
run --all --dry-run >/dev/null 2>&1
chk "dry-run makes no commit"           "[ '$(commits)' = '$C4' ]"
no  "dry-run does not touch the file"   "grep -q 'Another edit' '$D'"

# --- poll-obsidian.sh collision fix: reference note is not imported as a task ---
INBOXLOG="$WORK/captured.log"; : > "$INBOXLOG"
STUB="$WORK/inbox-stub.sh"
printf '#!/bin/bash\ncat >> "%s"\necho "%s/item.md"\n' "$INBOXLOG" "$WORK" > "$STUB"; chmod +x "$STUB"
CLAUDEX_OBSIDIAN_DIR="$VAULT" CLAUDEX_INBOX_BIN="$STUB" CLAUDEX_PATHS_FILE="$WORK/none.json" \
  bash "$REPO/bin/poll-obsidian.sh" >/dev/null 2>&1
no  "poller does NOT import a reference note's #claudex box" "grep -q 'looks like a task' '$INBOXLOG'"
chk "poller still imports a real task note" "grep -q 'a task' '$INBOXLOG'"

echo; echo "vault-sync tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
