# claudex policies

```yaml
mode: suggest            # off | suggest | auto
focus: []                # projects the board-meeting pays extra attention to
notify: osascript        # macOS notifications only (bin/notify.sh)
scheduling: local        # local Desktop scheduled tasks only; no cloud routines
dispatch_timeout_secs: 3600
max_retries_per_task: 2
capture_interval_mins: 1
intake_mode: auto        # suggest = capture adds inbox items + notifies | auto = capture spawns one claudex user-task session per item
spawn_target: terminal    # desktop = Claude app session via claude://code/new, auto-submitted by bin/desktop-finish.sh (tap-free when the app is on your current Space, else staged + notify) | terminal = zero-touch .command, any Space
```

## Mode semantics

- **off** — no proactive behavior at all; `/board-meeting` exits immediately.
- **suggest** (default) — proactive runs write proposals to `inbox/` only and notify; nothing is dispatched without the user.
- **auto** — proactive runs may call `bin/dispatch.sh` directly. Each project's dossier `permission_mode` controls how much the dispatched session may do (`acceptEdits` or `bypassPermissions`).

## Intake

External directives reach the harness through `inbox/` as **user tasks**; every channel funnels through `bin/inbox.sh`, which only ever ADDS files (rule 6: scheduled runs never touch `ledger/` or `registry/`). Channel recipes: `docs/intake.md`.

- Channels: `clx` shell alias · Apple Shortcuts (share sheet / Siri on Mac) · Apple Reminders list "claudex" (iPhone via Siri + iCloud).
- `bin/capture.sh` runs every `capture_interval_mins` via launchd (`bin/install-capture.sh`).
- **`intake_mode: auto`** — capture spawns one interactive claudex session per new item (`bin/spawn-session.sh` → `/user-task <item>`). That session owns the user task end-to-end: clarifies with the user in its own window, creates/dispatches ledger tasks as needed (ids via `bin/task-new.sh`), verifies, closes the item out. Spawned terminal sessions run `--permission-mode bypassPermissions`: trusted harness infrastructure — the same trust as any interactive claudex session; per-project trust for dispatched work still applies separately.
- **`spawn_target`** — `terminal` (robust default): generated `.command` via LaunchServices — zero-touch, starts immediately, works from any Space and from launchd. `desktop`: `claude://code/new` stages the session in the Claude app, then `bin/desktop-finish.sh` clears the trust gate and submits via cua-driver (background, no focus steal) — tap-free **when the Claude app is on your current macOS Space** (cua-driver can't drive a window on another Space); otherwise it leaves the composer staged and notifies you to tap Trust + Enter. Requires cua-driver with Accessibility + Screen Recording. `/sweep` re-parks any item left `spawned` >24h.
- **`intake_mode: suggest`** — capture only notifies; `/inbox` triages interactively.
- **Proposals never auto-execute.** Self-generated ideas (board-meeting/reflection runs) require explicit human approval regardless of `intake_mode` or `mode` — only *user-authored* items spawn sessions.

## Per-project permission modes

Set in `registry/<project>.md` frontmatter:

- `permission_mode: acceptEdits` — default; session can edit files in its own repo, prompts for the rest.
- `permission_mode: bypassPermissions` — fully trusted; session runs without permission prompts. Use only for projects where you accept unattended shell access.
