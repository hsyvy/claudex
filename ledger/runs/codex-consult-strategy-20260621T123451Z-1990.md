# Codex consult (raw) — -

- mode: raw   project: -   model: gpt-5.5   effort: high   rc: 0   status: ok
- ts: 2026-06-21T12:34:51Z

## Prompt body

You are an independent panelist on a multi-model design panel. Answer the decision below ON ITS MERITS — give a clear recommendation, your reasoning, the single key trade-off, and the one thing you are LEAST sure about. Be terse and concrete. Do NOT write code; this is a design recommendation only.

CONTEXT — "claudex" is a CEO orchestration harness. The CEO is a persistent, interactive Claude session (the "outer model"). It can spawn Claude subagents ONLY via its in-session Agent tool (e.g. Plan/Explore agents). Shell scripts cannot use that tool; a script can instead spawn a headless `claude -p` worker in read-only plan mode (as bin/review.sh already does). A separate script, bin/codex-consult.sh, runs an OpenAI Codex (gpt-5.5) panelist read-only and logs it to ledger/runs/ + an events file.

We just shipped "Fusion" Phase 1: a /fusion skill + a fusion-judge subagent. A fusion = panel (a fresh Claude subagent via the Agent tool, run concurrently with a Codex run via codex-consult.sh) -> the fusion-judge does a structured compare -> the CEO synthesizes a winner-per-decision final answer.

DECISION (Phase 2): We want a bin/fusion.sh script plus a data-driven fusion/panel.json roster, so the panel is configurable and more model families can be added later. How should bin/fusion.sh divide responsibility for running the PANEL?

  Option A — fusion.sh runs the FULL panel itself, including the Claude leg via a headless `claude -p`. The whole fusion becomes one self-contained, logged, reproducible script that can also run headless/cron. Downside: that Claude leg is context-poor (no CEO context or skills), and the script may duplicate the Phase-1 /fusion skill logic.

  Option B — fusion.sh runs ONLY the scriptable non-Claude legs (Codex now, Gemini/etc. later) and leaves the Claude leg to the live CEO session's Agent tool; the CEO stitches the script output together with its Agent-tool Claude answer and the judge. Richer Claude leg and a single source of truth in the skill — but the fusion is not one self-contained script and cannot run fully headless.

Weigh: logging/reproducibility, cost, per-leg context richness, recursion safety, headless/cron usability, and avoiding two divergent code paths (skill vs script). Recommend A, B, or a specific hybrid, and justify.

## Codex answer

Recommend: **Hybrid, defaulting to B.**

Make `bin/fusion.sh` the **scriptable-leg runner** driven by `fusion/panel.json`: Codex now, Gemini/etc. later. The live `/fusion` skill remains the orchestration source of truth: it starts the rich Claude Agent-tool leg, invokes `fusion.sh` for non-Claude legs, runs `fusion-judge`, then synthesizes.

Add an explicit optional **headless profile** in `panel.json` where Claude can be represented by `claude -p`, but treat it as a different, lower-context leg, e.g. `claude_headless`, not as equivalent to the CEO Agent-tool Claude leg.

Reasoning:
- Preserves the strongest Claude answer: CEO context, skill context, and Agent-tool semantics.
- Avoids duplicating Phase-1 orchestration and judge logic in shell.
- Keeps recursion safer: scripts do not pretend to spawn in-session agents.
- Still supports cron/headless, but honestly: headless fusion is a different mode with different quality guarantees.
- Logging stays good if `fusion.sh` emits normalized per-leg artifacts and `/fusion` logs the combined run.

Single key trade-off: **you lose one fully self-contained canonical script path in exchange for keeping the interactive fusion path higher-quality and non-duplicated.**

Least sure about: whether headless/cron is important enough operationally to justify first-class support now, versus leaving `claude_headless` as a later profile once real demand appears.
