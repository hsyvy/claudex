---
loop: L3-meta
status: active
cadence: monthly
max_open_age_days: 45
owner: ceo
kill_switch: "stop running bin/loop-score.sh"
---

# L3 — meta loop (monthly): loop-on-loops

Measures whether the loops themselves are net-positive — the factory spec §3
"meta-evaluation" gap. Without it, "self-improving" is asserted, not
demonstrated.

- **Stages:** sense (`bin/loop-score.sh` → `registry/loops.quality.json`:
  closure rate, median cycle latency, cost-per-closed-cycle, reversal rate;
  plus `loop-audit.sh`'s hardening ratio) → judge (CEO reads the trend in
  `/sweep` / a monthly pass) → propose (changes to the loops themselves: tune
  `autonomy_quality_floor`, widen/narrow `autonomy_pilot`, adjust a
  `max_open_age_days`, back off or retire a loop) → act (edit `policies.md` /
  `loops/*.md` in-session — engine prose, CEO-self).
- **Evidence:** `registry/loops.quality{,-history}.{json,jsonl}`, `loop_audit`
  events (open-loop counts over time — falling = the discipline works).
- **Closure:** each monthly pass ends in an explicit verdict: loops net-positive
  (no change), a concrete tuning edit, or an escalation to the user
  ("autonomous edits are being reverted more than kept — widen or kill?").
- **Anti-self-delusion:** every number here is script-derived from events other
  scripts wrote; the CEO judges trends but never authors the data.
