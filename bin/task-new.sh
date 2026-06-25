#!/bin/bash
# task-new.sh — allocate the next ledger task id UNDER LOCK and create the
# skeleton task file. Required now that multiple claudex sessions (spawned
# user-task sessions + the main CEO session) can create tasks concurrently.
# usage: task-new.sh <project> <short title...>     → echoes the new id
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="${1:?usage: task-new.sh <project> <short title>}"; shift
TITLE="${*:?usage: task-new.sh <project> <short title>}"

LOCK="$ROOT/.locks/ledger-id.lock"
mkdir -p "$ROOT/.locks" "$ROOT/ledger/tasks" "$ROOT/ledger/archive"
acquired=no
for _ in $(seq 1 50); do
  if mkdir "$LOCK" 2>/dev/null; then acquired=yes; break; fi
  pid="$(cat "$LOCK/pid" 2>/dev/null || echo "")"
  if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then rm -rf "$LOCK"; continue; fi
  sleep 0.1
done
[ "$acquired" = yes ] || { echo "task-new.sh: could not acquire id lock" >&2; exit 1; }
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

LAST="$(ls "$ROOT/ledger/tasks" "$ROOT/ledger/archive" 2>/dev/null \
  | grep -E '^T-[0-9]{4}\.md$' | sort | tail -1 | sed 's/^T-0*//; s/\.md$//')"
NEXT=$(( ${LAST:-0} + 1 ))
ID="$(printf 'T-%04d' "$NEXT")"
F="$ROOT/ledger/tasks/$ID.md"
[ -e "$F" ] && { echo "task-new.sh: $F already exists" >&2; exit 1; }

NOW_D="$(date +%Y-%m-%d)"
NOW_TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
SESSION="${CLAUDE_CODE_SESSION_ID:-none}"
cat > "$F" <<EOF
---
id: $ID
title: $TITLE
status: open
project: $PROJECT
created: $NOW_D
session: none
created_by: $SESSION
retries: 0
---
# $TITLE

## Goal
pending — one-line completion condition for \`/goal\` (state how it is verified); dispatch loops the session until it holds. e.g. "<artifact> committed + pushed to the PR; \`git log\` shows it; \`swift test\` green."

## Directive
pending

## Fix
none

## Verification
pending

## Follow-ups
none yet

## Reviews
none yet

## Outcome
pending

## Log
- $NOW_TS created by task-new.sh
EOF

"$ROOT/bin/append.sh" "$ROOT/ledger/events.jsonl" \
  "{\"ts\":\"$NOW_TS\",\"event\":\"task_created\",\"task\":\"$ID\",\"project\":\"$PROJECT\"}" >/dev/null 2>&1 || true
"$ROOT/bin/ledger-index.sh" >/dev/null
echo "$ID"
