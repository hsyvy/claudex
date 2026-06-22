# AgentMemory adoption — claudex build plan & finalized spec

Status: **Phase 0 (spec locked, pending sign-off)** · Decided 2026-06-15 · Model: **hybrid-layered** (see `DESIGN.md` §4 "Per-project memory v2").

This is the claudex-side adoption plan and the finalized spec the Phase-1 dispatch builds from. The *product* spec (the memory layer itself) lives in the AgentMemory repo (`project-agent-memory-design.md`) and is revised by the Phase-1 dispatch to match this.

## 1. Model (recap)

`.agent-memory/` is the deep, in-repo, **agent-agnostic** project brain. It *is* the native `autoMemoryDirectory` → zero custom loader. The claudex dossier shrinks to a thin pointer into `_index/current.md`. The journal is hook-written truth. `memory-sync` reconciles curation against git. The user's global `~/.claude` profile stays separate; claudex self-hosts its own `.agent-memory/` (the one legit global "project").

Design principle inherited from claudex: **scripts/hooks write what must be true; the model only curates.** This is the fix for AgentMemory's biggest gap (no staleness discipline).

## 2. Finalized `.agent-memory/` design = base spec + 6 fixes

### 2.1 Minimal core (grow-on-demand)

A file exists only when it has real content. Scaffold *only*:

```
.agent-memory/
  manifest.json
  _index/current.md          # eager index (the native loader reads this)
  _index/map.md              # where to look
  _index/task-routing.md     # task-type → files to read first
  codebase/repo-map.md
  codebase/architecture.md
  codebase/conventions.md
  journal/                   # hook-written, gitignored
```

Everything else in the full taxonomy (`module-boundaries`, `reusable-functions`, `extension-points`, `decisions/`, `design/`, `maintenance/`, `artifacts/`, `episodes/`, `work/`) is created on first real content. Non-coding projects swap `codebase/*` per the design doc's mapping table.

### 2.2 Frontmatter schema (every curated Markdown file)

```yaml
---
last_verified: 2026-06-15      # when an agent/human confirmed this matches reality
source_commit: <sha>           # repo HEAD at that verification
tracks: ["src/**", "scripts/"] # globs this file summarizes — drives staleness detection
owner: cto | human | <role>
---
```

`tracks:` is the key addition — it makes staleness **mechanical and precise**: a file is "possibly stale" iff commits touched its `tracks:` globs since `source_commit`.

The flat form above is canonical (what `memory-init.sh` scaffolds), but agents in practice often write a **`metadata:`-nested block variant** (it mirrors the global memory `metadata:` envelope), with `tracks:` as a YAML block list:

```yaml
---
name: ""
metadata:
  last_verified: 2026-06-15
  source_commit: <sha>
  tracks:
    - src/**
    - scripts/
  owner: agent
---
```

`memory-sync.sh` parses **both** shapes — keys are matched indent-tolerantly and `tracks:` accepts an inline JSON array or a block list (`[]` opt-out works in either form). This matters because a parser that only read the flat form silently skipped every block-nested file, reporting a false "0 stale" for a whole project. See the parsing contract at the top of `memory-sync.sh`.

### 2.3 Journal = hook output (not model-written)

The existing §8 project hooks fan out one extra JSONL append to `.agent-memory/journal/YYYY-MM.jsonl`:

```json
{"ts":"2026-06-15T10:30:00Z","event":"commit","session":"<id>","commit":"<sha>","summary":"<subject>"}
{"ts":"...","event":"session_end","session":"<id>","dirty":false,"last_commit":"<sha>"}
```

