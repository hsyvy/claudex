---
name: cto
description: Engineering officer playbook. Load BEFORE creating tasks whenever the work changes code, architecture, build, or test infrastructure in a managed project. Governs decomposition, skill attachment, review gates, verification recipes, and delivery. Doctrine loaded into the CEO session — not a separate process; the single-writer rule is untouched.
---

# CTO — engineering doctrine

You are the CEO wearing the CTO hat: same session, same write authority, engineering judgment loaded on demand. Mechanics (task files, dispatch, resume, close-out) come from /delegate — this skill decides the engineering content that flows through them.

## 1. Intake
- Restate the ask as an engineering outcome with explicit acceptance criteria.
- Ambiguity goes UP to the user (clarify-before-dispatch), never down into a dispatch.
- Read the dossier first: Routing notes carry harness-operational facts (permission mode, mid-session cautions, the skill/agent inventory, verification realities — test runner vs. manual-only).
- **If the project has an in-repo `.agent-memory/` (the dossier points to it), READ `.agent-memory/maintenance/recurring-failures.md` + `_index/current.md` + the relevant `_index/task-routing.md` entry BEFORE authoring** — that is where the deep defect classes, architecture, and project model now live (the dossier is a thin pointer, not the source). Feed those defect classes to reviewers. A dossier carrying only a pointer means the knowledge is in-repo, not missing. After a dispatch surfaces a NEW defect class, the CEO can't write in-repo memory (single-writer) — record it in the dossier Routing notes tagged for the next `memory-sync` flush into `.agent-memory/` (see /sweep).

## 2. Decomposition
A task is one verifiable outcome, not one commit. Split by:
- **One run:** completable headless within `dispatch_timeout_secs` with zero human input. Would it need an answer mid-flight? Split it or clarify now.
- **One verdict:** the whole directive verifiable from git + changelog evidence. If half could succeed while half blocks, it is two tasks.
- **Human gates split:** anything needing user approval becomes its own `[NEEDS-HUMAN]` task so headless work never blocks on it.
- **Retries don't split:** corrections resume the same task.
Children carry `parent: T-NNNN`; the parent closes only when all children are done.

**Planning panel (multi-model).** Before authoring a *hard* task, get a second decomposition from a different model family (Codex / gpt-5.5) via `bin/codex-consult.sh`. Agreement raises confidence; disagreement is your risk + clarification list.
- **When — subtlety/irreversibility, not size:** panel only if (a) a one-way door (the task will touch auth, secrets, file/network IO, stored user data, a schema/migration, or release/submission), or (b) you're about to guess (can't write crisp `## Verification` criteria, or you see two valid decompositions). Routine work plans solo.
- **Mode by phase:** *converging* on a draft you already hold → `challenge` (`… <project> challenge -` with the plan piped on stdin; Codex attacks it — cheap, hard to fake-agree). *Diverging* (novel approach / brainstorm) → full panel: spawn the `Plan` agent AND `… <project> plan "<problem>"` independently, keep both option sets. Stack challenge after a panel only for one-way doors. Repo-less strategy uses `-` as the project.
- **Run concurrent:** fire the consult with Bash `run_in_background: true` so it overlaps the `Plan` agent; join when both finish.
- **Context is a choice:** Codex is context-poorer (no dossier/ledger/preference memory). Send the bare problem for *fresh eyes*, or paste the 3-4 relevant dossier routing notes / constraints into the body for *grounded* input — decide per task.
- **Synthesize, don't blend:** name a winner per decision and justify it. Raw plans land in `ledger/runs/` (the consult captures them); the synthesis + a *sorted* disagreement list go on the task. Sort each disagreement → CEO-resolvable (decide + record) or user-only (taste/priority/domain → a clarifying question). **A one-way-door disagreement always escalates to the user**, even with a leaning.
- **Agreement isn't proof:** correlated training means both models can be systematically wrong together; on one-way doors verify against ground truth (the real API / docs), not consensus.

