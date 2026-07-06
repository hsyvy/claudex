# claudex core — typed delivery contracts (v0.1 spec)

*Authored 2026-06-17 as the build spec for the "typed contracts on the existing backbone" direction (supersedes the `claudexd` resident-daemon proposal). This is engine design — CEO-self, in-session work; never dispatched to a project. Master design: [DESIGN.md](../DESIGN.md). This spec details §5 (delegation flow) and §9 (intake) and changes nothing about the native-minimalist spine.*

---

## 1. North star — what this buys the product

claudex's promise is **trustworthy, legible autonomous delegation**. Two gaps stand between today and that promise, and both are *contract* gaps, not missing machinery:

- **Trust.** A headless worker's "done" is a claim. Today `dispatch.sh` *infers* the outcome from Claude Code's run envelope (rc / `is_error` / `num_turns` / a QUESTIONS.md line-count delta). That inference is correct on the failure paths but blind on the success path — it cannot tell "shipped and verified" from "edited files, committed nothing" from "decided no change was needed." It always lands on `review` and leans on a human or the `verifier` agent to discover the truth from scratch.
- **Legibility.** The human thinks in *intents* ("the example-game task"), not in `T-0036`. The intent→task relationship exists (an inbox item owned by a session, spawning zero-or-many `T-NNNN`) but is implicit, so the system can't say "your request is 2 of 3 done, 1 blocked on a question."

claudex core closes both with **typed contracts**: a worker emits a structured **delivery receipt** declaring what it delivered; the control layer reconciles that receipt against the run envelope, writes a typed event, and regenerates every derived view from truth. User intents become first-class `U-NNNN` nodes over their `T-NNNN` children. Questions become first-class `Q-NNNN` objects.

The payoff is the product north star: **auto-mode becomes safe to trust** — the system auto-retries *retryable* failures, escalates only *terminal* ones and *blocking* questions, and never reports unverified work as done — and **the dashboard/notifications speak the user's language** about their intents.

## 2. Non-goals (explicitly out of scope for v0.1)

- **No resident daemon.** No `claudexd`, no launchd-supervised process, no always-on HTTP server. The control layer is invocation-based (CLI/library). Deferred work in §13.
- **No new orchestration engine.** We *evolve* `bin/` (`dispatch.sh`, `ledger-index.sh`, `task-new.sh`, `append.sh`), we do not replace them.
- **No status-vocabulary expansion.** We keep the 7 statuses that exist today (§6). Richer granularity rides as *fields*, not new states.
- **No dependency/DAG scheduler.** Sibling `T-NNNN` under a `U-NNNN` are independent until a real ordering need appears.
- **No trusting worker claims as truth.** Evidence in a receipt *accelerates* verification; it never substitutes for it (CLAUDE.md rule 3).

## 3. Design invariants

Every decision below follows from these:

1. **Envelope is liveness; the receipt is intent.** The run envelope decides whether the worker *lived and finished cleanly*. Only then is its self-reported receipt consulted to refine *what it delivered*. The receipt can never override a Tier-1 failure.
2. **Truth is observed, not claimed.** A clean receipt moves a task to `review`, not `done`. The `verifier` gate is unchanged; evidence just tells it where to look.
3. **Derived views are pure functions.** `ledger/INDEX.md` and `dashboard/data.json` are regenerated from task-file + event truth, never hand-synced. "Atomic" means *regenerate from truth in the same code path that wrote the truth* — not a distributed transaction.
4. **Type at the boundary, bash in the body.** Schema validation lives in a thin wrapper at the call site. `append.sh` stays content-agnostic; the backbone stays bash. *[Revised 2026-07-03 — docs/proposals/bash-migration.md: the **orchestration** backbone (dispatch/review/locks/append) stays bash, but the **data body** — frontmatter parsing, `## Section` extraction, JSONL aggregation — consolidates into the typed `bin/claudex-data` CLI. The daemon rejection (invariant 7) is unchanged.]*
5. **One writer per scope; scripts write truth.** The existing single-writer-per-scope locks and "scripts write state, the model curates" rule are preserved verbatim.
6. **Add fields, not states.** A richer outcome enum maps *down* onto the 7 statuses; the extra bits live in `outcome` / `retryable` / `evidence`.
7. **On-demand, not resident.** Anything that looks like it needs a daemon is first attempted as an on-demand `claudex serve` or an existing poller.
8. **Strict superset of today.** The resolution algorithm (§5) generalizes the current `dispatch.sh` classifier; absence of a receipt reproduces today's behavior exactly. M1 cannot regress a case that already works.

