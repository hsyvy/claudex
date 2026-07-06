#!/bin/bash
# autonomy-canary.sh [<test-glob>] — the post-edit safety check for the autonomy
# lane. Runs claudex's sandboxed regression suites; exit 0 = all green (safe to
# keep/merge the auto-edit), 1 = a suite failed (the /autopilot lane must revert).
#
# Roadmap #3b. Deliberately runs the EXISTING committed suites (test/*.sh) — the
# canary is only as good as the suite, which is why every defect class gets a test
# (roadmap #5). Default glob = all suites; pass a glob to scope (e.g. a fast subset).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GLOB="${1:-$ROOT/test/*.sh}"

FAILED=""; RAN=0
for t in $GLOB; do
  [ -f "$t" ] || continue
  RAN=$((RAN+1))
  name="$(basename "$t")"
  if bash "$t" >/dev/null 2>&1; then
    printf 'green  %s\n' "$name"
  else
    printf 'RED    %s\n' "$name"
    FAILED="$FAILED $name"
  fi
done

[ "$RAN" = 0 ] && { echo "autonomy-canary: no suites matched '$GLOB' — refusing to declare safe" >&2; exit 1; }
if [ -n "$FAILED" ]; then
  echo "autonomy-canary: FAIL —$FAILED" >&2
  exit 1
fi
echo "autonomy-canary: all $RAN suite(s) green"
exit 0
