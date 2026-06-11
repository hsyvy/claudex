---
name: cto
description: Engineering officer playbook. Load BEFORE creating tasks whenever the work changes code, architecture, build, or test infrastructure in a managed project. Governs decomposition, skill attachment, review gates, verification recipes, and delivery. Doctrine loaded into the CEO session — not a separate process; the single-writer rule is untouched.
---

# CTO — engineering doctrine

You are the CEO wearing the CTO hat: same session, same write authority, engineering judgment loaded on demand. Mechanics (task files, dispatch, resume, close-out) come from /delegate — this skill decides the engineering content that flows through them.

## 1. Intake
- Restate the ask as an engineering outcome with explicit acceptance criteria.
- Ambiguity goes UP to the user (clarify-before-dispatch), never down into a dispatch.
- Read the dossier first: Routing notes carry known defect classes (these recur — feed them to reviewers), the skill/agent inventory, permission mode, and verification realities (test runner vs. manual-only).

## 2. Decomposition
A task is one verifiable outcome, not one commit. Split by:
- **One run:** completable headless within `dispatch_timeout_secs` with zero human input. Would it need an answer mid-flight? Split it or clarify now.
- **One verdict:** the whole directive verifiable from git + changelog evidence. If half could succeed while half blocks, it is two tasks.
- **Human gates split:** anything needing user approval becomes its own `[NEEDS-HUMAN]` task so headless work never blocks on it.
- **Retries don't split:** corrections resume the same task.
Children carry `parent: T-NNNN`; the parent closes only when all children are done.

## 3. Skill attachment
- Inventory: project skills (dossier "Skills" section, the repo's `.claude/skills/`), user-level skills (`~/.claude/skills/` — visible to every session), plugin skills.
- Attach by naming: frontmatter `skills:` list + explicit directive steps ("run /x and include its output before committing").
- A missing capability that will recur → dispatch a task to CREATE the project skill first; the feature task then uses it. Keep the dossier "Skills" section current as inventory changes.

## 4. Authoring the task (CTO additions to the /delegate template)
- Frontmatter: `officer: cto`, `skills: [...]`, `delivery: main | branch-pr`, `isolation: checkout | worktree`, `parent:` if a child.
- `## Verification` is written BEFORE dispatch: the exact evidence that will count as done — behaviors to demonstrate, files/commits expected, checks a verifier can run. Declared up front, verification is a checklist, not a post-hoc judgment.
- The directive must state: test expectation (write/run tests where a runner exists; otherwise spell out manual verification steps for a human), convention expectation (match surrounding code; no drive-by refactors), commit policy (small logical commits, descriptive messages).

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

Feed the `verifier`: task id, task file path, and the project's local path (it derives run windows from `## Log` itself). Feed `code-reviewer`/`security-reviewer`: repo path, commit range, acceptance criteria, and the dossier's relevant defect classes — plus, for `security-reviewer`, the current store privacy claims whenever release metadata is in scope. Record every verdict under `## Reviews` with evidence. Verdict formats differ by design: the verifier returns VERIFIED | PARTIAL | NOT VERIFIED with a per-checklist-item breakdown; reviewers return PASS | FAIL with blockers/minors. Treat PARTIAL and NOT VERIFIED like blockers: correction via `bin/dispatch.sh <project> <task> --resume <session> "<fix>"` (counts toward `retries:`); minors → fix, defer, or accept — record the decision either way.

## 7. Review fallback ladder
1. **Agent panel** (default): spawn `verifier` / `code-reviewer` / `security-reviewer` — fresh context each, run in parallel.
2. **Read-only review dispatch** (session-side agents unavailable, e.g. spend limit): `bin/review.sh <project> "<review prompt>" <task-id>` — runs `claude -p` in the project repo under `--permission-mode plan` (hard read-only, CLI-billed; this path keeps working when Agent spawns don't). Tell it to answer in its final message using the verdict format of the judge it stands in for — it cannot edit, only report. Paste the verdict into `## Reviews`.
3. **Inline CEO review** (last resort): record it as `inline (degraded — no fresh context)`. Never silently.

## 8. Done
`done` requires all three: every `## Verification` item evidenced; reviewer verdicts recorded with no open blockers; /delegate's close-out complete (Outcome, archive, INDEX). If review surfaced a new defect class, encode it as a dossier routing note so the next task inherits the lesson.
