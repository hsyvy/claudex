# Intake — getting tasks into claudex

All channels funnel into `inbox/` through `bin/inbox.sh`; nothing creates ledger tasks directly. Triage happens in the CEO session with `/inbox` (interactive-only in v1 — clarify-before-dispatch happens there, with you present).

## Item file

`bin/inbox.sh` names each item `inbox/<UTC>-<source>-<project>-<slug>-<id>.md`, e.g. `20260615T072706Z-obsidian-example-app-post-processing-4938.md`. The **slug** is the item's first non-blank line (markdown bullet/heading stripped, lowercased, ≤40 chars) so the filename — and the `/user-task <file>` invocation that spawns from it — says what the task is about; the same text is stored as `title:` frontmatter for the `/inbox` table and spawn notifications. The **project** segment appears only when the channel passes one (`bin/inbox.sh --project`); today that's Obsidian **prose** notes, from their `project:` frontmatter, which now also lands as `project:` on the item — a routing *hint*, so triage/`/user-task` still confirms it. The trailing 4 **digits** are the id fragment used by `answer <id>:` routeback. A missing project or a non-ASCII/empty first line simply drops that segment; the id fragment is unaffected. Existing items keep their old names — the scheme applies to newly captured items only.

## Channels

### Terminal — `clx`

```
clx "fix the undo animation in reflect"
```

Alias in `~/.zshrc` → `bin/inbox.sh --source cli`. Prints the captured item's path.

### iPhone / anywhere — Siri + Reminders (the low-friction one)

> "Hey Siri, add *ship the app icon* to my claudex list."

iCloud syncs the reminder to the Mac; the capture cycle imports it as an inbox item and marks the reminder completed (history stays in Reminders). List name: **claudex** (override with `CLAUDEX_REMINDERS_LIST`).

### Mac share sheet / Siri on Mac — Apple Shortcuts

Shortcuts.app → New Shortcut, name it **Send to claudex**:

1. **Ask for Input** (Text) — or accept *Shortcut Input* to use it from the share sheet.
2. **Run Shell Script** — shell `zsh`, *Pass Input: to stdin*, script:
   `/Users/h/Projects/claudex/bin/inbox.sh --source shortcut`
3. Optional: enable "Use with Siri" and record a phrase.

### Obsidian — `poll-obsidian.sh`

Write tasks in your vault; the poller imports them as inbox items and marks each
consumed so nothing imports twice. Point it at a folder once:

```
cp obsidian.local.example obsidian.local   # then edit the path (gitignored)
# or, for a manual run:  CLAUDEX_OBSIDIAN_DIR=~/Vault/Claudex bin/poll-obsidian.sh
```

**Three-state lifecycle** (the `draft` gate is what Reminders/Siri can't give you
— a half-written task is ignored until you finalize it):

| state | dedicated note (frontmatter) | inline tag | callout block |
|---|---|---|---|
| draft — ignored | `claudex: draft` | `#claudex/draft` | `> [!claudex-draft]` |
| ready — imported | `claudex: new` | bare `#claudex` | `> [!claudex]` |
| sent — consumed (poller writes) | `claudex: sent` | box checked `- [x]` | `> [!claudex-sent]` |

**The marker's location sets the task's scope:**

- **File flag + prose body → one task** (the default). The whole note is the
  directive — write a real spec with links and acceptance criteria. The note is
  captured **whole** (its frontmatter included), so a `project:` line rides along
  as the route — onto the item's `project:` frontmatter + filename slug, and is
  adopted directly (no re-triage) when it names a registered project. Poller flips
  the vault frontmatter to `sent` and stamps `claudex_inbox:` with the item id.
  ```markdown
  ---
  claudex: new
  project: example-game
  ---
  The undo animation stutters on first tap after a level loads. Acceptance: …
  ```
- **File flag + checklist body → fan-out**, one task per `- [ ]` line (a batch
  released by a single flag). Each box is checked as it imports; the file flips
  to `sent` once no unchecked box remains (a line that fails to import keeps its
  `- [ ]` and retries next cycle). A note-level `project:` property is inherited
  by every box — set it when the whole list is for one project (it routes with no
  re-triage); leave it off for a mixed list and let triage route each line.
  Per-line `#hints` still ride along in the task text.
  ```markdown
  ---
  claudex: new
  project: example-game
  ---
  - [ ] hide the level-select scrollbar
  - [ ] fix the undo animation stutter
  ```
