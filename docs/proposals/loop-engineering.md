# Feature Spec — Loop Engineering

Status: **IMPLEMENTED — #1/#2/#3 built 2026-07-02** (`loops/` registry + `bin/loop-audit.sh` + `bin/loop-score.sh` + ratchet convention, wired into `/sweep` step 5; suites `test/loop-audit.sh` 29/29 + `test/loop-score.sh` 21/21; #4 waits on cadence data, #5 on the user's non-code rubric) · Drafted 2026-07-02 · Builds on `docs/proposals/self-improving-factory.md` (the #1→#2→#3 spine, shipped 2026-06-29). Promotes that spec's §3 judge-identified gaps (meta-evaluation, termination/value floor, non-code rubrics) from "fold in later" to a first-class discipline.

---

## 0. Definition

**Loop engineering** is the practice of treating every self-improvement cycle in claudex as a first-class, *declared*, *closed*, and *measured* artifact — not an emergent behavior of skills that happen to feed each other.

The self-improving-factory spine built the loop's **organs**:

| Stage | Shipped artifact |
|---|---|
| Sense | `bin/quality-score.sh`, `memory-sync.sh`, `claudex validate`, `/sweep`, `events.jsonl` |
| Propose | `/board-meeting` (evidence-gated, inert `status: proposed`) |
| Gate | `bin/autonomy-gate.sh` (switch + pilot + blast-radius + spend + quality floor) |
| Act | `/autopilot` in-session lane · `bin/dispatch.sh` for managed projects |
| Verify | `bin/autonomy-canary.sh`, `verifier`, `/code-review` via `review.sh --role` |
| Learn | `.agent-memory/`, `recurring-failures.md`, dossiers |

Loop engineering is the **nervous system**: the guarantees that each cycle through those organs actually completes, leaves the system harder to regress, and is itself observed. Without it, "self-improving" is asserted, not demonstrated — the exact failure mode the fusion judge warned about (factory spec §3, "meta-evaluation").

## 1. The three laws

1. **Every loop must close.** Each cycle ends in exactly one terminal state: `landed | dismissed-with-reason | escalated-to-human`. An artifact with no terminal state — a stale `proposed` inbox item, a task parked in `review` past its max age, a scorecard drop nobody turned into a proposal — is an **open loop**: a defect, surfaced mechanically, the same way `claudex validate` surfaces ledger defects. (Live evidence: ~10 zavi-mac tasks have sat in `review` for weeks; nothing forces a decision.)
2. **Every loop must ratchet.** A cycle should shrink what *can* regress, not just fix an instance. This generalizes factory-spec #5 (recurring-failure → mechanical check) from one roadmap item into the *exit criterion of every loop*: a loop that fixes a bug but leaves behind no test / lint / `validate` rule closed the instance, not the class. The floor only ever rises.
3. **Every loop is itself sensed.** A meta-loop measures each loop's closure rate, cycle latency, cost-per-closed-cycle, and reversal rate. Scripts write these numbers (CLAUDE.md rule 5: scripts write truth) — a loop can never grade itself, mirroring the quality-scorecard anti-gaming stance.

## 2. Loop taxonomy — four timescales

