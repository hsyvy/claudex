#!/bin/bash
# append.sh <file> <line...> — the only sanctioned way automation appends to shared files.
# Portable mkdir-based lock (macOS has no flock(1)); reclaims locks whose holder died.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FILE="$1"; shift
LOCKDIR="$ROOT/.locks/$(echo "$FILE" | tr '/' '_').lock"
mkdir -p "$ROOT/.locks"

for i in $(seq 1 50); do
  if mkdir "$LOCKDIR" 2>/dev/null; then
    echo $$ > "$LOCKDIR/pid"
    trap 'rm -rf "$LOCKDIR"' EXIT
    mkdir -p "$(dirname "$FILE")"
    printf '%s\n' "$*" >> "$FILE"
    exit 0
  fi
  HOLDER="$(cat "$LOCKDIR/pid" 2>/dev/null || true)"
  if [ -n "$HOLDER" ] && ! kill -0 "$HOLDER" 2>/dev/null; then
    rm -rf "$LOCKDIR"   # stale lock from a crashed holder
    continue
  fi
  sleep 0.1
done
echo "append.sh: could not acquire lock for $FILE" >&2
exit 1
