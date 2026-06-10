---
name: delegate
description: Delegate a task to a managed project via headless dispatch. Use when the user asks for work that changes a registered project, e.g. "add PDF export to inkdrop" or "/delegate".
---

# Delegate a task

1. **Route.** Match the task to a project in `registry/INDEX.md`. Read its dossier (`registry/<project>.md`). If the project is unmanaged, offer `/onboard` first.
2. **Clarify BEFORE dispatch.** Headless sessions cannot ask questions. If the directive has any open question (scope, approach, acceptance criteria), resolve it with the user now. Never dispatch a guess.
3. **Create the task file** `ledger/tasks/T-NNNN.md` (next sequential id; check `ledger/tasks/`):

```markdown
---
id: T-NNNN
status: open
project: <project>
created: <YYYY-MM-DD>
session: none
agent: <role agent from dossier, or omit>
retries: 0
---
# <short title>

## Directive
<the EXACT prompt to send: context, the task, acceptance criteria, and "commit your work with descriptive messages">

## Log
- <ts> created
```

4. **Dispatch** (run in background so you stay responsive; dispatches to different projects may run concurrently):

```bash
bin/dispatch.sh <project> T-NNNN [agent]
```

The script writes ledger events, sets status, and notifies on stalled/blocked/failed. Do not edit `status:` yourself while a dispatch is in flight.

5. **Verify, don't trust.** When status reaches `review`: in the target repo check `git log` since dispatch and the new `CHANGELOG.agent.md` entries. Only ground-truth evidence moves the task to `done`. If the work is wrong or incomplete, resume the recorded session **through the wrapper** so it keeps the project's permission mode, lock, timeout, and ledger events:

```bash
bin/dispatch.sh <project> T-NNNN --resume <session> "<correction>"
```

   Bump `retries:` in the task file each time (max `max_retries_per_task` per policies.md), then mark `failed` and tell the user.
6. **Close out:** update `ledger/INDEX.md` (all non-`done` tasks; remove the "*No open tasks.*" placeholder when adding the first row, restore it when the table empties), add a routing note to the dossier if you learned something about routing, and notify the user of the outcome.

If status is `blocked-needs-input`: read the project's `.claude/state/QUESTIONS.md`, get the answer from the user, then resume with it: `bin/dispatch.sh <project> T-NNNN --resume <session> "<answer>"`. The project session checks off its own question — never edit a managed project's files from this session.
