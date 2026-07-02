---
name: board-meeting
description: Generate a project's OWN improvement backlog — read-only, evidence-grounded. For each in-scope project, scout durable evidence (recurring-failures, changelog gaps, skipped tests, TODOs, dossier goals, prior runs) and write 1–5 candidate improvement proposals to inbox/ as inert `status: proposed` items. Use for "/board-meeting", "/board-meeting <project>", "what should <project> work on next", or a periodic self-backlog pass. Proposals NEVER auto-execute — a human promotes them via /inbox.
---

# /board-meeting — self-backlog generator

The half of the loop that originates work. Every `T-NNNN` today traces back to a human; this skill lets a project propose its *own* next improvements from evidence the harness already paid to collect. It is **read-only deliberation that writes proposals** — it never edits a project, runs its tooling, or dispatches. A proposal becomes real work only when a human promotes it via `/inbox`.

## 0. Mode gate (read first)

Read `intake_mode`-adjacent proactivity from `policies.md`:

- `mode: off` → **exit immediately**. Say board-meeting is disabled and stop.
- `mode: suggest` or `mode: auto` → proceed. **In both modes board-meeting only WRITES proposals** — it never dispatches. The hard rule (policies.md) holds: self-generated proposals require explicit human approval regardless of mode. `auto` does **not** make a proposal execute; only a human promoting it does.

## 1. Scope

- `/board-meeting <project>` → that one project (must be a registry/INDEX.md row).
- `/board-meeting` with no argument → the `focus:` list in `policies.md` if non-empty; else **ask** the user which project(s) — do not silently sweep all 13 (cost). One project per run is the cheap default.
- Only `active` projects with a resolvable local path (`paths.local.json`) — skip `ABSENT`/`spec` projects (nothing to scout) and report them as skipped.

## 2. Gather evidence — read-only, via the `scout` subagent

Never read project files in this CEO context (rule 1: cross-project reading goes through `scout`). Spawn one `scout` per in-scope project with the project path and this brief: collect **durable, already-recorded** signals only — do not run tests, builds, or any tooling. Have it return, each with a precise citation (`file:line`, a commit, a count):

