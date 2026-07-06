---
name: inbox
description: Triage captured inbox items into routed tasks. Use when a session starts with "INBOX: N untriaged item(s)", when the user says "check the inbox" or "/inbox", or after a capture notification.
---

# /inbox — triage captured items

Interactive triage for `intake_mode: suggest`, recovery, and answer merging. In `intake_mode: auto`, new items normally never reach this flow — capture spawns a dedicated user-task session per item (`/user-task`), which owns it end-to-end. Skip items with `status: spawned` or `active`: a session owns them (only `/sweep` may reclaim stale ones).

## Steps

1. **List.** Read every `inbox/*.md` (skip `processed/`). Show a compact table: id fragment (trailing digits of the filename), source, captured, status, title (the `title:` field, else the first body line), and project (the `project:` field, if set). The filename also carries the slug and any project (`<UTC>-<source>-<project>-<slug>-<id>.md`) so it reads on its own. For `status: parked` items, show their open questions.
2. **Handle answers first.** An item whose body starts with `answer <id-fragment>:` is a reply. If `<id-fragment>` matches a **`Q-NNNN`** worker question (`ledger/questions/`), run `bin/claudex question answer Q-NNNN "<answer>"` — it records the answer and resumes the bound session — then mark the answer item `status: merged` → `processed/`. Otherwise it replies to a **parked inbox item**: append the answer under that item's `## Questions`, re-triage it with the new information, and mark the answer item `status: merged` → `processed/`.
3. **Triage each remaining item** with the user, oldest first:
   - **Route** — adopt the item's declared `project:` when it names a registered project; otherwise match per CLAUDE.md Routing. Engineering work → load `/cto` first, as always.
   - **Ambiguous** → resolve now in conversation (AskUserQuestion when it helps). If the user defers, set `status: parked`, append the specific open questions under `## Questions` in the item, and leave it in `inbox/` so the session-start count keeps nagging.
   - **Actionable** → create the task exactly as `/delegate` prescribes (officer-shaped when applicable), then set the item's frontmatter `status: triaged`, add `task: T-NNNN` and `project: <name>` (the route you chose), and `git mv` it to `inbox/processed/`.
   - **Duplicate of an open task** → add a line to that task's Log, set `status: duplicate` + `task: T-NNNN`, move to `processed/`.
   - **Self-generated proposal** (`status: proposed`, `source: board-meeting`) → inert by design (capture never spawns them; proposals never auto-execute). Judge it on its cited `**Evidence:**`, with the user. **Approved** → promote exactly like an Actionable item (route per `/delegate`, officer-shaped; engineering → load `/cto`), set `status: triaged` + `task: T-NNNN`, `git mv` to `processed/`. **Un-grounded / not worth it** → `status: dismissed` + one-line reason → `processed/`. Each proposal is a separate human decision — never bulk-promote.
   - **Not worth a task** (noise, already done, FYI) → set `status: dismissed`, append a one-line reason, move to `processed/`.
4. **Commit** the inbox moves together with any ledger changes they produced — one commit, e.g. `inbox: 3 triaged → T-0009..T-0011, 1 dismissed`.

## Hard rules

- Never dispatch from ambiguity — park instead (rule 2).
- Items are never deleted: `processed/` is the intake audit trail.
- Statuses: `new → triaged | duplicate | dismissed | merged`, or `parked` (stays in `inbox/` until answered). Spawn lifecycle (auto mode, owned by user-task sessions): `new → spawned → active → done | dismissed | parked`. Self-generated: `proposed → triaged | dismissed` (board-meeting; never auto-spawned).
