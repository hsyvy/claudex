## claudex conventions (managed project)

This project is managed by the claudex harness (`~/Projects/claudex`).

- If you need a human decision mid-task, do not guess. Write the exact question to the delivery receipt with `outcome: "blocked_needs_input"` and also append it to `.claude/state/QUESTIONS.md` as one `- [ ] question` line for compatibility. Stop cleanly.
- When resumed with an answer, check off your question in `.claude/state/QUESTIONS.md` (`- [x]`) before continuing. The harness never edits this project's question file.
- At the end of a harness-dispatched run, write a delivery receipt so the harness can classify the run without guessing. Prefer `.agent-state/claudex/result.json` when that directory exists; also write `.claude/state/result.json` when `.claude/state/` exists. Shape: `{"outcome": "review_ready|done_no_code|blocked_needs_input|failed_retryable|failed_terminal", "summary": "one line", "evidence": [{"kind":"commit","value":"<sha>"}], "questions": [{"text":"...","blocking":true}]}`. The receipt never marks a task done; the harness still verifies.
- `CHANGELOG.agent.md` is append-only and written automatically by a hook on every git commit. Never edit it. You may add richer context by committing with descriptive messages.
- Durable project memory lives in `.agent-memory/`. Start by reading `.agent-memory/MEMORY.md`; update curated memory files before finishing when the work introduces a durable fact.
