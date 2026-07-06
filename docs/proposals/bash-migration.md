# Structured-core migration — bash stays the shell, data moves to Python

*Proposal, 2026-07-02. Status: designed, not started. Decision owner: user (language decided: Python 3 stdlib-only). Engine work — CEO-self, in-session; never dispatched (single-writer rule).*

## 1. Why (and why now)

`bin/` is ~4,470 lines of bash across 48 scripts. The *orchestration* half is healthy: thin process glue around `claude -p`, mkdir locks, append-only writers — exactly what bash is for, and guarded by 13 sandboxed test suites. The *data* half is not:

- **22 hand-rolled frontmatter parser reimplementations** (`grep -E '^key:' | awk '{print $2}'` variants). `dispatch_timeout_secs` alone is parsed in 4 scripts; `status:`, `session:`, `intake_mode`, `spawn_target` each in 2–3. Every copy is a chance to diverge on whitespace, indentation, or a `:` in a value.
- **4 awk state machines** extracting `## Directive` / `## Fix` / `## Goal` / acceptance-criteria sections (dispatch.sh:136–152, review.sh:129–133), each with its own sentinel-stripping quirks.
- **~565 lines of JSONL analytics** (dashboard-data, loop-audit, loop-score, quality-score, outcome-miner, portfolio-snapshot) built from jq pipelines.

The evidence this class of bash is where defects live is already in `maintenance/recurring-failures.md`: the unexpanded-`$SID` JSONL corruption, the hand-rolled JSON merge that produced invalid `settings.local.json`, the `jq '[ inputs ]'` first-event drop that bit quality-score.sh *from birth*, and the whole memory-sync parser saga (column-0 anchoring silently false-cleaning 5 of 6 projects). These are not bash-programmer errors; they are bash-shaped errors — no data structures, no parser, string surgery everywhere.

**This proposal deliberately revises claudex-core invariant §3.4** ("Type at the boundary, bash in the body… the backbone stays bash"): the *backbone* (orchestration, locks, event append) stays bash; the *body of anything that parses or aggregates structured data* moves to one typed tool. The daemon rejection stands untouched — everything below is invocation-based.

## 2. The tool: `bin/claudex-data`

One self-contained Python 3 file (stdlib only: `argparse`, `json`, `re`, `pathlib`), shebang `#!/usr/bin/env python3`, executable, no extension. Constraints it must satisfy:

- **Single file, zero deps, no build.** Test sandboxes copy `bin/` scripts into throwaway roots (`cp "$REPO"/bin/claudex* …` — the existing glob picks the new file up for free). No venv, no node_modules, nothing to install.
- **Batch per file, not per key.** One process per parsed file (`fm get FILE k1 k2 k3 --json`), never one per field. ~40 ms Python startup × a handful of calls per script run is noise against multi-minute dispatches.
- **Grows to ~2,000 lines max as a single file.** If Phase 2/3 pushes past that, revisit (module dir + `zipapp`, still one artifact) — don't pre-build the structure.
- Lives beside `bin/claudex`; the bash `claudex` wrapper may grow a `claudex data …` route, but `bin/` scripts call it directly via `$ROOT/bin/claudex-data`.

### CLI surface (Phase 1)

```
claudex-data fm get    <file> <key>...  [--json] [--required]
claudex-data fm set    <file> <key> <value> [<key> <value>...]
claudex-data md section <file> <name>   [--strip-sentinels] [--max-chars N]
claudex-data config get <key> [--default <v>] [--file policies.md]
```

- `fm get` — indent-tolerant, `metadata:`-nested aware, inline-array AND block-list aware, YAML-comment-stripping. **The parser encodes every lesson from the memory-sync saga** (recurring-failures "the parser must read the schema agents actually write"): it parses the constrained frontmatter dialect claudex + agents actually produce, documented in the file header, and *refuses* (loud stderr, rc 2) on constructs outside it rather than silently misreading. Missing key → empty stdout, rc 0 (matches current grep semantics at every call site); `--required` flips that to rc 1 for sites that should die.
- `fm set` — surgical single-key rewrite (leading frontmatter block only, indent + CR preserved, atomic temp-file + rename), replacing the sed edits in `claudex-set-status.sh` and friends. This kills the hand-rolled-text-surgery defect class on the write side too.
- `md section` — the one implementation of `## Section` extraction; `--strip-sentinels` handles the `none`/`pending` convention.
- `config get` — same fm engine pointed at `policies.md` (its keys are top-level scalars).

### Error contract

rc 0 = parsed (possibly empty value); rc 1 = file missing / `--required` miss; rc 2 = file exists but violates the documented dialect. rc 2 is the important one: today's greps *cannot* distinguish "key absent" from "key present but my regex missed it" — that ambiguity is the false-clean machine.

## 3. What stays bash — permanently

