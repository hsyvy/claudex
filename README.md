# claudex

A "CEO" harness that orchestrates work across many local projects from a single
Claude Code session. It routes incoming tasks to the right project, dispatches
headless worker sessions to do the work, tracks everything in a ledger, and keeps
a curated memory of each project.

## Design

- `DESIGN.md` — full system design.
- `docs/claudex-core.md` — the core model (intents → tasks → dispatch).
- `docs/intake.md` — how external directives land as tasks.
- `docs/agent-memory.md` — the `.agent-memory/` substrate.
- `CLAUDE.md` — the operating instructions the CEO session runs under.

## Getting started

```sh
bin/seed-workspace.sh      # create the local operating-state dirs (one-time)
bin/doctor.sh              # rebuild local path map + sanity checks
bin/setup-auth-token.sh    # save a long-lived OAuth token for headless dispatch
```

Then open this directory in Claude Code — the session boots as the CEO.

## Privacy / operating state

The operator's live data — `ledger/`, `registry/`, `inbox/`, and
`.agent-memory/` — is **gitignored and never committed**. It holds one
operator's private project details. A fresh clone starts with empty workspace
dirs (seeded by `bin/seed-workspace.sh`); the engine, scripts, skills, and docs
are what's shared.
