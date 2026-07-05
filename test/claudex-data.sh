#!/bin/bash
# test/claudex-data.sh — offline suite for bin/claudex-data (Phase 0 of
# docs/proposals/bash-migration.md).
#
# Pure + sandboxed: fixtures live in a throwaway mktemp root; the tool is pure
# (its only write mode is `fm set`, exercised on sandbox files). Run:
#     bash test/claudex-data.sh
# Exits non-zero if any case fails.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
CD="$REPO/bin/claudex-data"
command -v python3 >/dev/null || { echo "python3 required" >&2; exit 2; }
PASS=0; FAIL=0
ok()  { if [ "$2" = "$3" ]; then echo "PASS  $1"; PASS=$((PASS+1)); else echo "FAIL  $1: expected '$3', got '$2'"; FAIL=$((FAIL+1)); fi; }
okrc(){ if [ "$2" = "$3" ]; then echo "PASS  $1 (rc=$2)"; PASS=$((PASS+1)); else echo "FAIL  $1: expected rc=$3, got rc=$2"; FAIL=$((FAIL+1)); fi; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

# ---------------------------------------------------------------- fixtures

# A task-file-shaped fixture: flat frontmatter, quoted title, body decoy.
cat > "$WORK/task.md" <<'EOF'
---
id: T-9999
title: "Sign, device-verify, submit [NEEDS-HUMAN]"
status: review
project: demo
session: bf1d23bc-1667-4f3e-802a-5bbd8113006e
retries: 1
skills: []
---
# T-9999

status: body-decoy-must-not-match

## Goal
pending

## Directive
Do the thing.

Second paragraph with `## fake heading` in backticks? No — real one below.

## Fix
none

## Verification
- [ ] check one
- [ ] check two
EOF

# A dossier-shaped fixture: spaced value, trailing-comment value.
cat > "$WORK/dossier.md" <<'EOF'
---
remote: gh:hsyvy/demo
permission_mode: bypassPermissions # trusted
model: claude-opus-4-8
north_star: user daily-drives dictation 7 days, zero crashes [provisional 2026-07-02 — confirm]
---
# demo
EOF

# An agent-memory-shaped fixture: metadata nesting + block-list tracks with
# comment items (the memory-sync saga cases).
cat > "$WORK/mem.md" <<'EOF'
---
last_verified: 2026-07-02
metadata:
  type: project
  source_commit: 310f198e49e121129d7a3cf10de8f35558796866
tracks:
  - bin/** # scripts
  - # just a note, no glob
  - "templates/**"
owner: ceo
---
body
EOF

# Empty-block-list variant (`tracks:` then `[]` block scalar).
cat > "$WORK/mem2.md" <<'EOF'
---
tracks:
  []
---
EOF

# CRLF fixture.
printf -- '---\r\nstatus: open\r\ntitle: crlf task\r\n---\r\nbody\r\n' > "$WORK/crlf.md"

# No-frontmatter + unterminated-frontmatter fixtures.
printf 'just a body\nstatus: nope\n' > "$WORK/plain.md"
printf -- '---\nstatus: open\nno closing fence\n' > "$WORK/unterminated.md"

# policies-shaped fixture: keys inside a yaml fence, comments, ints.
cat > "$WORK/policies.md" <<'EOF'
# claudex policies

```yaml
mode: suggest            # off | suggest | auto
dispatch_timeout_secs: 3600
capture_interval_mins: 1
spawn_target: terminal   # desktop = ... | terminal = zero-touch
autonomy_quality_floor: 0.7
```
EOF

# ---------------------------------------------------------------- fm get

ok "fm get flat scalar"        "$("$CD" fm get "$WORK/task.md" status)"  "review"
ok "fm get unquotes title"     "$("$CD" fm get "$WORK/task.md" title)"   "Sign, device-verify, submit [NEEDS-HUMAN]"
ok "fm get --raw keeps quotes" "$("$CD" fm get "$WORK/task.md" title --raw)" '"Sign, device-verify, submit [NEEDS-HUMAN]"'
ok "fm get full session uuid"  "$("$CD" fm get "$WORK/task.md" session)" "bf1d23bc-1667-4f3e-802a-5bbd8113006e"
ok "fm get spaced value whole" "$("$CD" fm get "$WORK/dossier.md" north_star)" "user daily-drives dictation 7 days, zero crashes [provisional 2026-07-02 — confirm]"
ok "fm get strips trailing comment" "$("$CD" fm get "$WORK/dossier.md" permission_mode)" "bypassPermissions"
ok "fm get body decoy ignored" "$("$CD" fm get "$WORK/plain.md" status)" ""
okrc "fm get no-frontmatter rc0" "$("$CD" fm get "$WORK/plain.md" status >/dev/null 2>&1; echo $?)" "0"
ok "fm get missing key empty"  "$("$CD" fm get "$WORK/task.md" nonexistent)" ""
okrc "fm get missing key rc0"  "$("$CD" fm get "$WORK/task.md" nonexistent >/dev/null 2>&1; echo $?)" "0"
okrc "fm get --required miss rc1" "$("$CD" fm get "$WORK/task.md" nonexistent --required >/dev/null 2>&1; echo $?)" "1"
okrc "fm get missing file rc1" "$("$CD" fm get "$WORK/nope.md" status >/dev/null 2>&1; echo $?)" "1"
okrc "fm get unterminated rc2" "$("$CD" fm get "$WORK/unterminated.md" status >/dev/null 2>&1; echo $?)" "2"
ok "fm get CRLF scalar"        "$("$CD" fm get "$WORK/crlf.md" status)" "open"
ok "fm get CRLF spaced value"  "$("$CD" fm get "$WORK/crlf.md" title)"  "crlf task"

# nesting (memory-sync lessons)
ok "fm get nested via plain key"  "$("$CD" fm get "$WORK/mem.md" source_commit)" "310f198e49e121129d7a3cf10de8f35558796866"
ok "fm get dotted path"           "$("$CD" fm get "$WORK/mem.md" metadata.type)" "project"
ok "fm get top-level beats nested" "$("$CD" fm get "$WORK/mem.md" last_verified)" "2026-07-02"
okrc "fm get mapping key rc2"     "$("$CD" fm get "$WORK/mem.md" metadata >/dev/null 2>&1; echo $?)" "2"

# lists
ok "fm get inline empty list json" "$("$CD" fm get "$WORK/task.md" skills --json)" "[]"
ok "fm get block list json"        "$("$CD" fm get "$WORK/mem.md" tracks --json)" '["bin/**", "templates/**"]'
ok "fm get block list lines"       "$("$CD" fm get "$WORK/mem.md" tracks | tr '\n' '|')" "bin/**|templates/**|"
ok "fm get block [] scalar json"   "$("$CD" fm get "$WORK/mem2.md" tracks --json)" "[]"

# multi-key / json shapes
ok "fm get multi json object" "$("$CD" fm get "$WORK/task.md" status project --json)" '{"status": "review", "project": "demo"}'
ok "fm get single json scalar" "$("$CD" fm get "$WORK/task.md" status --json)" '"review"'
ok "fm get json missing = null" "$("$CD" fm get "$WORK/task.md" nonexistent --json)" "null"
ok "fm get multi plain lines" "$("$CD" fm get "$WORK/task.md" status nonexistent project | tr '\n' '|')" "review||demo|"

# ---------------------------------------------------------------- fm set

cp "$WORK/task.md" "$WORK/set1.md"
"$CD" fm set "$WORK/set1.md" status dispatched
ok "fm set replaces value"     "$("$CD" fm get "$WORK/set1.md" status)" "dispatched"
ok "fm set leaves rest intact" "$(grep -c 'body-decoy-must-not-match' "$WORK/set1.md")" "1"
ok "fm set leaves title intact" "$("$CD" fm get "$WORK/set1.md" title)" "Sign, device-verify, submit [NEEDS-HUMAN]"
okrc "fm set missing key rc1"  "$("$CD" fm set "$WORK/set1.md" nonexistent x >/dev/null 2>&1; echo $?)" "1"
"$CD" fm set "$WORK/set1.md" usertask U-0042 --add
ok "fm set --add inserts"      "$("$CD" fm get "$WORK/set1.md" usertask)" "U-0042"
ok "fm set --add stays in fm"  "$(head -20 "$WORK/set1.md" | grep -c '^usertask: U-0042$')" "1"
cp "$WORK/crlf.md" "$WORK/set2.md"
"$CD" fm set "$WORK/set2.md" status done
ok "fm set preserves CRLF"     "$(grep -c $'status: done\r' "$WORK/set2.md")" "1"
"$CD" fm set "$WORK/set1.md" status open project demo2
ok "fm set multi pair (1st)"   "$("$CD" fm get "$WORK/set1.md" status)" "open"
ok "fm set multi pair (2nd)"   "$("$CD" fm get "$WORK/set1.md" project)" "demo2"

# ---------------------------------------------------------------- md section

ok "md section extracts"       "$("$CD" md section "$WORK/task.md" Directive | head -1)" "Do the thing."
ok "md section stops at next ##" "$("$CD" md section "$WORK/task.md" Directive | grep -c 'check one')" "0"
ok "md section verification"   "$("$CD" md section "$WORK/task.md" Verification | tr '\n' '|')" "- [ ] check one|- [ ] check two|"
ok "md section missing empty"  "$("$CD" md section "$WORK/task.md" Nonexistent)" ""
okrc "md section missing rc0"  "$("$CD" md section "$WORK/task.md" Nonexistent >/dev/null 2>&1; echo $?)" "0"
okrc "md section --required rc1" "$("$CD" md section "$WORK/task.md" Nonexistent --required >/dev/null 2>&1; echo $?)" "1"
ok "md section sentinel strip → empty" "$("$CD" md section "$WORK/task.md" Fix --strip-sentinels)" ""
ok "md section sentinel Goal"  "$("$CD" md section "$WORK/task.md" Goal --strip-sentinels)" ""
ok "md section keeps sentinel without flag" "$("$CD" md section "$WORK/task.md" Fix)" "none"
ok "md section max-chars"      "$("$CD" md section "$WORK/task.md" Directive --max-chars 6)" "Do the"
ok "md section exact name only" "$("$CD" md section "$WORK/task.md" Direct)" ""

# ---------------------------------------------------------------- config get

ok "config get fenced key"     "$("$CD" config get "$WORK/policies.md" dispatch_timeout_secs)" "3600"
ok "config get comment strip"  "$("$CD" config get "$WORK/policies.md" spawn_target)" "terminal"
ok "config get mode"           "$("$CD" config get "$WORK/policies.md" mode)" "suggest"
ok "config get --int ok"       "$("$CD" config get "$WORK/policies.md" capture_interval_mins --int)" "1"
okrc "config get --int non-int rc2" "$("$CD" config get "$WORK/policies.md" autonomy_quality_floor --int >/dev/null 2>&1; echo $?)" "2"
ok "config get missing empty"  "$("$CD" config get "$WORK/policies.md" nonexistent)" ""
okrc "config get missing rc0"  "$("$CD" config get "$WORK/policies.md" nonexistent >/dev/null 2>&1; echo $?)" "0"
ok "config get --default"      "$("$CD" config get "$WORK/policies.md" nonexistent --default 42)" "42"
okrc "config get missing file rc1" "$("$CD" config get "$WORK/nope.md" mode >/dev/null 2>&1; echo $?)" "1"

# ---------------------------------------------------------------- summary
echo
echo "claudex-data: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
