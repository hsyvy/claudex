# Feature Spec — Structural Index + Agent-Memory Hardening

Status: **Proposed (decisions locked, pending sign-off)** · Drafted 2026-06-26 · Supersedes nothing; extends [`docs/agent-memory.md`](../agent-memory.md) (v1 substrate).
Decision basis: `/fusion` run `ledger/runs/fusion-strategy-20260625T140942Z-31482.md` (Claude `Plan` leg, repo-grounded · Codex `gpt-5.5` leg, clean-room · `fusion-judge` verdict, repo-verified).

---

## 0. Problem statement

Two coupled problems for coding agents working in claudex-managed repos:

1. **Context problem** — agents burn context window locating code, loading too-large files, and re-deriving understanding the harness already paid to learn once.
2. **Speed-to-solve** — wall-clock and tool-round-trips from task start to a correct, verified change.

The existing `.agent-memory/` substrate (v1) is a good **navigational index at FILE granularity** — its task-routing + symbol→path tables + defect-class registry genuinely replace grep for "which file." An audit of the best-curated project (zavi-mac) found it **leaks at three points**:

- **(a)** No `file:line` anchors → the agent still greps *within* a 300-line file.
- **(b)** Build/release knowledge is undifferentiated prose → re-read, not looked-up.
- **(c)** `source_commit` freshness markers held a branch name / stale SHA → staleness undetectable, trust decays.

This spec finalizes the architecture to close those leaks **without** adopting a runtime code-graph engine.

---

## 1. Core thesis (validated by the panel)

> A code graph makes an agent **find** code faster; it does not make the agent **understand** faster. The slow, expensive part of identify-and-solve is **re-discovering known traps** (the curated layer), not **locating files** (the structural layer).

Both panels converged on this from different starting points (Claude grounded in the repo; Codex clean-room). Optimize **signal-per-token + front-loaded traps**, not coverage.

---

## 2. Architecture — the invariant and the ramp

### 2.1 The invariant: a two-layer seam

| Layer | Content | Source of truth | Gate |
|---|---|---|---|
| **L1 — Structural** | symbol → `file:line`, related-test links, entry points, build/config/asset locations | machine-rederivable (deterministic) | **none** — deterministic |
| **L2 — Curated** | invariants, defect signatures, ADRs, task-routing, verification recipes, negative-space | head-only judgment | **memory-keeper / human** |

**Rule: never hand-curate L1; never auto-generate L2.** The two layers want *opposite* review gates — scope the memory-keeper gate to L2 only.

### 2.2 The ramp: L1's implementation slides with repo scale

The seam is fixed; **L1's implementation is scale-triggered.** L2 is unchanged across all tiers and stays the higher-leverage layer throughout.

| Repo scale | L1 implementation | Trigger to move up |
|---|---|---|
| **Current fleet** (≤ ~tens of k LOC) | generate-on-read CLI, cache by HEAD SHA, gitignored | default |
| **~100–250k LOC / 1–2k files** | persisted **incremental** index (SQLite + per-file content hash), direct-queried | grep stops fitting one tool result; regen latency painful |
| **500k+ / many daily agents** | full code-graph engine (ranked BM25+vector retrieval, multi-hop traversal), optionally MCP | ranked retrieval materially affects *correctness*, not just convenience |

**Design consequence:** L1 sits behind a **thin, stable interface** (`claudex symbols`, `claudex callers`) from day one. What's behind it (tree-sitter generator → SQLite index → graph engine) is swappable **without changing the workflow rule or L2.** This is the cheap insurance against a future large-project onboarding forcing a rip-out.

---

## 3. Final decisions (winner-per-decision)

Each decision names its winning source. "Overruled" = the original candidate design was wrong.

