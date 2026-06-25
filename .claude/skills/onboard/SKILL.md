---
name: onboard
description: Register an existing project with the claudex harness — create its dossier, INDEX row, and install the project kit (hooks, settings, conventions). Use when the user wants claudex to manage a project, e.g. "/onboard inkdrop" or "manage my gstack project".
---

# Onboard a project

Argument: project name (a directory under ~/Projects) or an absolute path.

1. Resolve the path: the absolute path the user gave, else `~/Projects/<name>` (`paths.local.json` only covers already-registered projects, so don't look there). Ensure it's a git repo — the kit's changelog/verification model and `doctor.sh`'s path map both need `.git`: if it's already a repo, proceed; if it's an empty/brand-new dir, `git init -b main`; if it's a **non-empty** non-repo, pause and confirm with the user before `git init -b main` (don't silently init over existing files — `install-kit.sh`'s baseline commit in step 6 will stage everything already there). Then capture `git remote get-url origin` (or `no-remote`).
2. Scout the project briefly (use the `scout` subagent for anything large): purpose, stack, structure, existing `.claude/agents` and skills. Keep it to what fits a dossier.
3. Ask the user two things if not obvious: the one-line purpose, and the `permission_mode` for dispatches (`acceptEdits` default, `bypassPermissions` for fully trusted projects). Optionally a `model:` pin for dispatched sessions — leave empty for the CLI's default model.
4. Write `registry/<name>.md`:

```markdown
---
remote: <remote-url>
default_path: ~/Projects/<name>
permission_mode: acceptEdits
model:
---
# <name>

## Purpose
<one paragraph>

## Structure
<key dirs/files, stack — max 10 lines>

## Agents
<roster of .claude/agents, or "none yet">

## Skills
<roster, or "none yet">

## Memory links
none

## Routing notes
<empty; newest-first, max 30 lines>
```

5. Add one row to `registry/INDEX.md` (remove the "No projects onboarded" placeholder when adding the first row).
6. Confirm with the user, then run `bin/install-kit.sh <path>` to install hooks/settings/conventions into the project. For an existing repo, tell them to commit the kit; for a brand-new repo (no commits yet) `install-kit.sh` makes the baseline commit itself (kit included), so there's nothing more to commit.
7. Run `bin/doctor.sh` to refresh `paths.local.json`.
