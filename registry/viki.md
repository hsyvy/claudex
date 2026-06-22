---
remote: no-remote
default_path: ~/Projects/viki
permission_mode: bypassPermissions
model:
---
# viki

## Purpose
Personal, local-first, terminal-CLI knowledge-base agent (single user). You feed it
raw knowledge as text or a link; it stores, organizes, critically verifies (trusted
sources only), and teaches it back. You ask it anything; it answers from the markdown
KB first, falls back to the verified internet on a miss, and saves what it learns.
Knowledge is plain markdown on disk in a git repo the user owns; organization is fully
agent-managed. Built on the Claude Agent SDK (TypeScript).

## Structure
- `DESIGN.md` — authoritative v1 spec (architecture, KB layout, ingest/retrieve
  pipelines, verification model, failure modes, operational must-haves, phased plan).
- `README.md`, `.gitignore` (doubles as the secrets guard).
- Stack: TypeScript/ESM · Claude Agent SDK (isolated behind `src/agent/`, not wired
  until Phase 2) · `commander` CLI · `smol-toml` config · `zod` frontmatter (Phase 1) ·
  `vitest`. KB = flat markdown notes + `topics/` MOC hubs + `sources/` raw capture,
  git-backed, auto-committed per mutation (allowlist staging — NEVER `git add -A`).
- `src/`: `cli.ts` (verbs) · `config.ts` (env-only secrets, pattern guard) · `init.ts`
  (`viki init`) · `kb/` (note contract/zod, `kb_read`/`kb_write`, `commitKb` allowlist,
  `.viki/lock`, atomic write, `reindex`, soft-delete) · `agent/index.ts` (seam).
  `.agent-memory/` is live in-repo — read it (not this dossier) for deep code/defect detail.
- Status: **Phases 0–1 done** (scaffold + KB store; 53 tests green; `archive/T-0070`,
  `archive/T-0076`). **Phase 2 next** (Ingest — the heart: `fetch_url`, source capture,
  dedup, verification §5, conflicts, `viki add`; full rigor + Codex).

## Agents
none yet

## Skills
none yet

## Memory links
- [[dispatch-acceptedits-cant-bash]] — why this project runs `bypassPermissions`
  (entire build is Bash-heavy: npm/tsc/vitest/git).
- [[verify-deliverable-content-and-behavior]] — done = the CLI actually runs the loop,
  not just `tsc` passing.
- [[prefer-simple-reliable]] — owner steer: v1 verification stays lightweight; defer
  the heavy trust machinery (see DESIGN.md §5).
- [[agent-memory-kit-last-curated-marker]] — memory-update directives must put
  `last_curated:` in `_index/current.md` or memory-keeper bounces STALE.

## Routing notes
- 2026-06-22 — **Phase 1 (T-0076) done**, KB store + note contract, 53 tests; gates all clean
  (verifier/code/security PASS, memory FRESH). **Dispatch was REAPED by the harness ~15 min in**
  (background-task kill) after committing code+tests, before the memory finalize → recovered by
  resuming DETACHED (nohup). LESSON: dispatch long viki phases DETACHED from the start, not via
  `run_in_background` (see [[unity-dispatch-cold-run-timeout]] — it's not Unity-specific). **3 minors
  CARRIED to Phase 2 as binding hardening:** `resolveNotePath` path-containment (resolved path must
  stay under `notes/`); `commitKb` explicit-file staging / pre-commit secret scan (it stages whole
  dirs → a non-standard-named secret in `notes/` can slip the `.gitignore` backstop); atomic
  temp-name uniqueness (pid+path.length collides under batched ingest writes). Cost ≈ $7–8 (resume
  $2.92 logged; the reaped run's usage line was lost).
- 2026-06-21 — **Phase 0 (T-0070) done**, $9.11 / 3 runs. Security gate caught + fixed 2 REAL
  secret-leak blockers (init `git add -A` committed pre-existing secrets; `assertNoSecrets`
  denylist too narrow) → now allowlist staging + pattern-based secret guard; in-repo defect class
  in `.agent-memory/maintenance/recurring-failures.md`. A memory-marker gotcha cost an extra run
  (`last_curated` must live in `_index/current.md`, not `MEMORY.md`) → [[agent-memory-kit-last-curated-marker]];
  put it in `current.md` in future memory-update directives. Verification realities: `npm run build` +
  `npm test` (vitest) are the runners; a planted-secret smoke is the `init`-safety check.
- 2026-06-21 — Created via `/fusion` design synthesis (Claude `Plan` + Codex gpt-5.5
  panel → fusion-judge → CEO synthesis). Run-record:
  `ledger/runs/fusion-strategy-20260621T135635Z-13041.md`. Locked decisions: TS
  runtime, single-user local CLI, markdown+git KB, lightweight v1 verification,
  embeddings deferred (seam only). v1 build is phased 0–5 (DESIGN.md §10); decompose
  + dispatch via CTO. First dispatch = Phase 0 scaffold.
