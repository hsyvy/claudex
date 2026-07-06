# loops/ — the loop registry

Loop engineering (spec: `docs/proposals/loop-engineering.md`) treats every
self-improvement cycle as a first-class, declared, closed, measured artifact.
This directory is the **declaration** half; `bin/loop-audit.sh` (closure) and
`bin/loop-score.sh` (measurement) are the mechanical half.

## The three laws

1. **Every loop must close.** Each cycle ends `landed | dismissed-with-reason |
   escalated-to-human`. An artifact with no terminal state past its
   `max_open_age_days` is an **open loop** — a defect `bin/loop-audit.sh`
   surfaces, the way `claudex validate` surfaces ledger defects.
2. **Every loop must ratchet.** A cycle that fixes a defect must leave behind a
   mechanical check (a `test/*.sh` case, a `claudex validate` rule, a project
   test/lint entry) so the *class* can't reland — not just the instance.
   Convention: every class entry in `maintenance/recurring-failures.md` names
   its guard (`Guard: test/<name>.sh` / `claudex validate`); an entry without
   one is **ratchet debt**, counted by the audit's hardening ratio.
3. **Every loop is itself sensed.** `bin/loop-score.sh` derives closure rate,
   cycle latency, cost-per-closed-cycle, and reversal rate from
   `ledger/events.jsonl`. Scripts write these numbers (CLAUDE.md rule 5) — a
   loop never grades itself.

## Declaration schema

One file per loop, YAML frontmatter + prose:

```yaml
---
loop: L1-project          # id, matches the filename
status: active            # active | declared (designed, not yet built)
cadence: on-demand        # per-dispatch | on-demand | weekly | monthly
max_open_age_days: 14     # law-1 threshold loop-audit enforces on this loop's artifacts
owner: ceo                # who drives closure decisions
kill_switch: policies.md  # what turns the loop off
---
```

Prose body: stages (sense → propose → gate → act → verify → learn), the evidence
sources each stage reads, and the closure criterion. Keep each file short —
these are contracts, not essays.

## Editing rules

- Interactive CEO sessions only (single-writer rule 6); loops are engine prose
  like `policies.md`.
- `loop-audit.sh` reads `max_open_age_days` from these files — changing a number
  here changes what the audit flags, nothing else. The audit is flag-only; it
  never mutates, auto-dismisses, or closes anything.
