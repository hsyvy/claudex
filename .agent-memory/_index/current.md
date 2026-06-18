---
last_verified: 2026-06-18
source_commit: 27371b8cdc3f56055c4bacf8184f327969679a6f
tracks: []
owner: ceo
---

# Current state — claudex harness

## Status
Active thread = **claudex core: typed delivery contracts** (`docs/claudex-core.md`) — formalising the dispatch/state layer so autonomous delegation is *trustworthy* (never reports unverified "done"; safe retry) and *legible* (user-intent graph). Supersedes the rejected `claudexd` resident-daemon idea: **typed contracts on the existing bash backbone, no daemon** (a daemon is at most an optional phase-2 on-demand `claudex serve`). M0–M2 built & tested (working tree, commit pending).

Prior thread — the project-local memory layer (`.agent-memory/`) — is **shipped and complete**: live on all 6 managed projects + claudex itself, each repo self-loading via committed `CLAUDE.md`, with a dedicated `memory-keeper` judge.

## Active priorities
- **claudex core — next milestones.** M0–M2 done (below). **M3** = first-class Questions (`Q-NNNN`) replacing the QUESTIONS.md line-count heuristic + the fleet kit flip (template `CLAUDE.md` instructs the worker to emit `.claude/state/result.json`; `install-kit`/`doctor` propagate; gitignore the receipt) — same rollout shape as the memory layer. **M4** = UserTask graph (`U-NNNN`) over inbox items + `T-NNNN` children (extend `task-new.sh` allocator). Small follow-up: wire `bin/claudex validate` into `/sweep`.
- Open chips: `memory-sync` phantom-uncurated refinement (pending). Grow-on-demand: claudex's own `codebase/*` curation; the dadiAI stray-`</content>` sweep.

## Recent changes
- **claudex core M0–M2 (working tree, uncommitted):** new `bin/claudex` CLI + `claudex-resolve.sh` (pure two-tier resolution), `claudex-event.sh` (typed events), `claudex-set-status.sh` (validated transitions + index regen), `claudex-validate.sh` (fail-loud ledger lint), `claudex-events.sh` (event-vocabulary source of truth). `dispatch.sh` now pre-cleans + reads a **session-matched delivery receipt**, classifies via `claudex-resolve` (envelope = liveness, receipt = intent), and regenerates `INDEX.md` in the status-write path — killing the task/INDEX drift class. 39-case offline acceptance suite green, incl. the triplet (clean / crashed / stale receipt). **Inert-but-correct until M3:** no project emits a receipt yet, so dispatch falls back to identical envelope behaviour.
- **Ledger corruption fixed:** `claudex validate` found one invalid `events.jsonl` line (an unexpanded `$SID` leaked into JSON, breaking jq consumers) and it was repaired — see `maintenance/recurring-failures.md`.
- Memory layer: rollout COMPLETE 2026-06-17 (all 6 projects + claudex; T-0042–T-0045 done). Read path (`27371b8`); Phase 3 engine (`a5b300a`); `memory-keeper` judge (`af93569`).

## Known blockers
- None for claudex core or the memory layer. Standing: zavi-mac has several `review`-status tasks awaiting close-out; see `ledger/INDEX.md`.

## Start here
- **claudex core spec:** `docs/claudex-core.md` — the typed-contracts build (§4 receipt, §5 two-tier resolution, §6 statuses, §12 milestones/acceptance).
- Full design: `DESIGN.md` (read on demand). This `.agent-memory/` is the harness's operational/codebase model; `registry/` is managed-project memory; the global `~/.claude` profile is user/feedback memory (auto-loaded separately — claudex's `autoMemoryDirectory` is deliberately NOT repointed here, so this layer loads via `CLAUDE.md`).
- `maintenance/recurring-failures.md` — harness defect classes. **Read before changing `bin/`, skills, the kit, or the dispatch path.**
