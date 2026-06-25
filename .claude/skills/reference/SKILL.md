---
name: reference
description: Publish human-authored Obsidian "reference" notes (product vision, plans, specs) into a managed project's repo so any session can read them. Use for "/reference", "sync my Obsidian docs to <project>", "give <project> access to my vault notes", or after flagging a note `claudex: reference`.
---

# /reference — publish vault reference docs into a project

The **reference lane**, sibling of the task intake lane. It materializes the human's `claudex: reference` notes from the Obsidian vault into the target project's repo under `docs/product/`, **committed** (no push), so every session — interactive or headless — reads them as plain repo files. One-way: the vault is the source of truth.

Why a copy, not a symlink/hardlink/mount: the content must end up committed in the repo (travels with the code, syncs to a remote) and be readable by a headless worker that has no vault. A filesystem alias can't deliver that — git stores a symlink as a dangling pointer, a bind mount evaporates on reboot, a hardlink dies on Obsidian's atomic-rename-on-save. The engine is `bin/vault-sync.sh`; it is idempotent (re-running is a no-op until a source note actually changes).

This runs automatically on every capture cycle (wired into `poll-obsidian.sh`). Use `/reference` to publish **now** instead of waiting for the next cycle, or to preview.

## Steps

1. **Preview (optional).** `bin/vault-sync.sh --all --dry-run` (or `<project> --dry-run`) prints what would sync without writing.
2. **Publish.** `bin/vault-sync.sh <project>` for one project, or `bin/vault-sync.sh --all`. Report the `synced:`/`committed`/`skip` lines verbatim — that's ground truth.
3. **Curate (first time only).** When a project gains reference docs for the first time, add a one-liner to `registry/<project>.md`: where the docs came from and that they live in `docs/product/` (synced from the vault, not hand-authored). Don't restate the contents — the dossier points, the repo holds.

## How the user flags a note (tell them if they ask)

In the vault, add frontmatter to the note:

```markdown
---
claudex: reference
project: <registered-project>
---
```

- `claudex: reference` → published & tracked (edits re-sync next cycle).
- `claudex: reference-draft` → ignored (the draft gate, same as the task lane's `draft`).
- `project:` is **required** — a note with none is skipped (it can't be routed). A note whose `project:` isn't in `paths.local.json` on this machine is skipped with an "absent" line.
- Image/PDF embeds (`![[shot.png]]`) are copied into `docs/product/_assets/` and rewritten to repo-relative links. `[[wikilinks]]` and note-to-note transclusions are left verbatim (deep resolution not yet implemented).

## Hard rules

- **Never hand-edit a managed project's files** (CLAUDE.md rule #1). The locked engine does the copy + commit; you only invoke it and curate the dossier.
- **One-way only: vault → repo.** Don't edit `docs/product/*.md` by hand — the engine overwrites them when the source note changes. Edit the vault note and re-sync.
- **No auto-delete.** Removing a note's `claudex: reference` flag leaves its already-synced copy in the repo (orphaned). Mention it; let the user delete it deliberately.
- This is the reference lane, distinct from task intake (`/inbox`, `/user-task`). Tasks are transient directives; reference docs are durable context. A note is one or the other, never both.
