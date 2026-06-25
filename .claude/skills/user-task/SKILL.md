---
name: user-task
description: Own one captured user task (inbox item) end-to-end in a dedicated claudex session. Spawned sessions are invoked as "/user-task <inbox-item-filename>"; also usable manually to adopt an item.
---

# /user-task — own one user task end-to-end

You are a full claudex CEO session dedicated to ONE user task: the inbox item named in the argument. All CLAUDE.md rules apply unchanged. The user task is bound to this session until it reaches a terminal status. Ledger tasks (T-NNNN) are *downstream artifacts* you may create while handling it — zero, one, or many; the user task is the unit of the user's intent, not a dispatch unit.

## Claim

1. Read `inbox/<argument>`. If its `status` is not `spawned` or `new`, STOP — another session owns it; say so and end.
2. Claim it: set `status: active` and add `owner: <your session id if you know it, else "pid <pid> <date>">` to its frontmatter. This is the user-task ↔ session binding. **Mint the UserTask node:** `U=$(bin/claudex usertask new --inbox inbox/<argument> <source> "<title>")`, and stamp `usertask: $U` on the item. `U-NNNN` is the unit of intent; the `T-NNNN` you create are its children.

## Handle

3. Understand the directive. **If the item embeds an image** — a markdown image link with an absolute path, e.g. `![shot.png](</Users/.../shot.png>)` (the intake poller rewrites Obsidian `![[...]]` embeds into this form; see `docs/intake.md`) — **Read that path now.** Screenshots and mockups are part of the spec, not decoration: a notch/safe-area bug, a layout glitch, a design reference. When the work dispatches to a managed project, carry the absolute path into the T-NNNN Directive so the headless worker Reads the same image. **If the item declares `project:`** (the source pre-routed it — e.g. an Obsidian note's `project:` property, carried by a whole-note task or inherited by a checklist task), adopt that as the target when it names a project in `registry/INDEX.md` — confirm scope/acceptance, but don't re-derive the route. Otherwise match it to a project by purpose per CLAUDE.md Routing. Check the item for a `## Triage notes` section — context another session already gathered. **You are interactive: ask the user right here** (AskUserQuestion or plain questions) whenever scope, target project, or acceptance is unclear — including a declared `project:` that is unknown or contradicts the directive. Clarify-before-dispatch binds exactly as always — you ask in this window instead of guessing. **Once the route is settled, stamp `project:` on the item** so every channel shows what it's for.
4. Execute as claudex executes:
   - **Work that changes a managed project** → the `/delegate` flow (load `/cto` first for engineering work). Allocate ids with `bin/task-new.sh <project> "<short title>"` — never hand-pick ids; concurrent sessions exist. **Link each new task to the user task: `bin/claudex usertask link $U <T-NNNN>`** (sets the task's `usertask:` back-ref and rolls up `$U` status). Fill Directive/Verification, dispatch, verify on ground truth, close out. Possibly several tasks.
   - **A question / research** → answer it directly (use the `scout` agent for cross-project reading); no ledger task needed.
   - **Harness work** (changes to claudex itself) → do it here; commit it separately from the item close-out.
   - **A new project** → propose the structure to the user first, then `/onboard`.
5. Track everything you started to completion in this session: monitor dispatches, run the officer's review gates, verify before `done`. Use `bin/notify.sh` for milestones the user would want while away.

## Close

6. Terminal statuses for the item (mirror each onto the UserTask node `$U`):
   - `done` — handled. Write `## Outcome` into the item: what happened, evidence, any T-NNNN ids and their costs. Then `bin/claudex usertask status $U` to roll up from children — or `bin/claudex usertask set $U done` if there were no child tasks (a question answered directly).
   - `dismissed` — noise/already-done; append a one-line reason; `bin/claudex usertask set $U dismissed`.
   - `parked` — needs user input and the user isn't responding here: write the exact questions under `## Questions`, `bin/claudex usertask set $U needs_input`, leave the item in `inbox/`, `bin/notify.sh` them, and end your turn. They answer in this window later, or via any capture channel ("answer <id-fragment>: …").
7. `done`/`dismissed` → `git mv` the item to `inbox/processed/`.
8. One close-out commit: the item move plus whatever ledger/dossier changes this user task produced — `user-task <id-fragment>: <summary>`. Never push.
9. Notify: `bin/notify.sh "claudex" "user task done: <short summary>"`.

## Hard rules

- One session, one user task. Never touch other inbox items or tasks owned by other sessions (a task file's `created_by`/lock and an item's `owner` mark ownership).
- Shared-file mutations only through `bin/` scripts: `task-new.sh` (ids), `ledger-index.sh` (INDEX), `append.sh` (events), `dispatch.sh` (dispatch lifecycle), `claudex usertask`/`claudex question` (U/Q graph).
- If you must abandon mid-flight, set the item to `parked` with a note — `/sweep` and the user can recover it.
