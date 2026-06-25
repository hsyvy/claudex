#!/usr/bin/env bash
# Seed the gitignored operating-state dirs for a fresh claudex checkout.
# Idempotent: only creates dirs / INDEX stubs that are missing; never overwrites
# existing operator data. Run once after cloning.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKEL="$ROOT/templates/workspace-skeleton"

mkdir -p "$ROOT/ledger/tasks" "$ROOT/ledger/archive" "$ROOT/ledger/usertasks" \
         "$ROOT/ledger/questions" "$ROOT/ledger/runs" \
         "$ROOT/registry" "$ROOT/inbox/processed" "$ROOT/.agent-memory"

[ -f "$ROOT/ledger/INDEX.md" ]    || cp "$SKEL/ledger/INDEX.md"    "$ROOT/ledger/INDEX.md"
[ -f "$ROOT/registry/INDEX.md" ]  || cp "$SKEL/registry/INDEX.md"  "$ROOT/registry/INDEX.md"
[ -f "$ROOT/ledger/events.jsonl" ] || : > "$ROOT/ledger/events.jsonl"
[ -f "$ROOT/.agent-memory/MEMORY.md" ] || printf '# Memory index\n\n_(empty — claudex'\''s own curated memory seeds as you work)_\n' > "$ROOT/.agent-memory/MEMORY.md"

echo "Workspace seeded under $ROOT (ledger/ registry/ inbox/ .agent-memory/)."
