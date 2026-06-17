---
last_verified: 2026-06-17
source_commit: 27371b8cdc3f56055c4bacf8184f327969679a6f
tracks: []
owner: agent
---

# Project memory — boot index

Start here, then read only what the task needs (this file is the eager index; everything else is lazy).

- **State / what's happening now** → `_index/current.md`
- **What to read for THIS task** → `_index/task-routing.md` (route by task type)
- **Recurring defect classes — read before any change** → `maintenance/recurring-failures.md` (if present; `maintenance/` is grown on demand)
- **Full map of this memory** → `_index/map.md`
- The journal (`journal/*.jsonl`) is written automatically by a hook — never hand-edit it.

After meaningful work, update the curated files for any durable fact you introduced and bump their `last_verified`/`source_commit`.