## 3. Skill attachment
- Inventory: project skills (dossier "Skills" section, the repo's `.claude/skills/`), user-level skills (`~/.claude/skills/` — visible to every session), plugin skills.
- Attach by naming: frontmatter `skills:` list + explicit directive steps ("run /x and include its output before committing").
- A missing capability that will recur → dispatch a task to CREATE the project skill first; the feature task then uses it. Keep the dossier "Skills" section current as inventory changes.

## 4. Authoring the task (CTO additions to the /delegate template)
- Frontmatter: `officer: cto`, `skills: [...]`, `delivery: main | branch-pr`, `isolation: checkout | worktree`, `parent:` if a child.
- `## Goal` — a one-line completion condition stating *how it is verified* (e.g. "report committed + pushed to the PR; `git log` shows it; `swift test` green"). `dispatch.sh` passes it to `/goal`, so the headless session **loops until the goal verifiably holds** rather than doing one step and bailing (the headless bail-out). Keep it crisp; it complements — never replaces — your own ground-truth gates. In a `--resume` correction, update `## Goal` if the completion target narrowed. **Caveat (verified on T-0026):** `/goal` fits work that advances via discrete tool calls; for a task whose completion hinges on ONE long *blocking* command (e.g. a ~20-min inference), it BACKFIRES — the session background-and-polls expecting the loop to re-fire instead of blocking, and the backgrounded process dies at turn-end making no progress. There, leave `## Goal` as `pending` (dispatch skips `/goal`) and use a forceful "run synchronously; do NOT background/`nohup`/`sleep`/poll; the long foreground command is expected; ending early fails the run" directive.
- `## Verification` is written BEFORE dispatch: the exact evidence that will count as done — behaviors to demonstrate, files/commits expected, checks a verifier can run. Declared up front, verification is a checklist, not a post-hoc judgment.
- The directive must state: test expectation (write/run tests where a runner exists; otherwise spell out manual verification steps for a human), convention expectation (match surrounding code; no drive-by refactors), commit policy (small logical commits, descriptive messages).
- **Memory-update step (if the project has `.agent-memory/`):** the directive must instruct the worker, before finishing, to update the curated `.agent-memory/` files for any durable fact the work introduced (new/changed command, module responsibility, architecture constraint, reusable helper, defect class, artifact path, or project-state change) and bump their `last_verified`/`source_commit`. `memory-keeper` verifies this at the gate, so leaving memory un-updated bounces the task back.

## 5. Delivery & isolation policy
- `delivery: main` (default) — small/serial work commits straight to the default branch (current pipeline behavior).
- `delivery: branch-pr` — large, risky, or parallelizable work: the directive instructs branch, push the branch, `gh pr create`. Project deny rules block main/master pushes AND all force pushes — branch flow works today, but a resumed correction session must update its PR branch with new commits, never `--force`. One child task per PR is the natural decomposition.
- `isolation: worktree` — wanted when tasks parallelize on one repo or the user may be mid-session in the checkout (e.g. Unity open). NOT yet wired in dispatch.sh (Phase 2): until then keep `checkout`, serialize, and confirm the user isn't mid-session before dispatching.

## 6. Review gates (when a dispatch reaches `review`)
| gate | when |
|---|---|
| `verifier` | always — checks `## Verification` against ground truth |
| `code-reviewer` | always — adversarial pass over the landed commit range |
| `security-reviewer` | diff touches input handling, auth, secrets, file/network IO, stored user data, or release/privacy metadata |
| `codex-review.sh` (Codex / gpt-5.5) | **per-task judgment** — the landed change is complex or risk-bearing (trigger below), not a per-project default. A dossier may hard-block with `codex_review: never` |
| `memory-keeper` | the dispatch changed a project that has an in-repo `.agent-memory/` — judges whether the change left curated memory fresh (mechanical drift + semantic gaps) and flags un-flushed dossier lessons |

Feed the `verifier`: task id, task file path, and the project's local path (it derives run windows from `## Log` itself). Feed `code-reviewer`/`security-reviewer`: repo path, commit range, acceptance criteria, and the dossier's relevant defect classes — plus, for `security-reviewer`, the current store privacy claims whenever release metadata is in scope. Record every verdict under `## Reviews` with evidence. Verdict formats differ by design: the verifier returns VERIFIED | PARTIAL | NOT VERIFIED with a per-checklist-item breakdown; reviewers return PASS | FAIL with blockers/minors. Treat PARTIAL and NOT VERIFIED like blockers: correction via `bin/dispatch.sh <project> <task> --resume <session> "<fix>"` (counts toward `retries:`); minors → fix, defer, or accept — record the decision either way. Feed the `memory-keeper`: the project path, the task id + landed commit range, and the dossier path. **A STALE verdict blocks `done`** — the migrated memory must not rot: apply its update spec in-project (preferably `--resume` the worker to fold the spec into `.agent-memory/` in the same session; or queue a small flush dispatch), then re-run the keeper. FRESH — or N/A when the project has no `.agent-memory/` — clears the gate.

**Cross-model review (Codex) — a per-task judgment.** Whether a landed change gets a second, different-model pass is decided by the change, not the project — same instinct as the planning panel: subtlety and blast radius, not size. **Run `bin/codex-review.sh <project> <task>` when** the diff (a) touches a one-way-door / high-stakes surface (auth, secrets, file/network IO, stored user data, concurrency, schema/migration, release or privacy metadata); (b) is large or logically intricate (non-obvious correctness, several interacting components, tricky edge cases); or (c) the `code-reviewer` was uncertain or the task needed retries. **Skip it when** the change is trivial — docs/comments/copy, formatting, renames, config or dependency bumps, test-only edits, or a small localized fix whose correctness is obvious — gpt-5.5 at `high` costs minutes + API spend, so trivial work shouldn't pay it (`CODEX_EFFORT=xhigh` for the hardest diffs). A dossier may hard-block a project with `codex_review: never` (confidentiality / cost); there is no per-project "always" — judgment covers that. Mechanics: gpt-5.5 reviews the same landed range (auto-resolved from the `pre-dispatch HEAD` anchor; pass an explicit `<git-range>` to override) as a SECOND reviewer alongside `code-reviewer`, not a replacement — same-model review shares blind spots by construction. `VERDICT: FAIL` is a blocker (correct via resume like any reviewer FAIL); the review lands in `ledger/runs/codex-review-*.md` with a one-line verdict on the task `## Log` — record it under `## Reviews` with the run-file path. Because it bills to OpenAI, it also keeps a review path alive when Claude Agent spawns are blocked by a spend limit. If a task is ever *authored* by Codex, the symmetric move is a Claude `code-reviewer` pass over it.

## 7. Review fallback ladder
1. **Agent panel** (default): spawn `verifier` / `code-reviewer` / `security-reviewer` — fresh context each, run in parallel.
2. **Read-only review dispatch** (session-side agents unavailable, e.g. spend limit): `bin/review.sh <project> "<review prompt>" <task-id>` — runs `claude -p` in the project repo under `--permission-mode plan` (hard read-only, CLI-billed; this path keeps working when Agent spawns don't). Tell it to answer in its final message using the verdict format of the judge it stands in for — it cannot edit, only report. Paste the verdict into `## Reviews`.
3. **Inline CEO review** (last resort): record it as `inline (degraded — no fresh context)`. Never silently.

## 8. Done
`done` requires all three: every `## Verification` item evidenced; reviewer verdicts recorded with no open blockers (including the Codex verdict when the change warranted one, **and a `memory-keeper` FRESH verdict when the project has `.agent-memory/`**); /delegate's close-out complete (Outcome, archive, INDEX). The `## Outcome` **records the PR URL** where the work landed (whenever `delivery: branch-pr`) so the user gets a one-click link per project. If review surfaced a new defect class, it must reach **in-repo** memory: either the worker wrote it into `.agent-memory/maintenance/recurring-failures.md` (confirmed by `memory-keeper`), or — when only the CEO can record it — note it in the dossier Routing notes tagged for the next `memory-sync` flush (see /sweep), so the next task inherits the lesson from `.agent-memory/`, not from a dossier that's now just a pointer.
