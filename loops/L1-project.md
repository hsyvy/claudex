---
loop: L1-project
status: active
cadence: on-demand
max_open_age_days: 21
owner: ceo
kill_switch: "policies.md mode: off (board-meeting no-op) + autonomy: off (autopilot inert)"
---

# L1 — project loop (per-project, days)

The self-improving-factory spine (#1→#2→#3, docs/proposals/self-improving-factory.md).

- **Stages:** sense (`bin/quality-score.sh` scorecard + `.agent-memory/`
  evidence) → propose (`/board-meeting` → inert `status: proposed` inbox items)
  → gate (human promotion via `/inbox`, or `bin/autonomy-gate.sh` when
  `autonomy: on`) → act (`/autopilot` in-session for claudex; `bin/dispatch.sh`
  for managed projects) → verify (`bin/autonomy-canary.sh` / review gates) →
  learn (`.agent-memory/` curation, dossier notes).
- **Evidence:** `registry/<p>.quality{,-history}.{json,jsonl}`, `inbox/*.md`
  (`status: proposed`), `board_meeting` + `autonomy_run` events.
- **Closure:** a proposal is promoted (→ user task / ledger task → L0) or
  dismissed with a reason recorded in the item; an autonomy run ends
  `landed | reverted`.
- **Law-1 enforcement:** a `status: proposed` item older than
  `max_open_age_days` is an open loop — flagged only (auto-dismiss is itself an
  autonomy decision; see loop-engineering spec §5.3). A scorecard drop with no
  subsequent `board_meeting` run for that project is also an open loop: the
  sensor fired and nothing proposed.
- **Non-code projects:** closure for content projects (pahar-marketing,
  inboundos, clipforge) is honest only once the per-type rubric exists
  (spec §3 #5 — blocked on user taste); until then their L1 findings are
  advisory.