| Component | Why it stays |
|---|---|
| `dispatch.sh`, `review.sh`, `codex-*.sh`, `capture.sh`, `spawn-session.sh` | Orchestration: env scrubbing, process spawn, timeouts, traps. Bash's home turf; contracts unchanged. They *call* `claudex-data` instead of grep/awk. |
| `append.sh` + mkdir locks | Working, portable (macOS has no flock), tiny, tested. Locking stays bash; at most extract the idiom to `bin/lib/lock.sh` opportunistically. |
| `bin/lib/claude-auth.sh` | Env-prefix injection is inherently shell. |
| jq for one-off plucks | Extracting a field from a run envelope inline in an orchestration script is fine. What moves is *aggregation* (anything with `inputs`, `group_by`, multi-stage pipelines). |
| Hooks, notify.sh, install scripts | Trivial glue. |

## 4. Phases

Each phase is independently shippable, lands on a clean tree (two workstreams are currently uncommitted on `feat/board-meeting-self-backlog` — this starts after they land), and closes with a named mechanical check (loop-engineering law 2).

### Phase 0 — the tool itself (one session)
Build `bin/claudex-data` with `fm`/`md`/`config`; write `test/claudex-data.sh` (bash-driven like every other suite, so autonomy-canary picks it up; golden cases lifted from the real dialect: flat, `metadata:`-nested, block lists, comments, CRLF, missing keys — plus rc-2 refusal cases). `doctor.sh` gains a `python3 ≥ 3.9` check with a loud remediation message. Amend `docs/claudex-core.md` §3.4 wording. **No call site changes yet.**

### Phase 1 — replace the 22+4 sites (one session)
Swap every frontmatter grep and section awk in `bin/*.sh` for `claudex-data` calls, one script at a time. **Parity gate before each swap:** a throwaway differential run of old-idiom vs new-tool over the *live* ledger/registry/policies files (not just fixtures — the `parent:`-key lesson: green sandboxes hide real-data collisions); any diff is investigated before the swap lands. All 13 existing suites + canary green after each script. Close-out check: `grep -nE "grep -E '\^[a-z_]+:'" bin/*.sh` returns only allowlisted remnants.

### Phase 2 — analytics wholesale (one–two sessions)
Port the six JSONL aggregation scripts (`dashboard-data`, `loop-audit`, `loop-score`, `quality-score`, `outcome-miner`, `portfolio-snapshot`) into `claudex-data` subcommands. The bash script names survive as 2-line exec shims, so every caller (sweep skill, launchd, tests) is untouched. **Parity gate:** snapshot each script's output artifacts over the live `events.jsonl` before/after; byte-identical, or the diff is a *documented intentional* bugfix. Their existing suites (loop-audit 29, loop-score 21, outcome-miner 11, portfolio-snapshot 11 cases) run unmodified against the shims — that's the real regression net. This phase retires the `jq [inputs]` defect class outright.

### Phase 3 — Obsidian parser core (one session, highest risk, last)
`poll-obsidian.sh` (359 lines) keeps its orchestration shell (file iteration, lock awareness, vault-sync call) but its parsing *and rewriting* core — `claudex_fm`/`project_fm`, checkbox/callout extraction, `rewrite_callouts`' opener-flip surgery — moves to `claudex-data obsidian scan|consume` emitting/applying JSON. Rewrites are where sed surgery is scariest (user's vault is the data). Guards: the 28-case callout suite + 18-case vault-sync suite pass unmodified, plus new idempotence cases (consume twice = once).

### Explicit non-goals
No daemon (`claudexd` stays rejected). No rewrite of dispatch/review orchestration. No YAML library / full-YAML support — the constrained dialect is a feature. No new statuses, events, or contract changes riding along.

## 5. The ratchet (how bash stops growing back)

- **Rule (goes in `maintenance/recurring-failures.md` at Phase 1 close):** new structured-data parsing in `bin/*.sh` — frontmatter greps, section awks, multi-stage jq aggregations — is a defect; it goes in `claudex-data`. Bash gets process orchestration only.
- **Mechanical guard:** `claudex validate` gains a WARN that greps `bin/*.sh` for the banned idioms (frontmatter-grep pattern, `jq … inputs`) outside an allowlist file. Warn-not-fail: it's a ratchet, not a wall.
- Loop-registry entry (L3-meta) so `/sweep`'s audit sees the migration as a declared loop with close-out criteria per phase.

## 6. Risks

| Risk | Mitigation |
|---|---|
| Parser behavior drift vs 22 subtly-different greps | Per-site differential parity over live files (Phase 1 gate), not just fixtures. |
| `python3` missing/broken on a future machine | doctor.sh preflight; `claudex-data` is the *only* runtime dependency added, and every failure path dies loud (rc + stderr), never silent-empty. |
| Homebrew python major-version churn | stdlib-only + no version-sensitive features; CI-of-one is the test suites, run by canary on every autopilot edit. |
| Test sandboxes miss the new file | The common `cp bin/claudex*` glob catches it; Phase 0 audits the suites that copy explicit file lists. |
| Two uncommitted workstreams in the tree | Hard precondition: start on a clean tree after `feat/board-meeting-self-backlog` lands. |
| Single file bloats | 2,000-line revisit trigger (§2). |

## 7. What this deliberately does not buy

Rewriting working orchestration would spend risk for zero behavior change (prefer-simple-reliable). The win here is narrower and real: one tested parser instead of 22, one aggregation engine instead of six jq pipelines, rc-2 loudness instead of silent false-cleans — the exact defect classes the harness has actually paid for.
