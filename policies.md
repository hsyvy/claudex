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
spawn_target: terminal   # desktop = Claude app via claude://code/new?q=..., then Swift AX auto-Enter helper if trusted | codex-desktop = Codex app via codex://new?prompt=...&path=..., staged for manual Enter | terminal = zero-touch .command, any Space
autonomy: on             # MASTER SWITCH for auto-promotion: off | on. off = every /board-meeting proposal is human-gated; nothing auto-executes regardless of the keys below. ON since 2026-07-02 (pilot: claudex only)
autonomy_pilot: claudex  # space-separated projects where auto-promotion is allowed WHEN autonomy: on. Everything else stays human-gated even when on
autonomy_spend_ceiling_usd: 10   # per-pilot-project rolling autonomous-spend cap; a project at/over this in the window is BREACHED → no further auto-runs until it decays
autonomy_spend_window_hours: 24  # trailing window the ceiling is measured over (bin/spend-check.sh)
autonomy_quality_floor: 0.7      # min review_pass_rate to allow auto-promotion; a project below floor is too shaky to self-edit (null/no-review-history passes)
```

## Autonomy (the dial — roadmap #3)

The graduated middle gear between "human approves every proposal" and "auto + bypass + pray". A `/board-meeting` proposal may **auto-promote** (execute without a per-item human approval) only when **all** hold — otherwise it stays a normal human-gated `proposed` inbox item:

1. `autonomy: on` (master switch; default `off`), AND
2. the proposal's `project` is in `autonomy_pilot`, AND
3. its blast-radius classifies **auto-eligible** via `bin/blast-radius.sh` (the `never_auto` safety list is hardcoded in the script so a typo here cannot bless a one-way door), AND
4. the project is **under** `autonomy_spend_ceiling_usd` over the trailing window (`bin/spend-check.sh`), AND
5. the project's quality scorecard (`registry/<p>.quality.json`) is **above floor** (don't let a regressing project self-edit), AND
6. the change is **cleanly revertable** (lands on a branch off the `pre-dispatch HEAD` anchor; a post-gate canary failure auto-reverts).

**Blast-radius taxonomy** (`bin/blast-radius.sh`): auto-eligible = `docs · tests · lint · dead-code · dep-patch`; **never-auto** (always human, even when `autonomy: on`) = `auth · secrets · schema · migration · unsafe-io · release`. Unknown/unclassifiable → human-gated (default-deny).

**Scope today:** the rails (3–5) are built; auto-promotion itself (the executor + canary-revert, items 1/6) is gated behind `autonomy: off` pending the executor decision — claudex-self execution must not violate "never dispatch to claudex" (single-writer), so the pilot executor is in-session/state-isolated, not a headless self-dispatch.

## Mode semantics

- **off** — no proactive behavior at all; `/board-meeting` exits immediately.
- **suggest** (default) — proactive runs write proposals to `inbox/` only and notify; nothing is dispatched without the user.
- **auto** — proactive runs may call `bin/dispatch.sh` directly. Each project's dossier `permission_mode` controls how much the dispatched session may do (`acceptEdits` or `bypassPermissions`).

## Intake

External directives reach the harness through `inbox/` as **user tasks**; every channel funnels through `bin/inbox.sh`, which only ever ADDS files (rule 6: scheduled runs never touch `ledger/` or `registry/`). Channel recipes: `docs/intake.md`.

- Channels: `clx` shell alias · Apple Shortcuts (share sheet / Siri on Mac) · Apple Reminders list "claudex" (iPhone via Siri + iCloud).
- `bin/capture.sh` runs every `capture_interval_mins` via launchd (`bin/install-capture.sh`).
- **`intake_mode: auto`** — capture spawns one interactive claudex session per new item (`bin/spawn-session.sh` → `/user-task <item>`). That session owns the user task end-to-end: clarifies with the user in its own window, creates/dispatches ledger tasks as needed (ids via `bin/task-new.sh`), verifies, closes the item out. Spawned terminal sessions run `--permission-mode bypassPermissions`: trusted harness infrastructure — the same trust as any interactive claudex session; per-project trust for dispatched work still applies separately.
- **`spawn_target`** — `desktop`: `claude://code/new?q=...&folder=...` opens the session in the Claude app with the `/user-task` prompt prefilled and rooted in claudex. Before opening, `bin/spawn-session.sh` syncs Claude's `dispatchTrustedCodeWorkspaces` with `bin/trust-claude-code-workspace.sh`, so the trust-workspace dialog should not appear; set `CLAUDEX_DESKTOP_WITHOUT_FOLDER=1` to omit `folder=`. `bin/desktop-enter.sh` then sends one Return using the repo-owned Swift AX helper app built by `bin/build-desktop-enter-helper.sh`; run `bin/setup-desktop-enter-helper.sh` once to grant Accessibility. It verifies `LocalSessions.start:` in Claude's log. If the helper is not trusted by macOS Accessibility, it leaves the composer staged for manual Enter. `codex-desktop`: `codex://new?prompt=...&path=...` opens the Codex app with the `$user-task` prompt prefilled and rooted in claudex, then stops for manual Enter; no Accessibility helper or automatic submission. `codex-terminal`: generated `.command` via LaunchServices that starts Codex CLI immediately. `terminal`: generated `.command` via LaunchServices for Claude — zero-touch, starts immediately, works from any Space and from launchd. `/sweep` re-parks any item left `spawned` >24h. (The older cua-driver auto-submit path remains rejected; history in git.) `spawn_target` also sets the **default headless dispatch driver** when a project's dossier does not pin `driver:` — `codex-*` → `codex`, Claude targets → `claude` (see `bin/dispatch.sh`; precedence `CLAUDEX_DRIVER` > dossier `driver:` > spawn_target).
- **`intake_mode: suggest`** — capture only notifies; `/inbox` triages interactively.
- **Proposals never auto-execute.** Self-generated ideas (board-meeting/reflection runs) require explicit human approval regardless of `intake_mode` or `mode` — only *user-authored* items spawn sessions.

## Per-project permission modes

Set in `registry/<project>.md` frontmatter:

- `permission_mode: acceptEdits` — default; session can edit files in its own repo, prompts for the rest.
- `permission_mode: bypassPermissions` — fully trusted; session runs without permission prompts. Use only for projects where you accept unattended shell access.
