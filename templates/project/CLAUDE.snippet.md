## claudex conventions (managed project)

This project is managed by the claudex harness (~/Projects/claudex).

- **If you need a human decision mid-task, do not guess.** Append the exact question to `.claude/state/QUESTIONS.md` (one `- [ ] question` line) and stop cleanly. The harness will surface it to the user and resume this session with the answer.
- **When resumed with an answer,** check off your question in `.claude/state/QUESTIONS.md` (`- [x]`) before continuing — the harness never edits this project's files.
- `CHANGELOG.agent.md` is append-only and written automatically by a hook on every git commit. Never edit it. You may add richer context by committing with descriptive messages.
- Durable project memory lives in `.agent-memory/` — follow the **Project memory** protocol block the memory kit installs in this file (read `.agent-memory/MEMORY.md` to boot; update curated files for durable facts before finishing).
