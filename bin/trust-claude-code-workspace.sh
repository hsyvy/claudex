#!/bin/bash
# Add this repo to Claude Desktop's Code deeplink workspace trust list.
#
# Claude stores two separate trust lists:
#   localAgentModeTrustedFolders      manual/local-agent workspace trust
#   dispatchTrustedCodeWorkspaces     external Code deeplink workspace trust
#
# Accepting the first one does not satisfy folder= deep links. This script keeps
# both lists in sync for claudex and backs up the config before writing.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORKSPACE="${1:-$ROOT}"
CONFIG="${CLAUDE_DESKTOP_CONFIG:-$HOME/Library/Application Support/Claude/claude_desktop_config.json}"

command -v jq >/dev/null || { echo "trust-claude-code-workspace: jq required" >&2; exit 1; }
[ -f "$CONFIG" ] || { echo "trust-claude-code-workspace: no config at $CONFIG" >&2; exit 1; }

DIR="$(dirname "$CONFIG")"
BASE="$(basename "$CONFIG")"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
TMP="$DIR/.$BASE.tmp.$$"
BAK="$CONFIG.bak-$STAMP"
MODE="$(stat -f '%Lp' "$CONFIG" 2>/dev/null || echo 600)"

if jq -e --arg workspace "$WORKSPACE" '
  ((.preferences.localAgentModeTrustedFolders // []) | index($workspace)) != null and
  ((.preferences.dispatchTrustedCodeWorkspaces // []) | index($workspace)) != null
' "$CONFIG" >/dev/null; then
  echo "Claude Code workspace already trusted: $WORKSPACE"
  exit 0
fi

cp "$CONFIG" "$BAK"
jq --arg workspace "$WORKSPACE" '
  .preferences = (.preferences // {}) |
  .preferences.localAgentModeTrustedFolders =
    (((.preferences.localAgentModeTrustedFolders // []) + [$workspace]) | unique) |
  .preferences.dispatchTrustedCodeWorkspaces =
    (((.preferences.dispatchTrustedCodeWorkspaces // []) + [$workspace]) | unique)
' "$CONFIG" > "$TMP"
chmod "$MODE" "$TMP" 2>/dev/null || true
mv "$TMP" "$CONFIG"

echo "trusted Claude Code workspace: $WORKSPACE"
echo "backup: $BAK"
