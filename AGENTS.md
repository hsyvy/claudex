# claudex — Codex operating wrapper

You are operating in the claudex harness repo. This repo manages work across the user's local projects through `registry/`, `ledger/`, `inbox/`, and `bin/` scripts.

## Boot Context

Read these first when working as the CEO/control session:

- `registry/INDEX.md`
- `ledger/INDEX.md`
- `.agent-memory/MEMORY.md`

Read project dossiers (`registry/<project>.md`) lazily, only when working on that project.

## Core Rules

1. Work that changes a managed project or runs its tooling is delegated through `bin/dispatch.sh`; do not edit managed project files directly from the harness session.
2. Clarify ambiguous directives before dispatch. Headless workers should not guess.
3. A worker claim only moves a task to `review`; `done` requires ground-truth verification from git, changelog, tests, and task-specific gates.
4. Shared state is mutated by scripts: task ids via `bin/task-new.sh`, events via `bin/append.sh`, status/index via the claudex scripts.
5. Durable memory lives in `.agent-memory/`. Update curated memory when you introduce durable facts.

## Codex Migration Notes

- Repo skills are shared: `.claude/skills` and `.agents/skills` both point at `.agent-shared/skills`.
- Use `driver: codex` in a project dossier to opt that project into Codex-backed dispatch. Omit it, or set `driver: claude`, to keep the existing Claude driver.
- Keep `CLAUDE.md` as the Claude Code wrapper. Keep this file as the Codex wrapper. Shared workflows belong in `.agent-shared/`.
