---
last_verified: 2026-06-17
source_commit: 27371b8cdc3f56055c4bacf8184f327969679a6f
tracks: []
owner: ceo
---

# Current state — claudex harness

## Status
Active thread = **the project-local memory layer** (AgentMemory / `.agent-memory/`). Built, dogfooded, wired into the harness (install-kit/doctor/sweep/cto consume the vendored kit), validated on a real project, and given a dedicated `memory-keeper` judge. claudex now self-hosts its own `.agent-memory/` (this).

## Active priorities
- **Roll out `.agent-memory/` to the remaining projects.** zavi-mac, clipforge, inboundos, dadiAI have migration tasks **T-0042–T-0045** — they FAILED on a Claude **session-limit** (transient) on 2026-06-17 and are reset to `open` for re-dispatch after the limit resets (~7pm Asia/Calcutta). Each already has a partial (idempotent) `.agent-memory/` from the aborted run. **Adopted so far:** reflect-arrow-out, AgentMemory, claudex.
- Open chips: `memory-sync` phantom-uncurated refinement (pending); `/goal` dispatch bug (DONE, `59ec310`).

## Recent changes
- Read path shipped (`27371b8`): `memory-init` installs a `MEMORY.md` boot index + a `## Project memory` block in `CLAUDE.md` → any agent self-loads `.agent-memory/`.
- Phase 3 engine (`a5b300a`): install-kit/doctor/sweep/cto consume the vendored kit (`templates/agent-memory-kit/`).
- `memory-keeper` judge added (`af93569`); dossier→in-repo write-back proven (`3f1f3cf`).

## Known blockers
- The 4 project migrations wait on the Claude session-limit reset (transient infra; re-dispatch after ~7pm IST).

## Start here
- Full design: `DESIGN.md` (read on demand). This `.agent-memory/` is the harness's **operational/codebase model**; `registry/` is managed-project memory; the global `~/.claude` profile is user/feedback memory (auto-loaded separately — claudex's `autoMemoryDirectory` is deliberately NOT repointed here, so this layer loads via `CLAUDE.md`).
- `maintenance/recurring-failures.md` — harness defect classes. **Read before changing `bin/`, skills, the kit, or the dispatch path.**
