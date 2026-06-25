#!/usr/bin/env bash
# claude-auth.sh — shared headless-auth helper for the `claude -p` spawners
# (dispatch.sh, review.sh). Sourced, never executed.
#
# WHY THIS EXISTS
# Both spawners run `claude -p` as a NON-INTERACTIVE child — often detached via
# setsid/nohup for long jobs — launched from inside a Claude Code session. They
# scrub the session's own API routing (ANTHROPIC_*, CLAUDE_CODE_*) so the child
# authenticates as the plain CLI on the user's Pro/Max SUBSCRIPTION, not via an
# API key. But the plain CLI's subscription creds live in the macOS Keychain with
# a short-lived (~8h) access token that auto-refreshes ONLY from a context that
# can unlock the Keychain. A detached/non-interactive worker can't, so ~20h after
# the last interactive `claude login` EVERY worker dies with:
#     401 Invalid authentication credentials
# and the only manual cure is logging in again. (Refresh can also race when many
# workers hit an expired token at once.)
# docs: https://code.claude.com/docs/en/authentication
#
# THE FIX
# Authenticate the children with a long-lived (1-year) OAuth token minted by
# `claude setup-token` — still the Pro/Max SUBSCRIPTION, NOT API billing — passed
# in CLAUDE_CODE_OAUTH_TOKEN. It bypasses the Keychain entirely: no refresh, no
# Keychain unlock, no 20h cliff, no refresh race.
#
# ONE-TIME SETUP (interactive; renew ~once a year):
#     bin/setup-auth-token.sh        # walks you through it
#   …which is just: run `claude setup-token`, then save the printed token to
#     ${CLAUDE_CONFIG_DIR:-~/.claude}/claudex-oauth-token   (chmod 600)

# Env the child must NOT inherit from the parent session: API routing/identity
# that would override subscription auth or confuse the plain CLI. SINGLE SOURCE
# OF TRUTH — dispatch.sh and review.sh both build their scrub from this list.
CLAUDEX_AUTH_SCRUB=(ANTHROPIC_BASE_URL ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDECODE
  CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_SESSION_ID CLAUDE_AGENT_SDK_VERSION
  CLAUDE_CODE_SDK_HAS_OAUTH_REFRESH CLAUDE_CODE_SDK_HAS_HOST_AUTH_REFRESH
  CLAUDE_CODE_EXECPATH CLAUDE_EFFORT AI_AGENT BAGGAGE)

# claudex_oauth_token_file — path of the saved long-lived token. Overridable via
# CLAUDEX_OAUTH_TOKEN_FILE (tests / alt configs); honours CLAUDE_CONFIG_DIR.
claudex_oauth_token_file() {
  printf '%s' "${CLAUDEX_OAUTH_TOKEN_FILE:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/claudex-oauth-token}"
}

# claudex_auth_prefix [label]
# Sets the global array CLAUDEX_ENV_PREFIX to an `env …` command prefix that
# (1) unsets every scrubbed var and (2) injects the long-lived OAuth token when
# one is available. Use as:  RUNNER=("${CLAUDEX_ENV_PREFIX[@]}" claude -p …)
# Token resolution: CLAUDE_CODE_OAUTH_TOKEN in the env wins; else the saved file.
# If neither is present it falls back (loud, on stderr) to the Keychain creds, so
# dispatch keeps working before the one-time setup is done — it just warns that
# the ~20h 401 will return until a token is set up.
claudex_auth_prefix() {
  local label="${1:-claudex}" token file v
  token="${CLAUDE_CODE_OAUTH_TOKEN:-}"
  file="$(claudex_oauth_token_file)"
  if [ -z "$token" ] && [ -f "$file" ]; then
    token="$(tr -d '[:space:]' < "$file" 2>/dev/null)"
  fi
  CLAUDEX_ENV_PREFIX=(env)
  for v in "${CLAUDEX_AUTH_SCRUB[@]}"; do CLAUDEX_ENV_PREFIX+=(-u "$v"); done
  if [ -n "$token" ]; then
    CLAUDEX_ENV_PREFIX+=("CLAUDE_CODE_OAUTH_TOKEN=$token")
  else
    echo "$label: WARNING — no long-lived OAuth token (set CLAUDE_CODE_OAUTH_TOKEN or save one to $file). Falling back to Keychain creds, which 401 ~20h after the last interactive 'claude login'. Permanent fix: run bin/setup-auth-token.sh once." >&2
  fi
}