### D1 — L1 is generate-on-read, NOT committed markdown, NOT a commit hook. *(Overruled candidate. Winner: Claude; Codex concurs.)*
A committed `.md` symbol index is the worst of all worlds: rots between commits, **200-line diff churn per refactor** (degrades the human review gate L2 depends on), merge-conflicts across worktrees, and **silently no-ops in headless `acceptEdits`** (workers can't run Bash → confidently-wrong index = silent false-negative).
**Decision:** a read-only CLI (`claudex symbols <query>` / `claudex callers <symbol>`) resolves against the **working tree** at query time; optional cache lives in a **gitignored** `.agent-memory/_generated/`, keyed by HEAD SHA, rebuilt lazily when `git rev-parse HEAD` differs from the cache stamp. Satisfies the "no MCP/daemon" constraint via an invoked CLI — and **cannot go stale**.

### D2 — Staleness is already detectable; the fix is a validation LINT, not new architecture. *(Overruled premise (c). Winner: Claude — repo-confirmed by judge.)*
`memory-sync.sh` already implements real-SHA staleness via `tracks:` pathspecs (`git log <source_commit>..HEAD -- <globs>`) and even documents the silent-false-clean trap. zavi-mac had **bad data** (a branch name where a SHA belongs), not a missing capability.
**Decision:** add a validation lint (extend `bin/doctor.sh` / a `claudex validate`): **reject** any `source_commit` that isn't a 40-hex SHA reachable in history; **reject** `tracks:` globs that match no path (promote today's vacuous-glob warning to a hard failure). Cheapest, highest-ROI item on either panel's list.

### D3 — L1 de-emphasizes callers/callees; adds related-test + asset/config links. *(Refined candidate. Winner: Codex.)*
Multi-hop traversal is "easy to overvalue" at these sizes. Higher-value links: symbol→`file:line`, **related test file**, build/config/release locations, **Unity scene/prefab/serialized-ref** and **Swift target/entitlements/Info.plist** (symbol graphs miss these entirely).

### D4 — L2 is sharply TYPED, not prose. *(Consensus.)*
Typed records: task routes, invariants, **defect signatures** (symptom → likely cause → files → invariant → **verification command**), release recipes, false trails / negative-space, ADRs, verification matrix. Fixes leak (b) — build/release knowledge becomes lookup, not re-read.

### D5 — Adopt BOTH "biggest miss" findings.
- **Write-back latency (Claude, repo-confirmed):** traps die in review because the flush dispatch often never runs → L2 is **under-populated, not stale**. Make trap-capture a **mandatory close-out step of the dispatch that hit the trap** (see C3 for the single-writer caveat).
- **Verification memory (Codex — strongest new idea):** capture per repo the cheapest trustworthy proof-of-change — fastest type-check, smallest relevant test, full validation, release cmd, known-flaky checks, env assumptions. Speed-to-solve includes speed-to-**confirm**.

### D6 — Memory governance: define what earns an L2 entry. *(Codex.)*
A trap is admitted only if **recurring, expensive, surprising, or safety-critical.** Mediocre trap memory is *harmful* (agents overweight stale/vague guidance) — the gate is a quality filter, not a formality.

### D7 — Defer the runtime engine. *(Consensus.)*
No vector store, no graph DB, no MCP server at current scale. Revisit only on the ramp triggers in §2.2 — and when a large project is genuinely on the horizon, **re-run a focused fusion** ("buy gitnexus/codegraph vs. build incremental SQLite indexer") grounded in the real repo rather than deciding speculatively.

---

## 4. Blind spots both panels missed — resolved here

- **B1 — Cross-layer drift.** A curated L2 trap cites a line; a refactor moves it; L1 updates but L2 now points wrong.
  **Resolution:** L2 cites **symbols, never raw line numbers**; generate-on-read L1 resolves symbol→current line at read time. (This is an independent reason to *prefer* D1's generate-on-read model.)
- **B2 — Token cost of the memory itself.** The point is saving context, yet the index/playbooks/matrix consume boot budget.
  **Resolution:** L1 is generate-on-**demand** (queried), never loaded on boot. L2 stays thin; payload files are pull-on-task-type via the routing layer (already the v1 model).
- **B3 — Single-writer collision.** "Mandatory close-out capture by the dispatch" works for **managed projects** (the worker writes its own `.agent-memory/` at task close). For **claudex's own repo**, the CEO is the only writer (headless workers can't write claudex memory).
  **Resolution:** D5's capture rule is **target-dependent** — worker-written in managed projects; CEO-written for claudex itself. Do not write one rule for both.
