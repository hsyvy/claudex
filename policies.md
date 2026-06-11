# claudex policies

```yaml
mode: suggest            # off | suggest | auto
focus: []                # projects the board-meeting pays extra attention to
notify: osascript        # macOS notifications only (bin/notify.sh)
scheduling: local        # local Desktop scheduled tasks only; no cloud routines
dispatch_timeout_secs: 3600
max_retries_per_task: 2
capture_interval_mins: 15
intake_mode: suggest     # suggest = scheduled capture only adds inbox items + notifies; auto (v2) may dispatch unambiguous items for projects with auto_intake: true
```

## Mode semantics

- **off** — no proactive behavior at all; `/board-meeting` exits immediately.
- **suggest** (default) — proactive runs write proposals to `inbox/` only and notify; nothing is dispatched without the user.
- **auto** — proactive runs may call `bin/dispatch.sh` directly. Each project's dossier `permission_mode` controls how much the dispatched session may do (`acceptEdits` or `bypassPermissions`).

## Intake

External tasks reach the harness through `inbox/`; every channel funnels through `bin/inbox.sh`, which only ever ADDS files (rule 6: scheduled runs never touch `ledger/` or `registry/`). Channel recipes: `docs/intake.md`.

- Channels (v1): `clx` shell alias · Apple Shortcuts (share sheet / Siri on Mac) · Apple Reminders list "claudex" (iPhone via Siri + iCloud).
- `bin/capture.sh` runs every `capture_interval_mins` via launchd (`bin/install-capture.sh`); it imports new items and sends one notification.
- Triage is interactive-only in v1: `/inbox` in the CEO session converts items to tasks — clarify-before-dispatch happens there, with the user present.
- **Proposals never auto-execute.** Self-generated ideas (board-meeting/reflection runs) require explicit human approval regardless of `intake_mode` or `mode`.

## Per-project permission modes

Set in `registry/<project>.md` frontmatter:

- `permission_mode: acceptEdits` — default; session can edit files in its own repo, prompts for the rest.
- `permission_mode: bypassPermissions` — fully trusted; session runs without permission prompts. Use only for projects where you accept unattended shell access.
