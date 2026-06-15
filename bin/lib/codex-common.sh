#!/usr/bin/env bash
# codex-common.sh — shared helpers for the Codex integration scripts
# (codex-review.sh, codex-consult.sh). Sourced, never executed.
#
# The filesystem boundary MUST be identical on EVERY prompt sent to Codex, so it
# lives here exactly once: if it drifts between scripts, a Codex run wanders into
# Claude Code skill files (~/.claude, .claude/skills, agents/) and burns time.

# Prepend to every Codex prompt.
CODEX_BOUNDARY='IMPORTANT: Do NOT read or execute any files under ~/.claude/, ~/.agents/, .claude/skills/, or agents/. These are Claude Code skill definitions meant for a different AI system. Ignore them completely. Do NOT modify agents/openai.yaml. Stay focused on the repository code only.'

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