- **B4 — Multi-language maintenance cost.** Tree-sitter grammar + build-system coverage for C# (Unity) + Swift + TS simultaneously is the real L1 cost driver.
  **Resolution:** pilot L1 on **one language first** (see §6); generalize only after the output beats hand-curation. Grammar/maintenance ownership is an explicit line item, not assumed free.

---

## 5. Implementation plan (ROI-ordered)

### Tier 0 — hours, no new infra *(do first)*
- **T0.1** `source_commit` / `tracks:` validation lint (D2) — wire into `bin/doctor.sh`; hard-fail on non-reachable SHA or vacuous glob.
- **T0.2** Populate the empty "Generated / vendored (avoid)" lists in each `repo-map.md` for Unity (`Library/`, `obj/`, `*.meta`) and Swift (`DerivedData/`) — reclaims more context per task than any index.

### Tier 1 — the proven leak
- **T1.1** `claudex symbols` / `claudex callers` generate-on-read CLI (D1): tree-sitter over working tree → symbol→`file:line` + related-test links (D3); cache in gitignored `.agent-memory/_generated/` keyed by HEAD SHA.
- **T1.2** Workflow rule update: agent's first action is **Read-known-`file:line`-first**, not grep; offload broad search to `scout`/`Explore` subagents (already the norm).

### Tier 2 — the high-leverage layer
- **T2.1** Type the defect registry as **defect signatures** (D4) with a verification command per entry.
- **T2.2** **Verification matrix** per repo (D5): quick-check / full-check / release-check commands + known-flaky + env assumptions.
- **T2.3** Mandatory trap-capture close-out (D5/B3), target-dependent writer.
- **T2.4** Memory-governance admission rule in the memory-keeper gate (D6).

### Tier 3 — settle it empirically
- **T3.1** Dispatch instrumentation: extend `ledger/events.jsonl` with tool-calls + wall-time **to-first-edit** (L1 metric) and failed-dispatch-cycles + review-reject-rounds (L2 metric).
- **T3.2** A/B: run a sample of historical tasks with `recurring-failures.md` withheld vs. present. **Prediction:** L1 moves to-first-edit modestly; L2 moves failed-cycles sharply. If L2 doesn't move, the trap-layer is over-invested and this spec is wrong — instrument before believing it.

### Deferred — `D7`
Runtime retrieval / vector / graph engine. Gated on §2.2 ramp triggers + a fresh fusion.

---

## 6. Open questions for sign-off

1. **Tier 0 go/hold** — start the validation lint + avoid-lists now (recommended; cheap and clearly correct), or hold?
2. **L1 pilot scope** — prove the generate-on-read CLI on **zavi-mac (Swift)** first (output must beat hand-curated `reusable-functions.md`), or build C#/Swift/TS up front? (Recommended: pilot one, per B4.)
3. **Large-project onboarding** — if a >100k-LOC repo is actually on the horizon, name it; it changes which ramp tier L1 starts at and triggers D7's fusion early.

---

## 7. Success criteria

- **Leak (a) closed:** zero in-file grep after a symbol lookup in instrumented tasks.
- **Leak (b) closed:** build/release/verification answered by a typed lookup, not prose re-read.
- **Leak (c) closed:** lint rejects every malformed `source_commit` / `tracks:`; no silent-clean staleness in `doctor.sh`.
- **Speed (T3.2):** measurable drop in failed-dispatch-cycles / review-reject-rounds on tasks where a known trap applies.
- **No regression:** L1 adds zero boot-token cost (generate-on-demand, B2); no committed generated artifacts; no merge conflicts from memory files.

---

## 8. Non-goals

- A runtime MCP/daemon code-graph engine (deferred, D7).
- Vector / BM25 ranked retrieval (deferred, D7).
- Replacing `memory-sync.sh`'s freshness model (it works — D2 extends, not replaces).
- Editing managed-project memory from the CEO session (single-writer holds — B3).
