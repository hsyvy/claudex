---
name: autopilot
description: Execute auto-eligible /board-meeting proposals in-session, under the autonomy dial — gated by blast-radius + spend + quality floor, on a revertable anchor with a test canary that auto-reverts on failure. Use for "/autopilot", "run the autonomy lane", or after /board-meeting when autonomy is on. Inert unless policies.md autonomy: on. Honors "never dispatch to claudex": the CEO (the legitimate single-writer) does the edit IN-SESSION — never a headless self-dispatch.
---

# /autopilot — the in-session autonomy lane (roadmap #3b)

The executor for the autonomy dial. It turns an auto-eligible proposal into a landed, canary-verified change **without a per-item human approval** — while keeping every guardrail: only low-blast-radius classes, under a spend ceiling, above a quality floor, on a revertable anchor, auto-reverted if the test canary goes red. The CEO session (this session) performs the edit itself, so the single-writer rule is never violated ("never dispatch to claudex").

**This skill is INERT unless `policies.md` has `autonomy: on`.** Shipped `off`. With it off, every proposal stays a normal human-gated `proposed` inbox item — `/autopilot` reports "disabled" and exits.

## 0. Precheck

- Read `policies.md`. If `autonomy` ≠ `on` → report "autonomy: off — nothing auto-executes; /inbox to promote proposals manually" and **stop**.
- Confirm a clean working tree (`git status --porcelain` empty). A dirty tree means the anchor/revert isn't trustworthy → stop and tell the user.

## 1. Select candidates

List `inbox/*.md` with `source: board-meeting` and `status: proposed` whose `project` is in `autonomy_pilot`. Oldest first. For each, the gate decides — never pre-filter by eyeball.

## 2. Gate each (the composite decision — read-only)

Run **`bin/autonomy-gate.sh <proposal-file>`**. It chains all six conditions (master switch, source/status, pilot membership, blast-radius auto-eligible, under spend ceiling, above quality floor) and prints `PASS` or `GATE: <reason>`.

- **GATE** → leave the item `proposed` (untouched); record the reason for the report. This is the safe default and will be the common case.
- **PASS** → proceed to execute (§3). Process **one PASS at a time**, fully (execute → canary → land/revert), before the next — never batch edits across proposals (keeps each anchor/revert clean and the single-writer guarantee intact).

## 3. Execute one proposal (in-session, on a revertable anchor)

1. **Anchor:** `ANCHOR=$(git rev-parse HEAD)` — record it in the report. This is the revert point (same pattern as `dispatch.sh`'s `PRE_SHA`).
2. **Do the work yourself, in-session**, scoped *strictly* to the proposal's `**Proposed action:**`. You are the CEO — the legitimate writer of claudex. Touch only what the proposal describes; if doing it well turns out to require a one-way-door change (auth/secrets/schema/migration/release) or anything beyond the declared low blast radius, **abort this proposal**, revert any partial edit (`git checkout -- .`), and re-file it as human-gated (`status: proposed` stays) with a note "exceeded declared blast-radius on execution". The gate trusts the declared class; you enforce it in practice.
3. **Canary:** run **`bin/autonomy-canary.sh`** (all committed `test/*.sh`).
   - **green** → commit on the current branch: `git add -A && git commit` with a message `auto(<project>): <proposal title>` + a trailer `Autonomy: board-meeting proposal, canary green`. The change has landed.
   - **red** → **auto-revert**: `git reset --hard "$ANCHOR"` (and `git clean -fd` only if the edit added files). The change is gone; nothing partially-applied survives.
4. **Record** (single line, script-written):
   `bin/append.sh ledger/events.jsonl '{"ts":"<UTC now>","event":"autonomy_run","project":"<p>","proposal":"<filename>","outcome":"landed|reverted","canary":"green|red","anchor":"<sha>"}'`
5. **Resolve the inbox item:** on **landed** → `status: executed`, add `commit: <sha>`, `git mv` to `inbox/processed/`. On **reverted** → keep it in `inbox/` as `status: proposed` with a `## Autonomy` note ("auto-run reverted: canary red on <suite>") so a human can pick it up; it will not be retried automatically until the underlying cause changes.

## 4. Report

A compact table: proposal · gate verdict · (if executed) landed/reverted · anchor · canary. State plainly how many landed, how many reverted, how many gated — and that nothing touched a one-way door. If anything reverted, surface the red suite so the user can investigate.

## Hard rules

- `autonomy: off` (default) → no-op. The switch is the master control.
- One PASS proposal at a time, fully resolved, before the next.
- Never widen scope past the declared low blast radius mid-execution — abort + re-file instead.
- Never auto-act on a project not in `autonomy_pilot`, even if a proposal slips through.
- The CEO does the edit in-session — never `bin/dispatch.sh` into claudex (single-writer).
- A red canary always reverts to the anchor; a dirty starting tree always aborts.