## 4. The delivery receipt

A worker that **lives and finishes** writes one receipt as its final act, to a path in the *project* repo:

```
.claude/state/result.json
```

```jsonc
{
  "schema": "claudex.receipt/v1",
  "session_id": "62600f8f-…",        // MUST equal the run's session id (staleness guard)
  "task": "T-0036",
  "outcome": "review_ready",          // see enum below — only outcomes a LIVING worker can self-report
  "summary": "Implemented safe-area fix and committed it.",
  "evidence": [
    { "kind": "commit", "value": "abc123" },
    { "kind": "test",   "command": "swift test", "exit_code": 0 },   // best-effort; see note
    { "kind": "pr",     "value": "https://github.com/…/pull/42" },
    { "kind": "file",   "path": "Assets/…/Splash.swift" }
  ],
  "questions": [                       // present iff outcome == blocked_needs_input
    { "text": "Generated art, or the existing logo only?", "blocking": true }
  ],
  "next_action": "run_review_gates"    // run_review_gates | await_answer | retry | none
}
```

**Receipt `outcome` enum** — *only* the outcomes a living worker can truthfully self-report:

| outcome | meaning |
|---|---|
| `review_ready` | code/artifacts landed; ready for the verification gate |
| `done_no_code` | ran, determined nothing needed to land (already-fixed, question answered in-repo) — still verified, lightly |
| `blocked_needs_input` | needs a human decision; `questions[]` is non-empty; stopped cleanly |
| `failed_retryable` | self-assessed transient/incomplete failure; safe to resume |
| `failed_terminal` | self-assessed unrecoverable failure (e.g. impossible directive) |

`no_run`, `timeout`, and `run_error` are **not** receipt outcomes — by definition a worker that didn't run, hung, or crashed cannot write a receipt. Those are the envelope's job (§5). This is the clean split the original spec muddied.

**Three non-negotiable rules for the receipt:**

