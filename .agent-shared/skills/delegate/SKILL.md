---
name: delegate
description: Delegate a task to a managed project via headless dispatch. Use when the user asks for work that changes a registered project, e.g. "add PDF export to inkdrop" or "/delegate".
---

# Delegate a task

1. **Route.** Match the task to a project in `registry/INDEX.md`. Read its dossier (`registry/<project>.md`). If the project is unmanaged, offer `/onboard` first. If the work is engineering (code, architecture, build, tests), load the `cto` skill before creating task files — it governs decomposition, the officer fields below, and review gates.
2. **Clarify BEFORE dispatch.** Headless sessions cannot ask questions. If the directive has any open question (scope, approach, acceptance criteria), resolve it with the user now. Never dispatch a guess.
3. **Create the task file** with `bin/task-new.sh <project> "<short title>"` — NEVER hand-pick an id: multiple claudex sessions (spawned user-task sessions + this one) can create tasks concurrently, and the script allocates under a lock, writes the skeleton, and regenerates the INDEX. Then edit the file to fill the sections:

```markdown
---
id: T-NNNN
title: <short title — used in INDEX and dashboard>
status: open
project: <project>
created: <YYYY-MM-DD>
session: none
agent: <role agent from dossier, or omit>
officer: <cto, or omit when no officer governs the task>
parent: <T-NNNN if decomposed from a larger task, or omit>
skills: []            # required skills — no script reads these officer fields: they are CEO
delivery: main        #   bookkeeping and only act if written into the Directive as explicit
isolation: checkout   #   steps (e.g. branch-pr = "branch, push, gh pr create" in the prompt).
                      # delivery: main | branch-pr; isolation: checkout | worktree (worktree not wired yet)
retries: 0
---
# <short title>

## Directive
<the EXACT prompt to send: context, the task, acceptance criteria, and "commit your work with descriptive messages">

## Fix
none

## Verification
<evidence checklist declared BEFORE dispatch: the exact artifacts/behaviors that will count as done>

## Follow-ups
none yet

## Reviews
none yet

## Outcome
pending

## Log
- <ts> created
```

(`## Log` stays last — scripts append there, including per-run `usage:` lines with model/tokens/cost.)

4. **Dispatch** (run in background so you stay responsive; dispatches to different projects may run concurrently):

```bash
bin/dispatch.sh <project> T-NNNN [agent]
```

The script writes ledger events, sets status, and notifies on stalled/blocked/failed. Do not edit `status:` yourself while a dispatch is in flight.

5. **Verify, don't trust.** When status reaches `review`: run the gates — the `verifier` agent against `## Verification`, plus the officer's code/security review via `bin/review.sh <project> --role code-reviewer|security-reviewer T-NNNN` (runs the built-in `/code-review` / `/security-review` skill project-side; `/code-review` always for code, `/security-review` when triggered — see the cto skill). Only ground-truth evidence (git log since dispatch + new `CHANGELOG.agent.md` entries) moves the task to `done`. Record every review pass under `## Reviews` — verdicts and blockers with evidence. If the work needs correction:

   **Review-fix (code/artifact corrections):** use a **fresh session** — avoids re-processing the prior session's full context (~7× cheaper). Write the correction into `## Fix` (replacing any prior value). Update `## Goal` to a concretely-unmet criterion matching the fix (e.g. "blocker X is gone; a new commit exists since `<pre-sha>`"). Bump `retries:`. Record a 1-3 line summary in `## Follow-ups`. Then dispatch fresh:

   ```bash
   bin/dispatch.sh <project> T-NNNN  # fresh session — reads ## Directive + appends ## Fix
   ```

   **Blocked-needs-input (Q-NNNN answer):** the session has context about the exact question it raised — resume through the wrapper:

   ```bash
   bin/dispatch.sh <project> T-NNNN --resume <session> "<answer>"
   ```

   Bump `retries:` each time (max `max_retries_per_task` per policies.md), then mark `failed` and tell the user.
6. **Close out:** when marking `done`, fill `## Outcome` — what landed (commit hashes + one line each), how it was verified, anything cut or deferred, and total cost/tokens/model summed from the `usage:` lines in `## Log`. Then move the file to `ledger/archive/`, regenerate the INDEX with `bin/ledger-index.sh` (never hand-edit it), add a routing note to the dossier if you learned something about routing, and notify the user of the outcome.

If status is `blocked-needs-input`: read the project's `.claude/state/QUESTIONS.md`, get the answer from the user, then resume with it: `bin/dispatch.sh <project> T-NNNN --resume <session> "<answer>"`. The project session checks off its own question — never edit a managed project's files from this session.