- **L0 — Inner loop** (per-dispatch, minutes–hours): dispatch → delivery receipt → review gate → `## Fix` fresh re-dispatch → verify → done. **Already built and typed** (claudex core M0–M4). Gap: `review`-status decay — no forced closure (law 1).
- **L1 — Project loop** (per-project, days): scorecard → `/board-meeting` → human promotion or `/autopilot` → canary → memory writeback. **Built** as of the #1→#3 spine; closure and ratcheting are unenforced.
- **L2 — Portfolio loop** (weekly): cross-project prioritizer + `/connect` grants (factory spec #6, unbuilt). Ranks which project's L1 deserves the next dollar; owns the **termination / value floor** so mature projects stop generating busywork.
- **L3 — Meta loop** (monthly): loop-on-loops. Did autonomous edits stick or get human-reverted? Is cost-per-accepted-improvement falling? Is the never-regress set growing? Output: proposals *about the loops themselves* — tune `autonomy_quality_floor`, widen/narrow `autonomy_pilot`, back off or retire a loop that isn't paying.

## 3. Build sequence

`S/M/L` = rough build cost. All items are read-only or prose except where noted; nothing touches the autonomy switch, the single-writer rules, or adds trust surface.

### #1 — `loops/` registry + `bin/loop-audit.sh` (make law 1 mechanical) · **S**

Declare each loop in `loops/<name>.md` (small YAML frontmatter + prose): stages, evidence sources, cadence, closure criterion, `max_open_age_days`, kill switch, owner. Seed with the four loops in §2.

`bin/loop-audit.sh` — read-only sibling of `claudex validate` — scans for open loops:

- `inbox/` items `status: proposed` older than `max_open_age_days` with no promote/dismiss decision;
- ledger tasks in `review` past max age (L0 decay);
- a scorecard drop (`registry/<p>.quality-history.jsonl` trend) with no matching `board_meeting` proposal;
- a ≥2-occurrence class in `recurring-failures.md` with no named mechanical check (feeds #2 below).

Wire into `/sweep` as a step. Output is a report + `loop_audit` event; it never mutates anything (fits rule 6 — audit reads, humans/owned-sessions decide).

### #2 — The ratchet check (factory #5, generalized) · **M, incremental**

At every loop close-out, the gate asks: **"what mechanical check now prevents this class?"** For claudex: a `test/*.sh` case or a `claudex validate` rule. For managed projects: a test/lint entry named in the dossier contract (the deferred factory-#2 "contract" half lands here). `loop-audit.sh` tracks the **hardening ratio** (classes-with-checks ÷ classes-seen) so law 2 is a number, not a vibe. Incremental: enforce on new closes first; backfill the existing `recurring-failures.md` classes as candidates via `/board-meeting`.

### #3 — `bin/loop-score.sh` (the L3 sensor) · **S**

Derives per-loop metrics from `events.jsonl` — which already carries `board_meeting`, `autonomy_run`, `review_run`, `task_*` events — into gitignored `registry/loops.quality.{json,-history.jsonl}` (same pattern as `quality-score.sh`: honest raw metrics, no composite score, script-written):

- **closure rate** — cycles reaching a terminal state ÷ cycles started;
- **median cycle latency** — propose → terminal;
- **cost per closed cycle** — from `runs/` cost records;
- **reversal rate** — auto-reverts (canary) + human reverts of autonomous merges (the factory §3 "meta-evaluation" gap, now measured).

### #4 — Termination / value floor (cheap half of factory #6) · **M**

Before the full portfolio prioritizer: back off a project's `/board-meeting` cadence when its last K proposals were all dismissed, or its scorecard is stable-high. Prevents the infinite-low-value-busywork failure mode the judge flagged. Cadence state lives in the project's `loops/` entry or dossier frontmatter; the full impact×confidence÷effort prioritizer remains factory #6.

### #5 — Per-project-type rubrics (non-code "sense") · **user-taste gate**

For content/marketing projects (pahar-marketing, inboundos, clipforge) "tests pass + changelog" is meaningless — their L1 loop cannot close honestly until "awesome" is defined per type (factory spec §5.1, still open). The cmo brand-consistency / claim-safety gate is the marketing analog of CI; needs the user's definition before build. **Blocked on the user, not on code.**

## 4. Recommended sequencing

Build **#1 → #3 → #2** first: the audit makes open loops visible, the score proves (or disproves) net-positivity, the ratchet makes progress permanent. #4 rides once L2 cadence data exists; #5 waits on sign-off decision 1.

**Pilot on claudex itself** — same rationale as the factory spec: lowest stakes, every rough edge felt first-hand, and the one repo interactive sessions may edit directly.

**One-sentence version:** the factory spine built the loop's organs; loop engineering makes each loop **declared** (registry), **forced-closed** (audit in `/sweep`), **ratcheting** (mechanical-check exit criterion), and **measured** (loop-score) — so "self-improving" becomes something `loop-audit.sh` can prove rather than something the CEO asserts.

## 5. Open decisions for sign-off

1. **Non-code "awesome" definition** — same open question as factory §5.1; gates #5 (and honest L1 closure for ~5 of 13 projects).
2. **`review`-status max age** — law 1 needs a number for L0 decay (suggest 14 days → `loop-audit` flags → human decides close/re-dispatch/archive).
3. **Stale-proposal policy** — when a `proposed` inbox item exceeds `max_open_age_days`: auto-dismiss-with-reason, or flag-only? (Recommend flag-only first; auto-dismiss is itself an autonomy decision.)
4. **First build to green-light** — recommend #1 (`loops/` registry + `loop-audit.sh`) wired into `/sweep`.
