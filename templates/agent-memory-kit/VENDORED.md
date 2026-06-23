# Vendored AgentMemory kit (pinned)

Source: git@github.com:hsyvy/AgentMemory.git
Commit: 96fd50a (memory-sync --bump-to-head + vacuous-glob warning; AgentMemory T-0084)
Vendored: 2026-06-22

Pinned copy of the AgentMemory reference kit, used by claudex's `install-kit.sh`
(scaffold + journal hook + MEMORY.md boot index + CLAUDE.md read protocol),
`doctor.sh` (autoMemoryDirectory), and `/sweep` (memory-sync). To update: re-copy
bin/ hooks/ templates/ from the source repo and bump the commit above. Do NOT
hand-edit — fix upstream in AgentMemory.

`bin/memory-sync.sh` + `templates/` are byte-identical to the upstream copy at the
pinned commit (verified 2026-06-22, `diff -q` clean). `tests/` is claudex-local (a
regression guard for the vendored copy) and is intentionally NOT part of the
vendored surface — the canonical suite lives upstream in AgentMemory's `tests/`.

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

- **2026-06-22 — re-pinned `0b6a59f` → `96fd50a` (ergonomics fix, no fork).**
  `memory-sync.sh` gains `--bump-to-head [<file>...]` (re-stamps `source_commit`→HEAD
  + `last_verified`→today across all tracked curated files in one shot — kills the
  half-miss residual STALE) and a vacuous-glob WARNING (a `tracks` entry matching no
  path in history — bare labels / wrong prefixes — can never flag stale, so it's
  surfaced loudly). Plus `tracks`-are-pathspecs / `last_curated`-lives-in-current.md
  docs in the script header + `templates/`. Drove three rounds of STALE/retry friction
  on pahar-marketing (T-0078/T-0080). Report mode stays strictly read-only
  (`--bump-to-head` is the only writer). Authored in claudex, upstreamed to AgentMemory
  (commits `fce87a9`→`96fd50a`, claudex task T-0084, +18 canonical test cases → 34
  green), then this copy re-pinned — byte-identical, no fork. Gates: verifier VERIFIED ·
  code-reviewer PASS (claudex-side, byte-identical) · memory-keeper FRESH.
- **2026-06-20 — re-pinned `e9af39f` → `0b6a59f`.** Carries the `memory-sync.sh`
  frontmatter-parser fix: it now reads the `metadata:`-nested block-list schema
  agents actually write (indent-tolerant keys + block-list `tracks:` + the `[]`
  opt-out inline or as a block scalar + trailing `# comment` stripping), not only
  the canonical flat schema. The old parser silently reported a false "0 stale"
  for every block-nested file — it had been hiding real drift across 5 of 6
  managed projects. The fix was authored in claudex, upstreamed to AgentMemory
  (commits `3ca2b9a` + `0b6a59f`, claudex task T-0063), then this copy re-pinned —
  so the two are in sync, no fork. Canonical templates stay flat (still parsed).
