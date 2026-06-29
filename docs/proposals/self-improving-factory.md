# Feature Spec — Self-Improving Project Factory

Status: **Proposed (roadmap; decisions ranked, pending sign-off)** · Drafted 2026-06-29 · Supersedes nothing; operationalizes the unbuilt `/board-meeting` (DESIGN.md §9) and `/connect` (DESIGN.md §7) primitives.
Decision basis: `/fusion` run `ledger/runs/fusion-strategy-20260629T093544Z-34680.md` (Claude `Plan` leg, repo-grounded · Codex `gpt-5.5` leg, clean-room · `fusion-judge` verdict, repo-verified).

---

## 0. North star

Every project created/managed in claudex should be **awesome** *and* **self-improving** — agents (Claude + Codex) continuously improve each project *and* claudex itself, with minimal human babysitting.

## 1. The core finding

claudex today is a best-in-class **execution-and-verification machine for *human-originated* tasks**: ground-truth `/sweep`, single-writer locked `bin/` scripts, fresh-session review gates (`/code-review` + `/security-review` + `codex-review`), and cross-model `fusion`. That backbone is real and unusually disciplined.

The north star needs the half that does not exist yet:

1. **A loop that originates work itself** — every `T-NNNN` today traces back to a human (inbox → `/user-task` → ledger).
2. **A signal that proves quality is *rising*** — review verdicts currently evaporate into `ledger/archive/`; nothing aggregates them, so compounding-vs-drift is invisible.
3. **A middle gear between "babysit everything" and "auto + bypassPermissions + pray"** — `policies.md` is binary; there is no graduated, blast-radius-tiered, budget-capped autonomy.

> **Sharpest point (judge-verified):** the design already committed to this and never shipped it. `/board-meeting` (DESIGN.md §9) and `/connect` (DESIGN.md §7 → `gen-access.sh`) exist only as prose — there is **no skill and no script** under `.claude/skills/` or `bin/`. Requirement (a) is not a new idea to invent; it is a promise to keep.

### Ground-truth verified during the fusion (repo-checked)

- `/board-meeting`, `/connect` — prose-only; no skill, no `gen-access.sh`/`connect.sh`.
- `dispatch.sh` records pre-dispatch HEAD (`PRE_SHA`, ~line 194) — framed for codex-review anchoring, **reusable for rollback**.
- `driver: claude|codex` per-task dispatch is real and supported (`dispatch.sh`).
- `events.jsonl` exists and records per-run cost; `runs/` holds usage/cost records.
- "No budgets" is an **explicit** DESIGN decision (§Decisions 4); a `check-budgets.sh` was specced then cut. Re-adding is net-new and now load-bearing for unattended operation.
- `recurring-failures.md` exists, is hand-curated; `claudex validate` is a real self-check.

---

## 2. Ranked build sequence

Each item is the **winning** version per decision (fusion synthesis: winner-per-decision, never blend). `S/M/L` = rough build cost.

### #1 — `/board-meeting`: evidence-grounded backlog generator (the missing loop) · **M**
*Source: Claude leg (Codex's parallel `scout`/`proposals/` tree duplicated this greenfield; Claude's is lower-surface).*

Per project, **read-only**, reads `recurring-failures.md` + dossier + `CHANGELOG.agent.md` + failing/skipped tests + open `TODO/FIXME` + the last N `ledger/runs/` records, and emits 1–5 candidate tasks **to `inbox/` as `source: board-meeting`** items.

- **Why it wins over a parallel `proposals/` tree:** reuses the *existing* intake pipeline where `policies.md`'s "self-generated proposals NEVER auto-execute" is already enforced — zero new trust surface. A proposal becomes a normal `/user-task` only when a human (or, later, #3's dial) promotes it.
- **Anti-slop guardrail:** every proposal must cite **concrete evidence** (a named failing test, a ≥2× recurring-failure class, a measured regression) or be rejected — the same discipline cmo applies to unsourced claims.
- **Highest leverage on the list.** Without it, claudex is forever human-pull.

### #2 — Per-project quality signal: scorecard + contract (proves compounding, not drift) · **S–M + M**
*Source: Claude's scorecard + Codex's contract — adjudicated as two distinct artifacts, build both.*