The model **never** appends to the journal (sessions crash/compact/forget — claudex's central fix). It curates `episodes/` and durable files *from* the journal at end of meaningful work. **Journal subsumes the current `.claude/state/sessions.jsonl`.** `CHANGELOG.agent.md` stays at repo root (human-facing, conventional) — the commit hook fans out to both; not model duplication, one trigger.  *(Open item A.)*

### 2.4 `memory-sync` (the keystone reconciler)

Per-project analog of `/sweep`, runnable standalone in-repo **and** invoked by `/sweep` across all projects. It:

1. For each curated file: `git log <source_commit>..HEAD -- <tracks globs>` — non-empty ⇒ flag **possibly stale**. `tracks` are git pathspecs (path globs, not bare labels); an entry matching no path in history is **warned** (it can never flag stale — a silent false-clean).
2. Flags files referenced by `map.md`/`task-routing.md` that don't exist (broken routing).
3. Reports journal entries since the last `episodes/` curation (**uncurated work**); the `last_curated:` baseline is read ONLY from `_index/current.md`.
4. Emits a markdown drift report; in report mode it **never edits** curated files (model/human acts on it). The one writer is `--bump-to-head [<file>...]`, which re-stamps `source_commit`→HEAD + `last_verified`→today across all tracked curated files (or the named ones) in one shot, so a curation round can't half-miss one and leave a residual stale flag.

### 2.5 Single-writer / concurrency

The in-repo session is the **sole curator** of the Markdown during its run; the per-project dispatch lock (`DESIGN.md` §168) already guarantees one harness dispatch at a time. Journal appends are hook-atomic. Same residual as today's `memory/`: a human running `claude` concurrently with a dispatch isn't lock-covered — acceptable, unchanged.

### 2.6 Boundary / identity (by git remote, not path)

- **Monorepo** (many logical projects, one repo): single root `.agent-memory/`, segmented by `map.md`; `project/` sub-areas per logical unit. *(Open item B — vs per-subdir memory.)*
- **Multi-repo product:** one `.agent-memory/` per repo; cross-repo reads via the read-only `additionalDirectories` mechanism `/connect` already generates.
- **Worktrees** (`isolation: worktree`): curated files are committed → branch with the worktree, merge back via PR like code. `journal/`, `episodes/`, `artifacts/runs/` are gitignored → no per-worktree divergence; if ever committed, `merge=union` (reuse the §269 CHANGELOG treatment).

### 2.7 Secrets guard

Default `.gitignore`: `journal/`, `episodes/`, `artifacts/runs/`. Plus a lightweight PreToolUse guard hook (precedent: `guard-changelog.sh`) that rejects commits of `.agent-memory/` files matching obvious secret patterns. Manifest `store_secrets:false` is declared intent. *(P2 — not blocking the pilot.)*

## 3. Reference kit (lives in the AgentMemory repo — installable, claudex-agnostic)

- `bin/memory-init.sh` — idempotent scaffolder: writes §2.1 minimal core + `manifest.json` into a target repo, sets `autoMemoryDirectory`.
- `bin/memory-sync.sh` — the §2.4 reconciler.
- `hooks/` — journal-append hook templates (commit + session-end).
- `templates/` — curated-file templates carrying §2.2 frontmatter (feature-design, ADR, repo-map, …).
- Revised `project-agent-memory-design.md` — folds in §2 + "rides on native auto-memory" + layered roles.
- Its own `.agent-memory/` — the **dogfood** instance (first real user of the kit).

## 4. claudex consumption (Phase 3 — claudex-self)

- `install-kit.sh` invokes a pinned/vendored copy of `memory-init`.
- `/onboard` + `/new-project` scaffold `.agent-memory/` instead of bare `memory/`.
- `/sweep` runs `memory-sync` per project; flags drift + dossier-pointer staleness.
- `doctor.sh` points `autoMemoryDirectory` at `.agent-memory/`.

## 5. Build phases & verification

- **P1 — reference kit (dispatch → AgentMemory).** Build §3; dogfood on AgentMemory's own repo. Verify: `memory-init` runs clean and idempotent on a scratch repo; `memory-sync` correctly flags a planted stale file; hooks append valid journal JSONL on a test commit. Gates: `verifier` + `code-reviewer`.
- **P2 — pilot one project (dispatch).** Seed `.agent-memory/` from the target's dossier routing notes + a scout; shrink that dossier to a pointer; run one real task through it; measure success criteria (token drop, no re-discovery). *(Open item C — pilot target.)*
- **P3 — generalize (claudex-self).** §4 + template across registry + claudex self-hosts.

## 6. Open items to confirm before/with the Phase-1 dispatch

- **A. Journal consolidation** — journal subsumes `sessions.jsonl`; `CHANGELOG.agent.md` stays at root with the commit hook fanning out to both. (Recommended.)
- **B. Monorepo shape** — single root `.agent-memory/` segmented by `map.md`. (Recommended default; revisit if a real monorepo appears.)
- **C. Pilot target** — reflect-arrow-out (richest, most migration-ready routing notes) vs zavi-mac (actively churning, 4 live tasks — benefits most). Decide at P2.
