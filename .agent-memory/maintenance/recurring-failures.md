---
last_verified: 2026-06-18
source_commit: 27371b8cdc3f56055c4bacf8184f327969679a6f
tracks: ["bin/**", ".claude/skills/**", ".claude/agents/**", "templates/**"]
owner: ceo
---

# Recurring failures — the claudex harness itself

Defect classes that bite when building/operating the harness. Read before changing `bin/`, the skills, the project kit, or the dispatch path.

## Dispatch & permissions
- **Headless `acceptEdits` cannot run Bash.** A `claude -p` dispatch under `permission_mode: acceptEdits` auto-accepts Write/Edit but NOT Bash — so any task needing git/chmod/tests/install stalls (no human to approve) and authors files with **0 commits**. Fix: dispatch build/commit/test tasks to `bypassPermissions` projects (the user's per-project trust dial) or allowlist `Bash(git:*)`/`Bash(chmod:*)` in the kit. (T-0027.)
- **`/goal` once ate the directive.** `dispatch.sh`'s `## Goal` mechanic built `/goal <cond>\n\n<directive>`; `/goal` absorbed the whole message as its condition → 4000-char limit → **0-turn bail recorded as `review`**. Fixed (`59ec310`): the directive rides `--append-system-prompt`, the Goal is capped at 3900 chars, and a 0-turn/errored run now **fails loudly** (status `failed`), not silently `review`. Keep `## Goal` a one-line completion criterion; task detail belongs in `## Directive`.
- **Transient infra ≠ code failure.** Session/usage-limit, 401, and spend failures abort a run mid-flight (e.g. the 2026-06-17 batch of T-0042–T-0045 all hit "session limit · resets 7pm"). The work isn't broken — reset the task to `open` and re-dispatch after the limit resets; `--resume` preserves uncommitted branch work; the kit/memory-init is idempotent so a re-run continues.
- **The per-project lock works — wait, don't fight it.** A second dispatch to a busy project is rejected ("already in flight"). Concurrent spawned-user-task / scheduled sessions dispatch in parallel; serialize per project, watch the lock, re-dispatch when free. (T-0041 vs the concurrent T-0036.)

## Single-writer / self-modification
- **Never dispatch to claudex itself.** Harness engine changes (`bin/`, skills, agents, templates, DESIGN.md) are **CEO-self, in-session** edits — dispatching a headless session into claudex would violate the single-writer rule. Managed-project work is dispatched; claudex work is not.
- **The CEO can't write a managed project's files.** It discovers defect classes during review but can only record them in the dossier; they reach in-repo `.agent-memory/` via a **flush dispatch** (see /sweep write-back). claudex's own `.agent-memory/` (this file) is the exception — the CEO writes it directly.

## Tooling foot-guns
- **Unexpanded shell vars corrupt the JSONL ledger.** A manual `dispatch.sh --resume "$SID"` with `$SID` unset once wrote a literal `"session":""$SID""` into `events.jsonl` → invalid JSON that breaks every jq consumer (incl. `dashboard-data.sh`). `bin/claudex validate` (docs/claudex-core.md §11) now lints the ledger fail-loud — invalid JSON, unknown event types, missing fields, and task↔INDEX drift; run it in `/sweep`. One corrupt line repaired 2026-06-18.
- **Don't reuse a frontmatter key that already carries meaning.** claudex-core M4 first put the task→UserTask link in `parent:` — which the officer layer (DESIGN §6) already uses for task→task hierarchy. Running `claudex validate` against the *real* ledger immediately flagged T-0033/35/46/48; the fix was a distinct key (`usertask:`). Before adding a task-frontmatter field, grep the ledger + DESIGN for the name. (This is also why building against real data, not just fixtures, matters — a green sandbox hid the collision.)
- **Hand-rolled JSON text-merge corrupts files.** The kit's `settings.local.json` merge once produced invalid JSON on inline objects and didn't escape `"`/`\` in the path. Rule: insert after the opening brace *character* (not the line), JSON-escape the value, and test inline / pretty / empty / already-set shapes. (T-0027.)
- **`memory-sync` phantom-uncurated.** A memory/curation commit necessarily appends a journal event newer than the `last_curated` it set, so every clean curation reports ≥1 "uncurated" on the next sync — a cry-wolf that trains readers to ignore the signal. Fix pending (chip): count only `event:"commit"` entries with `ts > last_curated` whose commit ≠ `source_commit`/`.last-commit-hash`, and exclude `session_end`. (T-0041.)

## Memory-layer review notes
- **`tracks:` globs must be repo-root-relative.** A curated file whose `tracks` glob omits the real subdir prefix (e.g. `Assets/...` instead of `ReflectArrowOut/Assets/...`) makes `memory-sync` silently miss all staleness — the worst failure mode for a staleness tool. Verify globs resolve to real paths. (T-0029.)
- **A staleness tool's worst bug is a silent false-negative.** Every reviewer-found defect in `memory-sync` was a silent-miss (CRLF skip, block-style tracks, uncurated-no-baseline). Fix silent-misses even when "minor."