- `.agent-memory/maintenance/recurring-failures.md` — defect classes, esp. any with ≥2 occurrences (highest-value seeds).
- The dossier (`registry/<project>.md`) — stated goals / roadmap / routing notes not yet acted on.
- `CHANGELOG.agent.md` — recent direction + conspicuous gaps (a feature shipped without tests/docs).
- Source `TODO`/`FIXME`/`HACK` and **skipped/ignored tests** (`@Ignore`, `xit`, `skip`, `[Ignore]`) — grep, cite `file:line`.
- The last N `ledger/runs/` records and `## Reviews` on recently-closed tasks for this project — repeated review FAILs, high retry counts, deferred minors.
- **Mined archive lessons (CEO-side, not the scout — the archive is claudex's own ledger):** run `bin/outcome-miner.sh <project>` and read its report. It surfaces lesson-bearing lines (DEFECT CLASS notes, review FAILs, deferred/residual items, process lessons) from archived task `## Outcome`/`## Reviews`/`## Follow-ups` sections — knowledge the harness already paid for that often never reached the project's `recurring-failures.md`. A mined lesson with no matching entry in the project's recurring-failures file is itself a first-class proposal seed ("flush this defect class into memory + add the mechanical check").
- **The quality scorecard** `registry/<project>.quality.json` (regenerate first: `bin/quality-score.sh <project>`) — the aggregated trend the per-task verdicts otherwise lose. A **low `review_pass_rate`**, a **high `resume_ratio`** (>1 = more corrections than first-tries), or a rising **`blockers_total`** is a first-class proposal seed: "review pass-rate is 31% over 16 reviews with 17 blockers — investigate the dominant defect class." Compare against `registry/<project>.quality-history.jsonl` for direction (improving vs drifting). This is the anti-drift signal — a *falling* trend is itself the evidence. **Cost efficiency counts too:** `cost_per_done_usd` far above the portfolio norm, or spend with `tasks_done: 0`, seeds a "find and fix the bleed" proposal (oversized dispatches, resume-instead-of-fresh, review churn).
- Dependency drift only if recorded (a committed lockfile note / changelog mention) — do not run package managers.
- **The north star + portfolio snapshot.** Read the dossier's `north_star:` frontmatter (the OUTCOME the project exists to move — revenue, a shipped build, a real user) and `registry/portfolio.json` (regenerate first: `bin/portfolio-snapshot.sh`). Judge every candidate against it: **evidence of process health that doesn't move the north star ranks below anything that does.** Spend-vs-progress is itself first-class evidence: a project with high `spend_30d_usd`, stagnant north star, and low pass-rate seeds a proposal to *fix the bleed or pause the project* — and a project whose north star is DONE seeds a "declare it, set the next one" proposal, not more busywork (the termination/value-floor rule from factory §3).

If a candidate would need a test run / build to confirm, that confirmation becomes part of the *proposed task*, not work you do now.

## 3. Synthesize candidates — evidence-gated, deduped, capped

From the scout's evidence, draft **1–5** candidate improvements per project. Hard filters:

- **Evidence-gated (anti-slop).** Every candidate MUST cite a concrete, specific signal (a named skipped test, a ≥2× recurring-failure class, a `TODO` at `file:line`, a repeated review FAIL, an explicit dossier goal). Drop any candidate you can only justify generically ("add more tests", "improve error handling") — un-grounded proposals are the failure mode that buries the real ones. This is the cmo unsourced-claim discipline applied to backlog.
- **Deduped.** Read existing `inbox/*.md` (including `status: proposed`) and `ledger/INDEX.md` first; do not re-propose anything already open or already proposed.
- **Capped at 5.** If evidence supports more, keep the 5 highest-leverage and say so.
- **Classify blast-radius** using the cto §6 / fusion §1 taxonomy — this is what a future autonomy dial reads: `docs | tests | lint | dead-code | dep-patch` (low) vs `auth | secrets | schema | migration | unsafe-io | release` (high, never auto-eligible). Most board-meeting proposals should be low-blast-radius hygiene; a high-blast-radius proposal is allowed but flag it.

## 4. Write proposals to inbox/ (inert)

For each surviving candidate, write one inbox item via the single sanctioned writer:

```
printf '%s' "$BODY" | bin/inbox.sh --source board-meeting --project <name> --status proposed
```

`--status proposed` is load-bearing: `capture.sh` only auto-spawns `status: new`, so a proposal sits inert until a human promotes it. The body format (first line becomes the title/slug):

```
<imperative title — what to do>

**Evidence:** <precise citation — file:line / commit / recurring-failure class / review FAIL>
**Why:** <the leverage — what gets better, for whom>
**Blast-radius:** <docs|tests|lint|dead-code|dep-patch|… or a flagged high-risk class>
**Proposed action:** <what a /user-task or dispatched task would actually do>
```

## 5. Record the run + report

- Log one event per project so the next run and `/sweep` know when board-meeting last ran:
  `bin/append.sh ledger/events.jsonl '{"ts":"<UTC now>","event":"board_meeting","project":"<name>","proposals":<n>}'`
- In `mode: suggest`, notify once: `bin/notify.sh "claudex" "board-meeting: <n> proposal(s) for <project> — /inbox to review"`.
- Report to the user: a compact table (title · blast-radius · evidence) of what you proposed and what you dropped for lack of evidence. Make clear nothing was dispatched.

## 6. Promotion is a separate, human-gated step

Proposals are surfaced by `/inbox` (they appear with `status: proposed`). A human — or the CEO with the user — promotes a good one by routing it exactly as `/delegate` prescribes (officer-shaped, into a `T-NNNN`), or discards it (`status: dismissed` → `processed/`). Board-meeting never promotes its own proposals; that boundary is the guardrail against a self-improving loop becoming self-executing.

## Hard rules

- Read-only: never edit a project, run its tooling, or call `bin/dispatch.sh`.
- No evidence → no proposal. Cap 5 per project.
- Proposals are `status: proposed`, never `new` — inert until human-promoted.
- `mode: off` → no-op.
