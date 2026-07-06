---
loop: L0-inner
status: active
cadence: per-dispatch
max_open_age_days: 14
owner: ceo
kill_switch: "don't dispatch"
---

# L0 — inner loop (per-dispatch, minutes–hours)

The typed delivery cycle built by claudex core (docs/claudex-core.md).

- **Stages:** dispatch (`bin/dispatch.sh`) → delivery receipt → review gate
  (`bin/review.sh --role` + `codex-review.sh`) → `## Fix` fresh re-dispatch if
  FAIL → verify (`verifier`, `bin/auto-close-check.sh`) → done + memory
  writeback.
- **Evidence:** `ledger/events.jsonl` (`dispatch_*`, `review_run`,
  `status_changed`), task file `## Reviews`/`## Outcome`, target repo git log +
  `CHANGELOG.agent.md`.
- **Closure:** task reaches `done` (landed), `failed` with a recorded reason
  (dismissed), or `blocked-needs-input` surfaced to the user (escalated).
- **Law-1 enforcement:** a task sitting in `review` longer than
  `max_open_age_days` (age from its last `status_changed → review` event) is an
  open loop — `loop-audit.sh` flags it; the human decision is
  close / re-dispatch / archive, made in `/sweep`.
- **Ratchet:** at close-out, a task that fixed a defect records the mechanical
  check that now prevents the class (see `loops/README.md` law 2).