> **Status: scorecard BUILT (2026-06-29) · contract DEFERRED.** `bin/quality-score.sh` derives per-project metrics (review pass-rate, blocker/minor totals, resume-ratio, spend, throughput) from `ledger/events.jsonl` into gitignored `registry/<project>.quality.{json,-history.jsonl}` — honest raw metrics, no composite score (avoids fake precision), gaming-resistant (only the script writes; events are script-written). Wired into `/board-meeting` (a falling trend seeds a proposal) and `/sweep` step 5 (regenerate + surface drift). First run already flags viki (31% pass, 17 blockers, 2.1× resume) and zavi-mac (50%). The **contract** (declarative floor) is deferred — it overlaps #3's blast-radius gate and is best built alongside it.

- **Scorecard** (`registry/<project>.quality.json`, **script-written, append-only**): a locked `bin/` sibling to `append.sh` derives review pass-rate, mean retries/task, `codex-review` FAIL count, recurring-failure count, and test trend from data `events.jsonl` **already holds**. A *drop* auto-becomes a `/board-meeting` item. Fits "scripts write truth, the model curates."
- **Contract** (the declarative floor: required tests / lint / typecheck / security commands, changelog rules, release + rollback criteria): defines what "done" *demands*; the scorecard *proves* you're above it.
- **Anti-gaming:** track *inputs* (retries, codex FAILs, reopened tasks) alongside outputs; the worker never writes its own score — only scripts do.

### #3 — Graduated autonomy dial: blast-radius tiers + spend ceiling + auto-rollback (the middle gear + guardrail (d)) · **M**
*Source: Claude leg, deepest-supported.*

> **Status: #3 COMPLETE (2026-06-29), shipped with `autonomy: off`.**
> **#3a rails:** `policies.md` autonomy schema (master switch + `autonomy_pilot` + spend-ceiling + `autonomy_quality_floor`); `bin/blast-radius.sh` (auto-eligible vs human-gated; `never_auto` one-way-door list HARDCODED so a policies typo can't bless auth/secrets/schema/release; default-deny; `test/blast-radius.sh` 15/15); `bin/spend-check.sh` (rolling spend vs ceiling).
> **#3b executor (in-session CEO lane — chosen to honor "never dispatch to claudex"):** `bin/autonomy-gate.sh` chains all six conditions into one PASS/GATE verdict; `bin/autonomy-canary.sh` runs the committed `test/*.sh` suites as the post-edit canary; `.claude/skills/autopilot/SKILL.md` drives the lane — the CEO (legitimate single-writer) executes an auto-eligible proposal IN-SESSION on the `PRE_SHA` anchor, runs the canary, keeps on green / `git reset --hard` to the anchor on red, records an `autonomy_run` event. Inert unless `autonomy: on`. Verified: gate PASSes a clean docs proposal, GATEs a 0.3-pass-rate project on the quality floor, GATEs everything when the switch is off; canary 7/7 green. **Flip `autonomy: on` to enable; pilot is `claudex` only.**

Extend `policies.md` past `off | suggest | auto` into a **risk-tiered auto**. A proposal auto-promotes only if **all** hold:

- **(a) low blast radius** — docs / tests / lint / dead-code / dependency-patch. Reuse the *exact* cto §6 / fusion §1 escalation taxonomy: **auth / secrets / schema / migration / unsafe-IO / release = NEVER auto.** Default-deny unknown blast radius.
- **(b) under a per-project rolling spend ceiling** — re-add the budget DESIGN deliberately cut; `runs/` already captures per-dispatch cost, so enforcement data exists.
- **(c) above the #2 scorecard floor** — never let a regressing project self-edit.

**Auto-rollback** rides the `PRE_SHA` anchor `dispatch.sh` already records: autonomous edits land on a branch, fast-forward to main only after gates pass; a post-merge canary failure (**deterministic only** — build break / previously-green test now red) triggers an automatic `git revert` to the anchor + `notify`. Flakes route to a human, never auto-revert. **Reversibility is the precondition that lets the dial go up** — a bad autonomous edit costs minutes, not a corrupted repo.

### #4 — Codex as an offensive diversity engine, not just a reviewer (raises the ceiling — (c)) · **S–M**
*Source: Claude's offensive framing beats Codex's own defensive-critic framing.*

Today Codex only ranges over a single diff defensively. Three ceiling-raising uses, all on plumbing **already built** (`codex-consult.sh`, per-task `driver:`, `fusion-judge`):

1. **Codex-generated backlog** feeding #1 — decorrelated ideas Claude's training won't surface.
2. **Competing implementations** on hard / one-way-door tasks — dispatch the same directive to `driver: claude` *and* `driver: codex`, then `fusion-judge` picks the winner by **ground-truth tests/benchmarks**, not vibes.
3. **Cross-family regression hunt** — periodically point Codex read-only at a repo to seed backlog with latent bugs/dead-code.

