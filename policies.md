# claudex policies

```yaml
mode: suggest            # off | suggest | auto
focus: []                # projects the board-meeting pays extra attention to
notify: osascript        # macOS notifications only (bin/notify.sh)
scheduling: local        # local Desktop scheduled tasks only; no cloud routines
dispatch_timeout_secs: 3600
max_retries_per_task: 2
```

## Mode semantics

- **off** — no proactive behavior at all; `/board-meeting` exits immediately.
- **suggest** (default) — proactive runs write proposals to `inbox/` only and notify; nothing is dispatched without the user.
- **auto** — proactive runs may call `bin/dispatch.sh` directly. Each project's dossier `permission_mode` controls how much the dispatched session may do (`acceptEdits` or `bypassPermissions`).

## Per-project permission modes

Set in `registry/<project>.md` frontmatter:

- `permission_mode: acceptEdits` — default; session can edit files in its own repo, prompts for the rest.
- `permission_mode: bypassPermissions` — fully trusted; session runs without permission prompts. Use only for projects where you accept unattended shell access.