- **Staleness guard.** `dispatch.sh` deletes `.claude/state/result.json` *before* launching the worker; combined with the per-project dispatch lock (no concurrent run writes the same project's receipt), a receipt present after the run necessarily belongs to *this* run. `session_id` is therefore an *optional* extra cross-check rather than a hard requirement — the resolver trusts a receipt that omits it and rejects only an explicit mismatch (a leaked/foreign file). This matters because a `claude -p` worker cannot reliably know its own session id; requiring it would silently discard every receipt. (A stale file from a prior run whose worker then 0-turn-bailed is caught by Tier 1 anyway — the receipt is never consulted on a non-clean run.)
- **Emission needs no fleet rollout.** `dispatch.sh` injects the receipt instruction into every run's system prompt (via `--append-system-prompt`), so receipts work on every project immediately, regardless of whether its committed `CLAUDE.md` has been updated. The template `CLAUDE.snippet.md` documents the convention for direct (non-dispatch) sessions.
- **Write-only producibility.** Writing the receipt is a `Write` (auto-accepted under `acceptEdits`), so it works without `bypassPermissions`. `evidence` entries that need Bash (a `test` exit code) are **best-effort** — a worker under `acceptEdits` that can't run tests omits them, and the verifier runs them. The receipt must never *depend* on Bash. (Defends against the documented "headless acceptEdits cannot run Bash" defect class.)
- **Gitignored.** `.claude/state/result.json` is transient run state; the project kit gitignores it so it never pollutes git status or the changelog hook.

## 5. Two-tier resolution (the heart)

After the worker returns, the control layer classifies the task. **Tier 1 (envelope) decides liveness and is terminal; Tier 2 (receipt) only refines a live-and-clean run.**

```
envelope = { rc, is_error, num_turns, session_id, … }   # from claude -p --output-format json

# ── Tier 1: liveness. A receipt cannot override these. ──
if rc == 124:                              → stalled   (reason: timeout)
elif num_turns missing or < 1:             → failed    (reason: no_run)     # 0-turn bail
elif is_error or rc != 0:                  → failed    (reason: run_error)  # session limit, 401, crash

# ── Tier 2: the run lived and finished clean → consult the receipt. ──
else:
    receipt = read(result.json) if receipt.session_id == envelope.session_id else None
    match receipt.outcome:
        None                  → review            (degraded: no receipt; + QUESTIONS.md-delta fallback → blocked-needs-input)
        blocked_needs_input   → blocked-needs-input   ; open Q-NNNN per question (§9)
        review_ready          → review            ; attach evidence to the task
        done_no_code          → review            ; attach evidence (verifier confirms "nothing landed" + reasoning — light pass)
        failed_retryable      → failed            (retryable: true)
        failed_terminal       → failed            (retryable: false)
        <unknown/invalid>     → review            (degraded: schema miss → treat as no receipt)
```

This is a **strict superset of [bin/dispatch.sh:187–207](../bin/dispatch.sh)** today: Tier 1 *is* the current classifier; the current `else → review` and QUESTIONS.md-delta become the `None` branch of Tier 2. We only *insert* receipt-consultation into the clean-run path. The defect "`/goal` 0-turn bail silently recorded as `review`" is structurally impossible here: a 0-turn run never reaches Tier 2.

Every resolution ends by (a) writing a typed `dispatch_finished` event carrying `outcome`, `status`, `reason`, `retryable`, and (b) regenerating the INDEX from truth (§7).

## 6. Status model

**The 7 statuses are unchanged.** Typed lifecycle = a *validated transition graph* + richer fields, not more states.

```
open ─▶ dispatched ─┬─▶ review ───┬─▶ done            (verify pass)
                    │             └─▶ dispatched      (verify fail → resume with fix)
                    ├─▶ blocked-needs-input ─▶ dispatched   (answer resumes)
                    ├─▶ stalled ─▶ dispatched          (re-dispatch/resume)
                    └─▶ failed ─▶ dispatched           (retry iff retryable & retries < max)
done = terminal
```

Carried fields (task frontmatter / event payload, **no new statuses**):

- `outcome:` — the last receipt outcome (or envelope reason: `timeout` / `no_run` / `run_error`).
- `retryable:` — `true|false`, set on `failed`. Drives auto-mode retry (§10) and the existing `max_retries_per_task` cap.
- `evidence:` — promoted from the receipt onto the task's `## Outcome` and the run record, so review and archive answer "what landed" without replay.

Transition validation lives in one new primitive, `claudex set-status <task> <status> [reason]`, which **replaces the raw `sed` in `dispatch.sh`'s `set_status`**: it rejects any edge not in the graph, appends a `status_changed` event, and triggers the INDEX regen. "Invalid transitions are rejected" becomes mechanism, cheaply.

## 7. Atomic state view

The mismatch class you most want gone ("task says `failed`, INDEX says `open`") has a one-line root cause: **`dispatch.sh` never calls `ledger-index.sh`.** `ledger-index.sh` is already idempotent and crash-safe (regenerates from all task files, `mv`s into place — [ledger-index.sh:31](../bin/ledger-index.sh)). `task-new.sh` calls it on create; the finish path does not.

**Fix:** every status write goes through `claudex set-status`, whose final step regenerates the INDEX from task-file truth. Because the regen is a pure function with an atomic `mv`, racing dispatches self-heal — each regens after its own write. A `ledger/`-scope lock around `{write task file → regen}` is *optional* hardening for strict ordering, acquired *after* the per-project dispatch lock (fixed order, no deadlock). Hardening `set_status` itself to tmp+rename (vs `sed -i`) is belt-and-suspenders.

**The dashboard is out of the atomic set.** `dashboard/data.json` is a 2-second read-only poll (DESIGN §2); eventually-consistent is correct there. Do not widen the lock to cover it.

## 8. Typed events

`append.sh` stays dumb (locked line-append — [append.sh:15](../bin/append.sh)). Typing is enforced by a new wrapper `claudex event <type> <task> <project> [k=v…]` that validates required fields per event type, serializes JSON-safely, then calls `append.sh`. Event types (superset of today):

```
task_created · dispatch_started · dispatch_resumed · dispatch_finished · run_usage
status_changed · question_opened · question_answered · usertask_created · usertask_status
```

This wrapper is the natural home for the receipt validator too — one small contract module is the *only* place a stricter tool (e.g. `check-jsonschema`) or a typed runtime earns its keep. The rest of the backbone stays bash. "Typed contracts" does **not** authorize a rewrite.

## 9. UserTask graph (`U-NNNN`) and Questions (`Q-NNNN`)

### UserTask

An inbox item *becomes* a `U-NNNN` — the unit of user intent, parent of its `T-NNNN`. **Storage is a ledger record** `ledger/usertasks/U-NNNN.json` (like `tasks/` and `questions/`, so it survives the inbox→processed move), `{id, source, title, status, children:[T-…], inbox, created, updated}`; the inbox file carries the `inbox` back-ref. Each task gains a **`usertask: U-NNNN`** back-reference — *not* `parent:`, which the officer layer (§6) already uses for task→task hierarchy (a collision real-data testing caught). Tasks without a `usertask:` are valid orphans. Allocation mirrors `task-new.sh` under a `usertask.lock`. **Minting happens at adoption** — an interactive `/user-task` session — never at capture, since a scheduled capture run may write only `inbox/` (single-writer rule). `claudex usertask new|link|status|set|show|list` manages the graph; `claudex validate` checks both directions of every link (no dangling child, no orphan back-ref).

**Status rollup (user decision: blocked wins).** With children, status is *derived* every time: all children `done` → `done`; else any `blocked-needs-input` → `needs_input`; else any `failed`/`stalled` → `failed`; else `in_progress`. With zero children, the independent state stands (`new`/`triaging`/`needs_input`/`dismissed`/`done`). This is what lets a notification say *"U-0017 — 2/3 done, one blocked on a question."*

**UserTask status is partly derived, partly independent:**

| U-status | source |
|---|---|
| `new` / `triaging` / `needs_input` / `dismissed` | independent (set before/without children — e.g. a question answered directly, zero children) |
| `in_progress` | derived: any child active |
| `blocked` | derived: any child `blocked-needs-input` |
| `done` | derived: all children `done` (or dismissed) |

The reduction is computed by `claudex usertask status` and during `/sweep`. This is what lets a notification say *"U-0017 — 2/3 done, T-0037 blocked on a question."*

### Questions

Replace the QUESTIONS.md line-count heuristic with first-class `Q-NNNN`:

```jsonc
{ "id": "Q-0036-1", "task": "T-0036", "session_id": "62600f8f-…",
  "text": "Generated art, or the existing logo only?", "status": "open",
  "answer": null }
```

- **`session_id` is mandatory** — answering resumes a *session* (`dispatch.sh --resume`), and that binding lives on the question, not just the task.
- **Source:** the receipt's `questions[]` (a `blocked_needs_input` outcome). `claudex question open` mints the `Q-NNNN`, sets the task `blocked-needs-input`, and notifies with the exact text.
- **Answer-routeback is unchanged:** the existing "answer \<id-fragment\>: …" through any capture channel (DESIGN §9) resolves the `Q-NNNN`, appends `question_answered`, and resumes the session via `claudex resume`.
- **Migration fallback:** keep the QUESTIONS.md-delta detection in Tier 2's `None` branch until a project is confirmed emitting receipts (§12).

## 10. Control surface (CLI / library)

`claudex` is a thin subcommand dispatcher over the evolved `bin/` — **not** a new binary, **not** a daemon:

```
claudex dispatch  <project> <task> [agent]            # evolved dispatch.sh: pre-clean receipt, two-tier resolve, regen INDEX
claudex resume    <project> <task> <session> <msg>
claudex set-status <task> <status> [reason]           # validated transition + event + INDEX regen   (§6/§7)
claudex event     <type> <task> <project> [k=v…]      # validated typed append                        (§8)
claudex render                                        # = ledger-index.sh
claudex usertask  new|link|status …                   # U-graph                                       (§9)
claudex question  open|answer …                        # Q-graph                                       (§9)
claudex validate                                       # schema-check receipts/events/frontmatter (sweep + CI)
# claudex serve   — PHASE 2, deferred (§13)
```

Auto-mode (DESIGN §9) becomes trustworthy on top of this: on `failed` + `retryable:true` and `retries < max`, the scheduler resumes automatically; on `failed_terminal`, `blocked-needs-input`, or a verify-fail it notifies and stops. The human only sees what genuinely needs them.

## 11. `claudex validate` — and its own worst failure

`validate` schema-checks every receipt, event, and task/usertask frontmatter; `/sweep` and any future CI run it. Per the memory-layer lesson — *a checking tool's worst bug is a silent false-negative* — `validate` must **fail loud** on schema drift, an unmatched `session_id`, a dangling `parent:`/`children:` link, or an out-of-graph status. It never silently passes a malformed contract.

## 12. Build sequence, milestones, acceptance

| M | Scope | Acceptance |
|---|---|---|
| **M0** | Schemas (receipt, event), the outcome→status map (§5/§6), `claudex validate` | `validate` greenlights the current ledger; no behavior change |
| **M1** | Receipt + two-tier resolution + INDEX-regen in `dispatch.sh` (the prize) | **the triplet** below, on one already-adopted pilot (example-game or AgentMemory) |
| **M2** | `claudex event` typed wrapper + `claudex set-status` validated transitions | every status write is a validated transition emitting a typed event |
| **M3** | Questions (`Q-NNNN`) + kit rollout (fleet) | a real `blocked_needs_input` round-trips: receipt → Q-NNNN → notify → phone answer → resume |
| **M4** | UserTask graph (`U-NNNN`) | a multi-task intent reports derived status; sweep validates links |

> **Build status (2026-06-18): M0–M4 built, committed, and wired into the live flow — the spec is fully implemented.** Receipt emission is live via dispatch system-prompt injection (no fleet rollout needed); `/user-task` mints + links the U-graph and rolls up status on close; `/sweep` runs `claudex validate` and recomputes U-rollups; `/inbox` routes `Q-NNNN` answers through `claudex question answer`. Regression guard: **`test/claudex-core.sh`** — 59 offline, sandboxed cases (no live-ledger/dispatch dependency), all green.

**M1 acceptance — the triplet** (this proves the typed state model; everything else is additive):

1. **Clean** — worker writes `{review_ready, evidence:[commit]}` → task `review`, evidence on `## Outcome`, INDEX shows `review`.
2. **Crashed** — worker hits a session limit before writing (the real [T-0045 run](../ledger/runs/T-0045-20260617T104602Z.json)) → no receipt → Tier 1 → `failed (run_error)`, INDEX shows `failed`.
3. **Stale** — run N writes a receipt; run N+1 0-turn-bails leaving N's file → `session_id` mismatch → ignored → Tier 1 → `failed (no_run)`.

## 13. Phase 2 — deferred, and probably smaller than it sounds

Only promote past one-shot CLI when a feature *cannot* be done on-demand:

- **Dashboard control actions** (retry/answer/archive) → an **on-demand `claudex serve`** (localhost-bound, token-gated) started when you open the dashboard. Note: these mutate claudex state from HTTP, which DESIGN §1 deliberately avoided — so `serve` must be the *single writer* while up, reusing the same locks, and the buttons just call the same `claudex` subcommands.
- **Phone answer-routeback** already works daemonless (capture pollers → inbox).
- **"Live" dashboard** is already covered by the 2s `data.json` poll.
- A **true resident daemon** is the last resort — justified only by push/WebSocket or control-while-no-session-is-open, and weighed against the once-already-rejected daemon (DESIGN §9) and the local-only decision (DESIGN decision 2).

## 14. Risk register (tied to documented defect classes)

| Risk / defect class | How this spec handles it |
|---|---|
| Headless `acceptEdits` cannot run Bash | Receipt is `Write`-only; Bash-dependent evidence is best-effort; verifier fills gaps |
| Transient infra ≠ code failure (session limit / 401 / timeout) | Tier 1 classifies as `failed`/`stalled` + `reason`; worker never wrote a receipt → two-tier handles it; `retryable` + `--resume` preserve work |
| `/goal` 0-turn bail recorded as `review` | 0-turn fails in Tier 1; a receipt can never reach Tier 2 to override it |
| Stale derived view (task vs INDEX) | INDEX regenerated from truth in the status-write path; pure-function + atomic `mv` self-heals races |
| Stale receipt mistaken for this run | pre-run delete + `session_id` match |
| Never dispatch to claudex itself | All of this is CEO-self in-session; only the kit/template flip touches projects, validated via one pilot dispatch |
| Checking tool's silent false-negative | `claudex validate` fails loud on any drift (§11) |
| Single-writer / HTTP mutation (phase 2) | `serve` is sole writer while up, reuses existing locks; deferred |
