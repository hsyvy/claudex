---
name: fusion
description: Multi-model deliberation primitive — panel → judge → synthesis. Fan one hard question out to an independent Claude + Codex (gpt-5.5) panel, have a fusion-judge compare them structurally, then synthesize the final answer yourself. Use when a question is high-stakes / irreversible, genuinely uncertain, or a "what am I missing" — where the cost of being wrong beats the cost of extra inference. Read-only: it yields a recommendation, never acts. `/fusion <question>` forces it; the CEO also fires it on its own judgment per the gate (§1).
---

# Fusion — multi-model deliberation

You are the CEO acting as the **outer model**: you decide whether to fuse, you orchestrate the panel, and you write the final answer from the judge's analysis. The bet is simple — different model families fail differently, so a panel + an independent compare catches blind spots a single model (or a same-model self-review) shares by construction. Fusion is **read-only deliberation**: it produces a recommendation or answer; any code change that follows still goes through `/delegate`.

## 1. When to fuse (the gate)
Subtlety and blast-radius, **not size** — the same instinct as the CTO planning panel (§2) and Codex review (§6). Fuse when ONE holds:
- **one-way door** — auth, secrets, schema/migration, release/submission, irreversible strategy or spend;
- **you'd otherwise guess** — you can't write crisp success criteria, or you see two valid approaches;
- **breadth + cross-check pays** — "what am I missing", compare/critique, research where being wrong is expensive.

Skip routine, reversible, obvious, or latency/cost-sensitive work: a fusion is 2 panel runs + a judge (+ a Codex challenge on one-way doors) — minutes and OpenAI spend. The gate is the real cost control.

Entry: an explicit `/fusion <question>` always fuses (the user pre-decided). Mid-task you fire it on your own judgment — no need to ask, exactly as you already trigger `codex-consult`/`codex-review` (read-only, CEO-judged). It is a TOOL you choose, never an always-on gate.

## 2. The panel — two independent COLD drafts (run concurrently)
Divergence is the value, not agreement. Do **not** write your own answer first — you would anchor, then judge your own work.
- **Claude leg** — spawn a subagent that drafts the question from scratch: `Plan` for a design / architecture / decision question, `Explore` for a survey / "what's out there" question. Both lack the Agent tool, so they are recursion-safe.
- **Script leg(s)** — run `bin/fusion.sh <project|-> <mode> -` with the question piped on stdin, launched with Bash `run_in_background: true` so it overlaps the Claude leg; it fans out every enabled `kind:script` panelist in the roster (Codex today) in one logged call and writes the combined envelope (§7). For a single Codex leg you can still call `bin/codex-consult.sh <project|-> <mode> -` directly. Pick the mode by intent: `plan` (planning), `brainstorm` (divergent options), or `raw` (general/research — for `raw`, prepend a one-line "you are an independent panelist; answer on the merits" frame to the body).
- **Context match** — a fusion about a managed project runs BOTH legs grounded in its repo: pass `<project>` to codex-consult (read-only sandbox) and point the Claude subagent at the project path. A repo-less strategy question uses `-` (Codex clean room) and a pure-reasoning Claude subagent.
- **Roster** — Claude + Codex today; more families slot in later (Phase 2 `fusion/panel.json`). 1–8 legs.

## 3. The judge
Spawn the `fusion-judge` subagent (independent context, recursion-safe). Feed it: the original question; both answers labeled neutrally (Panel A / Panel B + family); the `mode` (`deliberate` for a question, `review` for a diff); and — for a project fusion — the repo path. It returns the structured compare and **does not write the final answer**. For a cheap two-answer compare you MAY judge inline, but default to the subagent — it keeps your context clean and the judgment independent of your synthesis.

## 4. Synthesize — you, the outer model
Write the final answer from the judge's structure + the raw panel answers. **Winner per decision, never blend** (CTO §2): decompose into decisions; for each, take the best-justified call and name its source + why; never average two answers into mush. Sort the judge's `contradictions`:
- **CEO-resolvable** (you can justify a winner) → decide and record the reason.
- **user-only** (taste / priority / domain) → a clarifying question to the user.
- **A one-way-door disagreement always escalates to the user**, even with a leaning.

## 5. One-way-door rigor (high-stakes only)
After synthesis, when the decision is a one-way door:
- **Codex challenge cross-pass** — pipe your synthesized answer through `bin/codex-consult.sh <project|-> challenge -`; a different family attacks the *conclusion*, not just the inputs. Fold in anything it breaks; re-synthesize if it lands a real hit. This offsets the structural Claude weight (Claude panelist + Claude judge + Claude synthesizer).
- **Ground-truth check** — agreement isn't proof; correlated training fails together. Verify any load-bearing consensus claim against the real API / docs, not the panel's say-so.

## 6. Failure · recursion · cost
- **Graceful degradation** — ≥1 leg returns → proceed and say which leg failed (codex-consult reports `ok/error/timeout/empty`). Judge fails → judge inline from the raw answers. Both legs fail → hard error; fall back to a solo answer and say so plainly.
- **Recursion** — depth-1. Panelist subagents (`Plan`/`Explore`) have no Agent tool; `fusion-judge` has no Agent tool and no fusion skill; Codex runs read-only and can't re-enter. Never fuse inside a fusion.
- **Cost** — `CODEX_EFFORT=high` default; `xhigh` only for the hardest one-way doors. Keep fusion off trivial work (§1).

## 7. Run the script legs via the roster · capture
Run the scriptable legs through **`bin/fusion.sh <project|-> <mode> -`** (question on stdin): it reads `fusion/panel.json`, fans out every enabled `kind:script` leg concurrently (Codex today), aggregates per-leg `ok/error/timeout/empty`, and writes ONE **script-owned** `ledger/runs/fusion-*.md` envelope + `fusion_started/done` events; each leg also keeps its own `codex-consult-*.md`. You spawn the `kind:agent` Claude leg yourself via the Agent tool (the roster names it — `Plan`/`Explore`); `fusion.sh` does NOT, because the Agent-tool leg is context-richer than any headless `claude -p`. **Single-writer:** the envelope holds the *scriptable legs only* — record the `fusion-judge` verdict + your winner-per-decision synthesis on the driving task's `## Reviews` (with the run-file path) or to the user; never hand-edit the script-owned envelope (it is append-only truth). **Add a model family** = add a row to `fusion/panel.json` (+ a `*-consult.sh` mirroring `codex-consult.sh`); the `claude_headless` / `gemini` rows ship disabled.

## 8. Relationship to the CTO playbook
Fusion is the named generalization of two panels the CTO already runs: §2 (planning panel — `Plan` agent + `codex-consult`) is fusion in `plan` framing; §6 (review gate — `code-reviewer` + `security-reviewer` + `codex-review`) is fusion in `review` framing over a diff. Use this skill's vocabulary; the CTO sections remain the authority on WHEN in the dispatch lifecycle each fires.
