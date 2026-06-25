#!/bin/bash
# dashboard.sh [port] — serve the harness dashboard at http://localhost:PORT,
# regenerating data.json every 2s so it live-updates during dispatches.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PORT="${1:-7777}"
command -v python3 >/dev/null || { echo "dashboard.sh: python3 required" >&2; exit 1; }

"$ROOT/bin/dashboard-data.sh"
( while sleep 2; do "$ROOT/bin/dashboard-data.sh" 2>/dev/null; done ) &
GEN=$!
trap 'kill "$GEN" 2>/dev/null' EXIT

echo "dashboard: http://localhost:$PORT  (Ctrl-C to stop)"
( sleep 1; command -v open >/dev/null && open "http://localhost:$PORT" ) &
cd "$ROOT/dashboard" && python3 -m http.server "$PORT" --bind 127.0.0.1
