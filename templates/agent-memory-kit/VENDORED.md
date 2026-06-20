# Vendored AgentMemory kit (pinned)

Source: git@github.com:hsyvy/AgentMemory.git
Commit: 0b6a59fdb80c4132077d1c2ebb1e23ab6afbbc5c
Vendored: 2026-06-20

Pinned copy of the AgentMemory reference kit, used by claudex's `install-kit.sh`
(scaffold + journal hook + MEMORY.md boot index + CLAUDE.md read protocol),
`doctor.sh` (autoMemoryDirectory), and `/sweep` (memory-sync). To update: re-copy
bin/ hooks/ templates/ from the source repo and bump the commit above. Do NOT
hand-edit — fix upstream in AgentMemory.

`bin/memory-sync.sh` is byte-identical to the upstream copy at the pinned commit
(verified 2026-06-20). `tests/` is claudex-local (a regression guard for the
vendored copy) and is intentionally NOT part of the vendored surface — the
canonical suite lives upstream in AgentMemory's `tests/`.

## Sync history

- **2026-06-20 — re-pinned `e9af39f` → `0b6a59f`.** Carries the `memory-sync.sh`
  frontmatter-parser fix: it now reads the `metadata:`-nested block-list schema
  agents actually write (indent-tolerant keys + block-list `tracks:` + the `[]`
  opt-out inline or as a block scalar + trailing `# comment` stripping), not only
  the canonical flat schema. The old parser silently reported a false "0 stale"
  for every block-nested file — it had been hiding real drift across 5 of 6
  managed projects. The fix was authored in claudex, upstreamed to AgentMemory
  (commits `3ca2b9a` + `0b6a59f`, claudex task T-0063), then this copy re-pinned —
  so the two are in sync, no fork. Canonical templates stay flat (still parsed).