- **No file flag, a `> [!claudex]` callout → that callout block is one task** —
  the multi-line directive, for when a task is more than one line but you don't
  want to flag the whole note (e.g. a spec written inside a daily note). The body
  is the callout's `>` lines (the `> ` prefix stripped, blank `>` lines kept as
  paragraph breaks); it ends at the first non-blockquote line. The **callout title
  is a free-text headline** (`> [!claudex] Fix the undo stutter`) — it leads the
  task and becomes the item slug; it is **not** a route. **Routing is the note's
  YAML `project:`** (or triage if absent) — the *same* as the prose/box/inline
  lanes — so a descriptive title never gets mistaken for a project. A `+`/`-` fold
  marker is fine (`> [!claudex]+`). On import the opener flips `[!claudex]` →
  `[!claudex-sent]` **and the header is stamped with a visible marker** —
  `✅ sent <date> · <label> · #<id>` — so reading mode shows the task is sent even
  though the type token isn't rendered. The `<label>` is the title if present, else
  the note's `project:` (so a titleless callout still shows where it routed). The
  fold marker is preserved; the `#<id>` fragment lets you `answer <id>:` from the
  vault. The block stays as a record (one that fails to import keeps `[!claudex]`
  and retries). The type must be exactly `[!claudex]` (lowercase).
  ```markdown
  ---
  project: example-game      # ← the route (optional; triage routes it otherwise)
  ---
  > [!claudex] Fix the undo stutter
  > The undo animation stutters on first tap after a cold level load.
  > Repro: kill app, open level 4, tap undo immediately.
  > Acceptance: no stutter, holds 60fps.
  ```
  Consumed, the header becomes `> [!claudex-sent] ✅ sent 2026-06-24 · Fix the undo stutter · #1234`.
- **No file flag, a `- [ ]` line tagged bare `#claudex`** anywhere (e.g. in a
  daily note) → that line is one task; the box is checked on import. It inherits
  the note's `project:` property if one is set, else it's routed at triage. A file
  flag wins over inline/callout markers inside it (no double-counting); a callout's
  `>`-prefixed lines never collide with a bare `- [ ]` inline box.

**Image embeds resolve to absolute paths.** An Obsidian image/PDF embed in a
captured note — `![[shot.png|474]]` — is a vault-internal wikilink a headless
worker can't follow, so on import each one is rewritten to an absolute path it
can read: `![shot.png](</abs/vault/path/shot.png>)`. Resolution matches the
embed's basename against the vault (shortest path wins, like Obsidian); the
angle brackets keep paths-with-spaces intact. An embed that names no real file,
or transcludes a note rather than an image, is left untouched. So a screenshot
pasted under a bug report rides along to the worker — see `/user-task` for how it
reads and forwards the image.

**Keep the vault outside `~/Documents`** (and `~/Desktop`/`~/Downloads`). Those
are macOS TCC-protected: the launchd capture job runs `/bin/bash`, which has no
Full Disk Access, so it silently reads nothing there (the poller logs a loud
"cannot read" line if it hits this). A vault under `~/` proper needs no grant.

Imported items carry `source: obsidian` and flow through the same funnel
(`inbox.sh`) and spawn machinery as every other channel. **Efficiency:** Layer 1
scans only the configured folder; Layer 2 uses `ripgrep` over `*.md` (skips
attachments) to a candidate list before applying exact rules — fine to tens of
thousands of notes. Correctness is the status flag, never mtime or Obsidian's
internal cache, so a `sent`/checked item is never re-imported.

## Reference lane — durable vault docs, not tasks (`vault-sync.sh`)

The task lane above turns a flagged note into a transient *directive*. The
**reference lane** is the other half: human-authored *durable context* — product
vision, plans, feature specs you write in Obsidian — published into a project's
repo so any session (interactive **or headless**) can read it as a plain
committed file. Flag a note and it lands in `<project>/docs/product/`:

```markdown
---
claudex: reference
project: sample-puzzle
---
The bank-shot mechanic teaches by showing, then withdraws the preview…
```

| state | frontmatter |
|---|---|
| draft — ignored | `claudex: reference-draft` |
| published & tracked | `claudex: reference` |

**Copy, not link — on purpose.** The content must end up *committed* in the repo
(so it travels with the code and syncs to a remote) and be readable by a headless
worker that has no vault. A filesystem alias can't do that: git stores a symlink
as a dangling pointer, a bind mount evaporates on reboot, a hardlink dies on
Obsidian's atomic-rename-on-save. So `bin/vault-sync.sh` *materializes a real
copy* — one-way, vault → repo — with a provenance header (source path + a hash of
the source). It is **idempotent**: re-running is a no-op until the source note
changes, so it commits only real edits.

- **`project:` is required** (the route); a note without one is skipped, and a
  note routed to a project absent from `paths.local.json` is skipped with a loud
  line. The synced copy strips the source frontmatter and prepends the
  provenance header. The vault note is **never mutated** — sync state lives in
  the repo copy's hash, so the vault stays purely the user's.
- **Embeds:** `![[shot.png]]` is copied into `docs/product/_assets/` and rewritten
  to a repo-relative link (absolute paths dangle on clones — the inverse of what
  the *task* lane needs, where the worker reads from the live vault).
  `[[wikilinks]]` and note transclusions are left verbatim (deep resolution TBD).
