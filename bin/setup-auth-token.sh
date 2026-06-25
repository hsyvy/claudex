#!/usr/bin/env bash
# setup-auth-token.sh — one-time setup of the long-lived headless OAuth token the
# `claude -p` spawners (dispatch.sh, review.sh) inject, so detached workers stop
# hitting the macOS-Keychain refresh cliff (~20h → "401 Invalid authentication
# credentials"). See bin/lib/claude-auth.sh for the full why. Re-run ~yearly when
# the token expires (1-year lifetime), or whenever the 401s come back.
#
# Usage:
#   bin/setup-auth-token.sh                     # interactive: paste the token
#   bin/setup-auth-token.sh <token>             # save a token passed as an arg
#   claude setup-token | bin/setup-auth-token.sh -   # save a token from stdin
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/lib/claude-auth.sh"
FILE="$(claudex_oauth_token_file)"

command -v claude >/dev/null || { echo "setup-auth-token.sh: claude CLI not found in PATH" >&2; exit 1; }

token=""
if [ "${1:-}" = "-" ]; then
  token="$(tr -d '[:space:]' </dev/stdin)"
elif [ -n "${1:-}" ]; then
  token="$(printf '%s' "$1" | tr -d '[:space:]')"
else
  echo "Mint a long-lived (1-year) subscription OAuth token, then save it here."
  echo
  echo "  1) In a terminal run:   claude setup-token"
  echo "  2) Complete the browser login; copy the token it prints."
  echo "  3) Paste it below (input hidden), then press Enter:"
  read -rs token
  echo
  token="$(printf '%s' "$token" | tr -d '[:space:]')"
fi

[ -n "$token" ] || { echo "setup-auth-token.sh: no token provided — aborted (nothing written)" >&2; exit 1; }

mkdir -p "$(dirname "$FILE")"
( umask 077; printf '%s\n' "$token" > "$FILE" )
chmod 600 "$FILE"
echo "ok: wrote $FILE (chmod 600)."
echo "Headless dispatch/review workers will now authenticate with it — no more 20h re-login."
echo "Verify anytime with: bin/doctor.sh"
