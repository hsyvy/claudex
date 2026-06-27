# Codex driver migration

claudex can run managed-project dispatches with either Claude Code or Codex.

When a project's dossier does not pin a `driver:`, the default follows the
harness `spawn_target` (policies.md): a `codex-*` target (`codex-terminal`,
`codex-desktop`) defaults headless dispatch to **codex**; a Claude target
(`terminal`, `desktop`) defaults to **claude**. Precedence is
`CLAUDEX_DRIVER` env > dossier `driver:` > spawn_target-derived default.

A project can still pin the driver explicitly (overriding the spawn_target
default either way) via its registry dossier frontmatter:

```yaml
driver: codex
permission_mode: acceptEdits
model: gpt-5.5
```

`permission_mode` maps to Codex as follows:

- `acceptEdits` -> `codex exec --sandbox workspace-write --ask-for-approval never`
- `plan`, `readOnly`, `readonly` -> `codex exec --sandbox read-only --ask-for-approval never`
- `bypassPermissions` -> `codex exec --dangerously-bypass-approvals-and-sandbox`

## Shared conventions

The harness keeps shared workflow files in `.agent-shared/` and exposes them at
tool-native paths:

- `.claude/skills -> ../.agent-shared/skills`
- `.agents/skills -> ../.agent-shared/skills`

Do not symlink files whose runtime contracts differ. Keep `CLAUDE.md` and
`AGENTS.md` as thin wrappers, and keep Claude agent markdown separate from Codex
agent TOML.

## Project kit

`bin/install-kit.sh <project-path>` installs both conventions:

- shared hooks in `.agent-shared/hooks`
- `.claude/hooks` and `.codex/hooks` symlinked to the shared hook directory on new installs
- Claude settings in `.claude/settings.json`
- Codex settings in `.codex/config.toml`
- Codex hooks in `.codex/hooks.json`
- Codex push guards in `.codex/rules/default.rules`
- Claude guidance in `CLAUDE.md`
- Codex guidance in `AGENTS.md`

Existing projects with real `.claude/hooks` directories are left intact; the
installer refreshes scripts in place and `bin/doctor.sh` warns that they are not
using the symlink layout.

## Dispatch receipts

Workers should write the typed delivery receipt to the neutral path when
available:

```text
.agent-state/claudex/result.json
```

For compatibility, `.claude/state/result.json` is still read as a fallback.

## Intake spawn

Set this in `policies.md` to open new user-task sessions in Codex:

```yaml
spawn_target: codex-desktop
```

`codex-desktop` opens the Codex app through `codex://new?prompt=...&path=...`
with the `$user-task <item>` prompt prefilled and the claudex repo selected.
It intentionally stops there; press Enter in the staged composer to start the
session.

For fully automatic Codex CLI spawning, use:

```yaml
spawn_target: codex-terminal
```

The existing `terminal` and `desktop` targets still start Claude sessions.
