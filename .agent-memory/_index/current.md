---
last_verified: 2026-06-18
source_commit: 27371b8cdc3f56055c4bacf8184f327969679a6f
tracks: []
owner: ceo
---

# Current state — claudex harness

## Status
Active thread = **claudex core: typed delivery contracts** (`docs/claudex-core.md`) — formalising the dispatch/state layer so autonomous delegation is *trustworthy* (never reports unverified "done"; safe retry) and *legible* (user-intent graph). Supersedes the rejected `claudexd` resident-daemon idea: **typed contracts on the existing bash backbone, no daemon** (a daemon is at most an optional phase-2 on-demand `claudex serve`). **M0–M3 built, tested (59-case suite), committed** — M0–M2 in `31e953c`; M3 = receipt emission (system-prompt injection, no fleet rollout) + first-class Questions (`Q-NNNN`). **M4** (UserTask `U-NNNN` graph) is the remaining milestone.

Prior thread — the project-local memory layer (`.agent-memory/`) — is **shipped and complete**: live on all 6 managed projects + claudex itself, each repo self-loading via committed `CLAUDE.md`, with a dedicated `memory-keeper` judge.

## Active priorities
- **claudex core — M4 next.** M0–M3 done & committed (below). **M4** = UserTask graph (`U-NNNN`) over inbox items + `T-NNNN` children: extend `task-new.sh`'s allocator to mint `U-NNNN`, add `parent:`/`children:` frontmatter, derive U-status from children. Small follow-ups: wire `bin/claudex validate` into `/sweep`; route the existing phone "answer <id>:" path (DESIGN §9) through `claudex question answer`.
- Open chips: `memory-sync` phantom-uncurated refinement (pending). Grow-on-demand: claudex's own `codebase/*` curation; the dadiAI stray-`</content>` sweep.

## Recent changes
- **claudex core M0–M2 (`31e953c`):** `bin/claudex` CLI + `claudex-resolve.sh` (pure two-tier resolution), `claudex-event.sh`/`claudex-events.sh` (typed events + vocab source of truth), `claudex-set-status.sh` (validated transitions + index regen), `claudex-validate.sh` (fail-loud ledger lint). `dispatch.sh` pre-cleans + reads the delivery receipt, classifies via `claudex-resolve` (envelope = liveness, receipt = intent), regenerates `INDEX.md` in the status-write path (kills task↔INDEX drift). Strict superset of the old classifier.
- **claudex core M3:** receipt **emission** via system-prompt injection in `dispatch.sh` (every run, no fleet rollout needed — `.claude/state/` is already gitignored) + first-class **Questions** (`Q-NNNN`: `bin/claudex-question.sh` open/answer/list, stored in `ledger/questions/`); dispatch mints a `Q-NNNN` per receipt question, `answer` resumes the bound session. Staleness refined: pre-run delete + per-project lock guarantee freshness, so receipt `session_id` is now an *optional* cross-check (a `claude -p` worker can't reliably self-report it). 59-case suite green.
- **Ledger corruption fixed:** `claudex validate` found one invalid `events.jsonl` line (an unexpanded `$SID` leaked into JSON, breaking jq consumers) and it was repaired — see `maintenance/recurring-failures.md`.
- Memory layer: rollout COMPLETE 2026-06-17 (all 6 projects + claudex; T-0042–T-0045 done). Read path (`27371b8`); Phase 3 engine (`a5b300a`); `memory-keeper` judge (`af93569`).

## Known blockers
- None for claudex core or the memory layer. Standing: zavi-mac has several `review`-status tasks awaiting close-out; see `ledger/INDEX.md`.

## Start here
- **claudex core spec:** `docs/claudex-core.md` — the typed-contracts build (§4 receipt, §5 two-tier resolution, §6 statuses, §12 milestones/acceptance).
- Full design: `DESIGN.md` (read on demand). This `.agent-memory/` is the harness's operational/codebase model; `registry/` is managed-project memory; the global `~/.claude` profile is user/feedback memory (auto-loaded separately — claudex's `autoMemoryDirectory` is deliberately NOT repointed here, so this layer loads via `CLAUDE.md`).
- `maintenance/recurring-failures.md` — harness defect classes. **Read before changing `bin/`, skills, the kit, or the dispatch path.**
