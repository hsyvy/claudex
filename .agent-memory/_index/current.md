---
last_verified: 2026-06-21
source_commit: 1ccbe07f830725e80090ecc73d43ecae57bbc885
tracks: []
owner: ceo
---

# Current state — claudex harness

## Status
Active thread = **claudex core: typed delivery contracts** (`docs/claudex-core.md`) — formalising the dispatch/state layer so autonomous delegation is *trustworthy* (never reports unverified "done"; safe retry) and *legible* (user-intent graph). Supersedes the rejected `claudexd` resident-daemon idea: **typed contracts on the existing bash backbone, no daemon** (a daemon is at most an optional phase-2 on-demand `claudex serve`). **M0–M4 built, tested, committed, AND wired into the live flow** — M0–M2 `31e953c`; M3 (emission + Questions `Q-NNNN`) `6ff3213`; M4 (UserTask `U-NNNN`) `edd7b23`; the `/user-task`÷`/sweep`÷`/inbox` wiring `f207a16`; committed regression suite `test/claudex-core.sh` (59 sandboxed cases) `6a7d780`. The spec is fully implemented.

Prior thread — the project-local memory layer (`.agent-memory/`) — is **shipped and complete**: live on all 6 managed projects + claudex itself, each repo self-loading via committed `CLAUDE.md`, with a dedicated `memory-keeper` judge.

## Active priorities
- **claudex core — COMPLETE (built, wired, tested, committed).** Live now: the next dispatch emits + resolves a delivery receipt; the next `/user-task` builds a `U-NNNN` graph; `/sweep` lints via `claudex validate` + rolls up U-status; `/inbox` routes `Q-NNNN` answers through `claudex question answer`. No open work items. **Key fact:** task→UserTask back-ref is `usertask:` frontmatter — NOT `parent:`, which the officer layer (DESIGN §6) owns for task→task hierarchy.
- Open chips: `memory-sync` phantom-uncurated refinement (pending). Grow-on-demand: claudex's own `codebase/*` curation; the dadiAI stray-`</content>` sweep.
- **Fusion Phase 2 (pending):** `bin/fusion.sh` locked envelope + data-driven `fusion/panel.json` roster (add more families) + one combined `ledger/runs/fusion-*.md` / `fusion_*` events; then rewrite CTO §2/§6 to reference the primitive. Phase 1 (`/fusion` + `fusion-judge`) is live today via the Agent tool + `codex-consult.sh`.

## Recent changes
- **Fusion primitive — Phase 1 built (2026-06-21):** new `/fusion` skill (`.claude/skills/fusion/SKILL.md`) + `fusion-judge` agent (`.claude/agents/fusion-judge.md`) = multi-model deliberation (panel → judge → synthesis). CEO is the outer model + gate; panel = a fresh `Plan`/`Explore` Claude subagent ‖ `codex-consult.sh` (gpt-5.5) run concurrently; `fusion-judge` does the structured compare (`deliberate`|`review` modes); CEO synthesizes **winner-per-decision**; one-way doors add a `codex-consult challenge` cross-pass + ground-truth check. **Zero changes** to `codex-consult.sh`/`codex-review.sh` — it orchestrates the existing modes. The named generalization of the CTO planning panel (§2) + review gate (§6).
- **claudex core M0–M2 (`31e953c`):** `bin/claudex` CLI + `claudex-resolve.sh` (pure two-tier resolution), `claudex-event.sh`/`claudex-events.sh` (typed events + vocab source of truth), `claudex-set-status.sh` (validated transitions + index regen), `claudex-validate.sh` (fail-loud ledger lint). `dispatch.sh` pre-cleans + reads the delivery receipt, classifies via `claudex-resolve` (envelope = liveness, receipt = intent), regenerates `INDEX.md` in the status-write path (kills task↔INDEX drift). Strict superset of the old classifier.
- **claudex core M3:** receipt **emission** via system-prompt injection in `dispatch.sh` (every run, no fleet rollout needed — `.claude/state/` is already gitignored) + first-class **Questions** (`Q-NNNN`: `bin/claudex-question.sh` open/answer/list, stored in `ledger/questions/`); dispatch mints a `Q-NNNN` per receipt question, `answer` resumes the bound session. Staleness refined: pre-run delete + per-project lock guarantee freshness, so receipt `session_id` is now an *optional* cross-check (a `claude -p` worker can't reliably self-report it). 59-case suite green.
- **claudex core M4:** UserTask graph (`U-NNNN`) — `bin/claudex-usertask.sh` (new/link/status/set/show/list), records in `ledger/usertasks/U-NNNN.json`; task→U back-ref via **`usertask:`** frontmatter (collision with the officer `parent:` key caught by validating the real ledger). Rollup = derive, blocked wins (all done→done; any blocked→needs_input; any failed→failed; else in_progress). `claudex validate` checks both link directions.
- **claudex core wiring + tests:** `/user-task` mints a `U-NNNN` on claim and links each `T-NNNN`; `/sweep` runs `claudex validate` + recomputes U-rollups; `/inbox` routes `answer <Q-NNNN>` through `claudex question answer` (`f207a16`). Committed regression suite `test/claudex-core.sh` — 59 sandboxed cases, no live-ledger dependency (`6a7d780`). Also committed a standalone pre-existing `/user-task` edit (Read embedded screenshots into the directive, `44be8fa`).
- **Ledger corruption fixed:** `claudex validate` found one invalid `events.jsonl` line (an unexpanded `$SID` leaked into JSON, breaking jq consumers) and it was repaired — see `maintenance/recurring-failures.md`.
- Memory layer: rollout COMPLETE 2026-06-17 (all 6 projects + claudex; T-0042–T-0045 done). Read path (`27371b8`); Phase 3 engine (`a5b300a`); `memory-keeper` judge (`af93569`).
- **`memory-sync` block-schema parser fix (2026-06-20):** the reconciler now parses the `metadata:`-nested + block-list `tracks:` frontmatter agents actually write — it had been silently false-cleaning 5 of 6 projects ("0 stale" despite moved code). Now surfaces real drift (zavi-mac 7 stale, reflect-arrow-out 5) with zero spurious warnings; added `templates/agent-memory-kit/tests/memory-sync-frontmatter.sh`. Fixed upstream in AgentMemory (`0b6a59f`, T-0063) + re-vendored (`VENDORED.md` re-pinned `e9af39f`→`0b6a59f`) — copies in sync. Detail in `maintenance/recurring-failures.md`.

## Known blockers
- None for claudex core or the memory layer. Standing: zavi-mac has several `review`-status tasks awaiting close-out; see `ledger/INDEX.md`.

## Start here
- **claudex core spec:** `docs/claudex-core.md` — the typed-contracts build (§4 receipt, §5 two-tier resolution, §6 statuses, §12 milestones/acceptance).
- Full design: `DESIGN.md` (read on demand). This `.agent-memory/` is the harness's operational/codebase model; `registry/` is managed-project memory; the global `~/.claude` profile is user/feedback memory (auto-loaded separately — claudex's `autoMemoryDirectory` is deliberately NOT repointed here, so this layer loads via `CLAUDE.md`).
- `maintenance/recurring-failures.md` — harness defect classes. **Read before changing `bin/`, skills, the kit, or the dispatch path.**