Gate to hard/irreversible tasks only (fusion §1's own cost gate); never routine work.

### #5 — `recurring-failures` → mechanical check enforcer (strongest anti-drift — (b)) · **M, incremental**
*Source: Claude leg, unique.*

Every **≥2-occurrence high-severity** defect class becomes a test / lint / `validate` rule so it **structurally cannot reland**. Over many autonomous edits, the set of things that *can* regress shrinks monotonically. claudex already does this for itself (`claudex validate`); generalize the pattern to projects. Depends on #2 to prioritize which classes merit a check.

### #6 — Cross-project prioritizer + `/connect` memory grants (portfolio leverage at 13-project scale) · **M each**
*Source: Codex's cross-project prioritizer + Claude's `/connect` — together they answer the "~13 projects" scale.*

- **Prioritizer:** #2 scores quality *within* a project; the portfolio needs a **ranked queue across all projects** (impact × confidence ÷ effort × risk × strategic-fit).
- **`/connect`:** build the unbuilt DESIGN §7 read-only `.agent-memory/` grant so e.g. `pahar-marketing` can *see* its product repo's roadmap memory → far better autonomous backlog. One-directional, explicit, recorded; grant curated `.agent-memory/` only, never raw repo/secrets.

---

## 3. What BOTH panels missed — promote to first-class requirements

The judge's most valuable output. These are how "self-improving" avoids becoming "self-deluding"; fold them into the builds above rather than treating as optional polish.

| Gap | Why it matters | Where it lands |
|---|---|---|
| **Meta-evaluation: is the loop net-positive?** | Neither panel measures whether autonomous edits *improved* vs a human baseline. Track human-reversal rate + auto-revert rate + did-scorecard-rise per autonomous merge. Without it, "self-improving" is asserted, not demonstrated — the exact failure (b) warns of. | Fold into **#2** |
| **Termination / value floor** | A scout always finds *something*; nothing says when a project is "done improving." Add a floor below which you don't spend, or the loop becomes infinite low-value busywork. | **#3** dial + **#6** prioritizer |
| **Non-code projects** | ~5 of 13 (pahar-marketing, inboundos, clipforge) — "tests pass + changelog" is meaningless. Both panels are CI-shaped. Needs a per-project-*type* rubric; the cmo brand-consistency / claim-safety gate is the marketing analog of CI. **Partly a user-taste call** (what does "awesome" mean for a content project?). | **#2** contract, per type |
| **Cost-per-accepted-improvement** | Both added spend *ceilings*; neither added spend *efficiency*. The memory note `fresh-dispatch-cheaper-than-bloated-resume` shows this dimension already matters to the user. | Add to **#2** scorecard |
| **Concurrency at portfolio scale** | Multiple autonomous scout+exec sessions across 13 projects stress the single-writer locks (CLAUDE.md rule 6) and global ledger ordering. Must be handled before the dial goes past one project. | **#3** prerequisite |

---

## 4. Recommended sequencing

Build **#1 → #2 → #3** as the spine: a **backlog loop** feeding a **quality signal** that gates a **reversible, blast-radius-tiered, budget-capped autonomy dial**. That trio alone converts claudex from human-pull to self-improving *with bounded downside*. #4–#6 raise the ceiling once the floor is safe.

**Pilot on claudex itself.** Ship #1 first against claudex as the pilot managed project: lowest stakes, you feel every rough edge, and it is the one repo interactive sessions are allowed to edit directly. (Codex leg independently reached the same conclusion — its #10 was "treat claudex as a managed self-improving project.")

**One-sentence version:** the **backlog loop** (#1) feeds a **quality signal** (#2) that gates a **reversible, blast-radius-tiered, budget-capped autonomy dial** (#3–#4), with **Codex generating diversity, not just catching errors** (#4), and every found defect becoming a **mechanical check** (#5) — so the floor only ever rises.

---

## 5. Open decisions for sign-off

1. **Non-code "awesome" definition** — user-taste: what does "self-improving" mean for content/marketing projects? (gates the #2 per-type contract).
2. **First build to green-light** — recommend #1 (`/board-meeting`) on the claudex pilot.
3. **Budget re-introduction** — DESIGN §Decisions 4 explicitly cut budgets; #3 reverses that. Confirm the reversal and the default per-project ceiling.
