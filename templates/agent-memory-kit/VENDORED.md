# Vendored AgentMemory kit (pinned)

Source: git@github.com:hsyvy/AgentMemory.git
Commit: 0b6a59fdb80c4132077d1c2ebb1e23ab6afbbc5c
Vendored: 2026-06-20

Pinned copy of the AgentMemory reference kit, used by claudex's `install-kit.sh`
(scaffold + journal hook + MEMORY.md boot index + CLAUDE.md read protocol),
`doctor.sh` (autoMemoryDirectory), and `/sweep` (memory-sync). To update: re-copy
bin/ hooks/ templates/ from the source repo and bump the commit above. Do NOT
hand-edit — fix upstream in AgentMemory.

> ⚠️ **AHEAD OF THE PIN (do not blindly re-vendor).** As of 2026-06-22 `bin/memory-sync.sh`
> + a couple of `templates/` carry a claudex-authored ergonomics improvement that is
> **not yet upstreamed** to AgentMemory `0b6a59f` (`--bump-to-head` re-stamper +
> vacuous-glob warning + `tracks`/`last_curated` doc). Re-copying from upstream now
> would CLOBBER it. Propagate to AgentMemory + re-pin FIRST (T-0063 pattern), then
> the byte-identical invariant below holds again.

`bin/memory-sync.sh` is byte-identical to the upstream copy at the pinned commit
(verified 2026-06-20; **diverged 2026-06-22, see banner above**). `tests/` is
claudex-local (a regression guard for the vendored copy) and is intentionally NOT
part of the vendored surface — the canonical suite lives upstream in AgentMemory's
`tests/`.

## Frontmatter contract (for curated `.agent-memory/*.md`)

- **`tracks:` are git pathspecs** — repo-root-relative path globs (`src/**`, `bin/`,
  `Makefile`), NOT bare labels (`content`, `marketing`). They feed
  `git log <source_commit>..HEAD -- <tracks>`; an entry that matches no path makes
  staleness silently vacuous, so `memory-sync` now WARNS on it.
- **`last_curated:` lives ONLY in `_index/current.md`** — `memory-sync` reads the
  uncurated-work baseline from that one file's frontmatter; a marker put in
  `MEMORY.md` (or elsewhere) is ignored and the project reads as perpetually stale.
- **`source_commit:` + `last_verified:`** are bumped together as a pair;
  `memory-sync.sh <repo> --bump-to-head` re-stamps every tracked curated file (or the
  named ones) to HEAD in one shot so a curation round can't half-miss one.

## Sync history

- **2026-06-22 — claudex-side ergonomics fix (NOT yet upstreamed).** `memory-sync.sh`
  gains `--bump-to-head [<file>...]` (re-stamps `source_commit`→HEAD + `last_verified`
  →today across all tracked curated files in one shot — kills the half-miss residual
  STALE) and a vacuous-glob WARNING (a `tracks` entry matching no path in history —
  bare labels / wrong prefixes — can never flag stale, so it's surfaced loudly). Plus
  `tracks`-are-pathspecs / `last_curated`-lives-in-current.md docs in the script header
  + `templates/`. Drove three rounds of STALE/retry friction on pahar-marketing (tasks
  T-0078/T-0080). Report mode stays strictly read-only (`--bump-to-head` is the only
  writer). Verified: claudex `memory-sync-frontmatter.sh` + `memory-sync-bump.sh` green,
  canonical AgentMemory `test-memory-sync.sh` 16/16, scratch-project before/after.
  **Pending:** propagate to AgentMemory (+ its `tests/`) and re-pin (T-0063 pattern).
- **2026-06-20 — re-pinned `e9af39f` → `0b6a59f`.** Carries the `memory-sync.sh`
  frontmatter-parser fix: it now reads the `metadata:`-nested block-list schema
  agents actually write (indent-tolerant keys + block-list `tracks:` + the `[]`
  opt-out inline or as a block scalar + trailing `# comment` stripping), not only
  the canonical flat schema. The old parser silently reported a false "0 stale"
  for every block-nested file — it had been hiding real drift across 5 of 6
  managed projects. The fix was authored in claudex, upstreamed to AgentMemory
  (commits `3ca2b9a` + `0b6a59f`, claudex task T-0063), then this copy re-pinned —
  so the two are in sync, no fork. Canonical templates stay flat (still parsed).
