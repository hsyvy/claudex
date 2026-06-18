## claudex conventions (managed project)

This project is managed by the claudex harness (~/Projects/claudex).

- **If you need a human decision mid-task, do not guess.** Append the exact question to `.claude/state/QUESTIONS.md` (one `- [ ] question` line) and stop cleanly. The harness will surface it to the user and resume this session with the answer.
- **When resumed with an answer,** check off your question in `.claude/state/QUESTIONS.md` (`- [x]`) before continuing — the harness never edits this project's files.
- **At the end of a harness-dispatched run, write a delivery receipt** to `.claude/state/result.json` (gitignored) so the harness can classify the run without guessing: `{"outcome": "review_ready|done_no_code|blocked_needs_input|failed_retryable|failed_terminal", "summary": "one line", "evidence": [{"kind":"commit","value":"<sha>"}], "questions": [{"text":"...","blocking":true}]}`. Dispatches inject this instruction automatically, so this is just documentation. The receipt never marks a task done — the harness still verifies.
- `CHANGELOG.agent.md` is append-only and written automatically by a hook on every git commit. Never edit it. You may add richer context by committing with descriptive messages.
- Durable project memory lives in `.agent-memory/` — follow the **Project memory** protocol block the memory kit installs in this file (read `.agent-memory/MEMORY.md` to boot; update curated files for durable facts before finishing).
