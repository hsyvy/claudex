# Intake — getting tasks into claudex

All channels funnel into `inbox/` through `bin/inbox.sh`; nothing creates ledger tasks directly. Triage happens in the CEO session with `/inbox` (interactive-only in v1 — clarify-before-dispatch happens there, with you present).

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

### Scheduled capture → spawned sessions

`bin/capture.sh` runs every `capture_interval_mins` (policies.md) via the launchd job `com.claudex.capture`, installed by `bin/install-capture.sh`. Log: `~/Library/Logs/claudex/capture.log`.

With `intake_mode: auto`, each new item spawns a dedicated claudex session (`/user-task`) that owns it end-to-end:

- **`spawn_target: terminal`** (robust default) — `bin/spawn-session.sh` writes a `.command` and opens it with Terminal via LaunchServices. Zero-touch, starts immediately, works from any Space and from launchd. No extra permissions.
- **`spawn_target: desktop`** — the session opens in the Claude app (`claude://code/new`, rooted in claudex), then `bin/desktop-finish.sh` auto-starts it with no tap: via cua-driver it clears the per-spawn "Trust this workspace?" gate and submits the composer in the background (no focus steal), then verifies the spawned session actually claimed its item. Caveat: macOS only lets accessibility tools drive a window on the **current Space**, so tap-free works when the Claude app is on the Space you're viewing; if it's parked on another Space the composer stays staged and you get a "tap Trust + Enter" notification — never worse than a manual start. Needs cua-driver with Accessibility + Screen Recording granted.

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
- Job status: `launchctl print gui/$(id -u)/com.claudex.capture | grep -E 'state|interval'`
- Uninstall: `launchctl bootout gui/$(id -u)/com.claudex.capture && rm ~/Library/LaunchAgents/com.claudex.capture.plist`
