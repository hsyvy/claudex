---
name: sweep
description: Reconcile the global ledger and registry from project ground truth (session logs, changelogs, git history) — never from session claims. Use for "what's the status of everything", "/sweep", or when starting a CEO session after time away.
---

# Sweep — reconcile global state from ground truth

1. For every non-`done` task in `ledger/tasks/` (`open`, `dispatched`, `review`, `blocked-needs-input`, `stalled`, `failed`):
   - **Skip any `dispatched` task whose `.locks/dispatch-<project>.lock` exists** — that dispatch is still in flight and `dispatch.sh` owns its status.
   - In the target repo (path from `paths.local.json`), check `git log` since the task's dispatch time and the entries in `CHANGELOG.agent.md`.
   - Evidence the directive landed → before moving to `done`, check `officer:` in the frontmatter: officer tasks must pass their gates first (load that officer's skill — e.g. cto: `verifier` against `## Verification`, plus the required reviewers — and record verdicts under `## Reviews`). Then fill `## Outcome` (commits, verification evidence, totals from the `usage:` log lines).
   - **Auto-close lane (exit gate):** for each `review` task with gates recorded, run `bin/auto-close-check.sh <task>`. **PASS** → make sure `## Outcome` is filled, then re-run with `--apply` (guarded review→done transition + archive + INDEX regen — no per-task user approval needed; policies.md "Auto-close"). **GATE** → leave it `review` and put the gate reason in the report verbatim: it names the exact human action pending (merge PR #N, on-device smoke test, open decision). Never close over a GATE by hand without the user.
   - `review` with no evidence → it did NOT land; mark `failed`, or retry via `bin/dispatch.sh <project> <task> --resume <session> "<correction>"` (bump `retries:`, max `max_retries_per_task` per policies.md).
   - `stalled`/`blocked-needs-input` → surface to the user with the exact question or last state.
   - `open` → report it as queued (especially tasks for ABSENT projects).
2. **Catch direct work** (sessions run inside projects, bypassing the harness): read each managed project's `.claude/state/sessions.jsonl` since the last `sweep_completed` event in `ledger/events.jsonl` (all sessions if none). For sessions you don't recognize, check what they committed (changelog/git) and update the project's dossier Routing notes if the project materially changed.
3. **Roster + memory check (per managed project):**
   - Re-scan `.claude/agents/` and `.claude/skills/`; diff against the dossier rosters; update and flag vague agent descriptions that would route badly.
   - If the project has an in-repo `.agent-memory/`, **spawn the `memory-keeper` agent** (give it the project path + dossier path): it runs `memory-sync` (stale / broken-routing / uncurated) AND judges semantic freshness AND surfaces un-flushed dossier lessons, returning FRESH | STALE + a concrete update spec.
   - **Write-back:** the CEO can't write in-repo `.agent-memory/` (single-writer). On STALE — broken routing, real semantic gaps, or un-flushed dossier lessons — queue a small **flush dispatch** that applies the keeper's update spec into `.agent-memory/` (and bumps `last_verified`/`source_commit`).
4. **Stale user tasks:** inbox items with `status: spawned` or `active` belong to spawned sessions — leave them alone if recent. If one has had no progress for >24h (no owner edits, no related ledger activity), its session likely died: set it back to `parked` with a note, notify the user, and report it. **Recompute UserTask rollups:** for each non-terminal `U-NNNN` in `ledger/usertasks/`, run `bin/claudex usertask status <U>` (re-derives from children) — a `U` whose children are all `done` while its item is still open is a close-out you missed.
5. Regenerate `ledger/INDEX.md` via `bin/ledger-index.sh` (done tasks move their files to `ledger/archive/` first; never hand-edit the INDEX). Then run **`bin/claudex validate`** — fail-loud lint of task frontmatter, INDEX-vs-truth drift, `events.jsonl`, and `Q-NNNN`/`U-NNNN` link integrity. Fix or report any FAIL (it has already caught real ledger corruption).
   - **Regenerate quality scorecards:** run **`bin/quality-score.sh`** (all projects) — derives `registry/<project>.quality.json` (+ append-if-changed trend in `.quality-history.jsonl`) from the event log. In the report (step 8), surface any project whose `review_pass_rate` < 0.7, `resume_ratio` > 1, or `blockers_total` is rising vs its history — these are drift signals and good `/board-meeting` seeds.
6. **Context caps check:** flag for consolidation if `CLAUDE.md` > 120 lines, `registry/INDEX.md` has more than one line per project, or `ledger/INDEX.md` lists anything `done`.
7. Record the sweep so the next one knows where to start: `bin/append.sh ledger/events.jsonl '{"ts":"<UTC now>","event":"sweep_completed"}'`.
8. Report: a short table of what changed, what's blocked on the user, and anything that smells off.
