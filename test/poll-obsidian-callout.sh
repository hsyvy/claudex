#!/bin/bash
# test/poll-obsidian-callout.sh — offline acceptance suite for the Obsidian
# CALLOUT BLOCK task lane (the 4th intake mode in bin/poll-obsidian.sh).
#
# Pure + sandboxed: a throwaway vault + a stub inbox.sh that records every
# captured payload (stdin + the --project arg) to a log. No real vault, no
# network. Run:  bash test/poll-obsidian-callout.sh
# Exits non-zero if any case fails.
#
# Semantics under test: a `> [!claudex]` callout in an UNFLAGGED note = one task.
# The title is a free-text HEADLINE (leads the task body, labels the sent-stamp),
# NOT a route. Routing is the note's YAML `project:` (or triage) — like the other
# lanes. Consume flips the type to `[!claudex-sent]` AND stamps a visible header.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0; FAIL=0
chk() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; PASS=$((PASS+1)); else echo "FAIL  $1"; FAIL=$((FAIL+1)); fi; }
no()  { if eval "$2" >/dev/null 2>&1; then echo "FAIL  $1"; FAIL=$((FAIL+1)); else echo "PASS  $1"; PASS=$((PASS+1)); fi; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

VAULT="$WORK/vault"; LOG="$WORK/captures.log"; STUB="$WORK/inbox.sh"
mkdir -p "$VAULT"; : > "$LOG"

# Stub inbox.sh: append "PROJ=<project>" then the full payload then a delimiter,
# and print a fake item path whose trailing digits are the id fragment.
cat > "$STUB" <<EOF
#!/bin/bash
proj=""; while [ \$# -gt 0 ]; do case "\$1" in --project) proj="\$2"; shift 2;; *) shift;; esac; done
payload="\$(cat)"
{ printf 'PROJ=%s\n' "\$proj"; printf '%s\n' "\$payload"; printf -- '----8<----\n'; } >> "$LOG"
echo "$VAULT/.item-\$RANDOM.md"
EOF
chmod +x "$STUB"

run(){ CLAUDEX_OBSIDIAN_DIR="$VAULT" CLAUDEX_INBOX_BIN="$STUB" bash "$REPO/bin/poll-obsidian.sh"; }
captures(){ grep -c -- '----8<----' "$LOG"; }

# --- Daily note, descriptive title, NO YAML project -> triage route ------------
cat > "$VAULT/Daily.md" <<'EOF'
# 2026-06-24

Some unrelated journal text.

> [!claudex] Fix the undo stutter
> The undo animation stutters on first tap after a cold level load.
> Repro: kill app, open level 4, tap undo immediately.
> Acceptance: no stutter, holds 60fps.

More journaling below, untouched.
EOF

# --- Descriptive title + YAML project: route is YAML, NOT the title ------------
cat > "$VAULT/Routed.md" <<'EOF'
---
project: example-game
---
> [!claudex] Make the title descriptive, not a project
> Body line one of the directive.
> Body line two.
EOF

# --- Titleless callout, YAML project -> body-only task, route from YAML --------
cat > "$VAULT/WithProj.md" <<'EOF'
---
project: example-app
---
> [!claudex]
> Swallow the hands-free hotkey at the event tap.
> Stop the macOS Look Up leak.
EOF

# --- Draft callout: ignored ---------------------------------------------------
cat > "$VAULT/Draft.md" <<'EOF'
> [!claudex-draft] something
> not ready yet
EOF

# --- Foldable `+` callout + a coexisting inline #claudex box ------------------
cat > "$VAULT/Mixed.md" <<'EOF'
> [!claudex]+ Build the example-grid loader
> Wire win-detection to the lock view.

- [ ] separate one-line inline task #claudex
EOF

# --- File-flagged note containing a callout: file flag WINS (whole note) -------
cat > "$VAULT/Flagged.md" <<'EOF'
---
claudex: new
project: example-video
---
Whole-note spec.
> [!claudex] inner callout
> this is part of the prose, not its own task
EOF

run >/dev/null 2>&1

# --- Capture + routing ---------------------------------------------------------
chk "captures the basic callout block"          "grep -q 'undo animation stutters' '$LOG'"
chk "callout body is multi-line (keeps repro)"  "grep -q 'Repro: kill app' '$LOG'"
chk "descriptive title leads the task body"     "grep -A1 'PROJ=' '$LOG' | grep -q 'Fix the undo stutter'"
no  "title is NOT used as a route"              "grep -q 'PROJ=Fix the undo stutter' '$LOG'"
no  "unrelated journal text is NOT captured"    "grep -q 'Some unrelated journal text' '$LOG'"

chk "YAML project routes (not the title)"       "grep -q 'PROJ=example-game' '$LOG'"
no  "Routed title not used as a route"          "grep -q 'PROJ=Make the title' '$LOG'"
chk "Routed title leads its task body"          "grep -A1 'PROJ=example-game' '$LOG' | tail -1 | grep -q 'Make the title descriptive'"

chk "titleless callout routes from YAML"        "grep -q 'PROJ=example-app' '$LOG'"
chk "titleless task is body-only (no headline)" "grep -A1 'PROJ=example-app' '$LOG' | tail -1 | grep -q 'Swallow the hands-free'"

no  "draft callout is ignored"                  "grep -q 'not ready yet' '$LOG'"

chk "foldable + callout captured"               "grep -q 'example-grid loader' '$LOG'"
chk "coexisting inline box still captured"      "grep -q 'separate one-line inline task' '$LOG'"

chk "file-flagged note captured as ONE whole"   "grep -q 'Whole-note spec' '$LOG'"
no  "flagged-note callout not a 2nd task"        "grep -q 'PROJ=inner callout' '$LOG'"

# --- Consume: flip + visible header stamp --------------------------------------
chk "Daily callout flipped to -sent"            "grep -q '\[!claudex-sent\]' '$VAULT/Daily.md'"
chk "WithProj callout flipped to -sent"          "grep -q '\[!claudex-sent\]' '$VAULT/WithProj.md'"
chk "Mixed callout flipped to -sent"             "grep -q '\[!claudex-sent\]' '$VAULT/Mixed.md'"
chk "Mixed inline box flipped to [x]"            "grep -q -- '- \[x\] separate one-line' '$VAULT/Mixed.md'"
no  "Draft callout NOT flipped"                  "grep -q '\[!claudex-sent\]' '$VAULT/Draft.md'"

chk "Daily header carries the ✅ sent stamp"      "grep -q '✅ sent' '$VAULT/Daily.md'"
chk "stamp carries an ISO date"                  "grep -qE '✅ sent [0-9]{4}-[0-9]{2}-[0-9]{2}' '$VAULT/Daily.md'"
chk "stamp label = the title (headline)"         "grep -q '✅ sent .* · Fix the undo stutter' '$VAULT/Daily.md'"
chk "stamp appends the item-id fragment"         "grep -qE '· #[0-9]+' '$VAULT/Daily.md'"
chk "foldable + marker preserved on consume"     "grep -q '\[!claudex-sent\]+ ✅ sent' '$VAULT/Mixed.md'"
# titleless callout: label falls back to the YAML project, no dangling ' · ·'
chk "titleless stamp label = YAML project"       "grep -q '✅ sent .* · example-app' '$VAULT/WithProj.md'"
no  "no dangling ' · ' on titleless stamp"       "grep -qE '✅ sent [0-9-]+ ·[[:space:]]*·' '$VAULT/WithProj.md'"

# --- Idempotency — nothing re-imports ------------------------------------------
N1="$(captures)"
run >/dev/null 2>&1
chk "second run imports nothing new"             "[ \"$(captures)\" = \"$N1\" ]"

echo; echo "poll-obsidian-callout: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
