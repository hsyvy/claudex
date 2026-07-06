---
loop: L2-portfolio
status: declared
cadence: weekly
max_open_age_days: 30
owner: ceo
kill_switch: "policies.md mode: off"
---

# L2 — portfolio loop (weekly) — DECLARED, not yet built

Ranks which project's L1 loop deserves the next dollar; owns termination.

- **Stages (design):** sense (`bin/portfolio-snapshot.sh` → north star + spend +
  idle days) → prioritize (impact × confidence ÷ effort × risk × strategic-fit —
  factory spec #6, unbuilt) → allocate (focus the next `/board-meeting` /
  dispatch budget) → learn (back off cadence).
- **Built today:** the sensor only (`registry/portfolio.json`, surfaced in
  `/sweep` step 5).
- **Termination / value floor (loop-engineering #4):** a project whose last K
  proposals were all dismissed, or whose scorecard is stable-high, gets its
  board-meeting cadence backed off — prevents infinite low-value busywork.
  Cadence state will live in the dossier frontmatter when built.
- **Closure:** each weekly pass ends with an explicit allocation (or an explicit
  "no change"), recorded in the sweep report.
- **`/connect` memory grants** (DESIGN §7, unbuilt) belong to this loop: cross-
  project read-only `.agent-memory/` visibility feeds better portfolio-level
  proposals.
