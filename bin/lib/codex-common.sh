#!/usr/bin/env bash
# codex-common.sh — shared helpers for the Codex integration scripts
# (codex-review.sh, codex-consult.sh). Sourced, never executed.
#
# The filesystem boundary MUST be identical on EVERY prompt sent to Codex, so it
# lives here exactly once: if it drifts between scripts, a Codex run wanders into
# agent skill/config files and burns time.

# Prepend to every Codex prompt.
CODEX_BOUNDARY='IMPORTANT: Stay focused on the repository code and task-relevant docs. Do NOT read or execute files under ~/.claude/, ~/.agents/, .claude/skills/, .agents/skills/, or agents/ unless the task explicitly concerns agent, skill, or harness configuration. Do NOT modify agents/openai.yaml unless explicitly asked.'

# codex_preflight — verify the codex CLI is installed and authenticated.
# Prints a hint to stderr and returns non-zero on failure. Multi-signal auth
# (mirrors the gstack /codex probe): env key OR the codex auth file — avoids
# false negatives for env-auth users (CI, platform engineers).
codex_preflight() {
  command -v codex >/dev/null \
    || { echo "codex CLI not found. Install: 'npm install -g @openai/codex' or https://github.com/openai/codex" >&2; return 1; }
  [ -n "${CODEX_API_KEY:-}${OPENAI_API_KEY:-}" ] || [ -f "${CODEX_HOME:-$HOME/.codex}/auth.json" ] \
    || { echo "no Codex auth — run 'codex login' or set CODEX_API_KEY/OPENAI_API_KEY" >&2; return 1; }
  return 0
}