- **Auto-sync:** `poll-obsidian.sh` calls `vault-sync.sh --all` at the end of
  every capture cycle, so flagged notes publish on the same cadence as task
  intake. It **never commits into a repo a dispatch currently holds the lock on**
  (skips, retries next cycle). Commit-only — no push (most projects are
  `no-remote`; pushing stays a deliberate, separate act).
- **Manual:** `/reference [project]` (or `bin/vault-sync.sh <project> [--dry-run]`)
  publishes **now** instead of waiting for the cycle. No auto-delete: un-flagging
  a note leaves its synced copy orphaned in the repo for deliberate removal.

### Scheduled capture → spawned sessions

`bin/capture.sh` runs every `capture_interval_mins` (policies.md) via the launchd job `com.claudex.capture`, installed by `bin/install-capture.sh`. Log: `~/Library/Logs/claudex/capture.log`.

With `intake_mode: auto`, each new item spawns a dedicated claudex session (`/user-task`) that owns it end-to-end:

- **`spawn_target: desktop`** — `bin/spawn-session.sh` fires `claude://code/new?q=...&folder=...` so the session opens in the Claude app with the `/user-task` prompt prefilled and rooted in claudex. Before opening, it syncs Claude's `dispatchTrustedCodeWorkspaces` entry with `bin/trust-claude-code-workspace.sh`, so the trust-workspace dialog should not appear. Then `bin/desktop-enter.sh` sends Return with the Swift AX helper app built by `bin/build-desktop-enter-helper.sh` and verifies that Claude logged `LocalSessions.start:`. Run `bin/setup-desktop-enter-helper.sh` once to build the helper and grant Accessibility. If macOS has not trusted the helper, the composer stays staged and you press Enter once. Set `CLAUDEX_DESKTOP_WITHOUT_FOLDER=1` to omit `folder=`.
- **`spawn_target: codex-desktop`** — `bin/spawn-session.sh` fires `codex://new?prompt=...&path=...` so the session opens in the Codex app with `$user-task <item>` prefilled and claudex selected as the workspace. It deliberately stops before submission; press Enter in Codex to start the session. No Accessibility helper is used.
- **`spawn_target: codex-terminal`** — `bin/spawn-session.sh` writes a `.command` and opens Codex CLI with the shared `$user-task <item>` skill invocation. This starts immediately.
- **`spawn_target: terminal`** — `bin/spawn-session.sh` writes a `.command` and opens Claude in Terminal via LaunchServices. Zero-touch, starts immediately, works from any Space and from launchd. No extra permissions. Use this if you want fully hands-off spawning.

With `intake_mode: suggest`, you just get a notification and triage via `/inbox`.

## Replying to parked questions from anywhere

When triage parks an item with open questions (you get a notification), answer through **any** capture channel using the item's id fragment:

> "Hey Siri, add *answer 4821: yes, full scope, free app* to my claudex list."

`/inbox` merges answers into the parked item and re-triages it.

## Future channels (designed, not built)

- Gmail: label a thread `claudex` → desktop scheduled-task poller (needs a connector-runtime probe first).
- GitHub issues labeled `claudex` (needs repos pushed to remotes).
- Headless auto-triage of unambiguous items, per-project `auto_intake` opt-in + `bin/task-new.sh` locked id allocation (v2).
- Weekly proposal runs — proactive ideas land in `inbox/proposals/`; **proposals never auto-execute** regardless of mode.

## Troubleshooting

- First Reminders access triggers a macOS Automation permission prompt (System Settings → Privacy & Security → Automation). If the launchd run is denied silently, run `bin/poll-reminders.sh` once in a terminal and approve the prompt.
- Desktop auto-Enter uses a repo-owned Swift AX helper, not CUA. Setup: `bin/setup-desktop-enter-helper.sh`. Set `CLAUDEX_DESKTOP_ENTER_FALLBACKS=1` only if you want to try `cliclick`, Swift script, and System Events after the helper fails.
- `codex-desktop` is intentionally a staged composer, not a full auto-submit path. If Codex opens but no thread starts, press Enter in the Codex composer.
- `folder=` deeplinks use Claude's `dispatchTrustedCodeWorkspaces`, which is separate from `localAgentModeTrustedFolders`. Desktop spawning syncs this automatically; if you still see "Trust workspace", run `bin/trust-claude-code-workspace.sh`.
- Newline in `q=` does not submit the Code composer. I also checked Claude's scheduled-task path: it can internally start sessions, but the running app loads scheduled tasks into memory only on initialization and `runNow` is renderer IPC-gated, so it is not a live no-input substitute for Return.
- Job status: `launchctl print gui/$(id -u)/com.claudex.capture | grep -E 'state|interval'`
- Uninstall: `launchctl bootout gui/$(id -u)/com.claudex.capture && rm ~/Library/LaunchAgents/com.claudex.capture.plist`
