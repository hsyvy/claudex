#!/bin/bash
# Build and trust-check the Swift AX helper used for Claude Desktop auto-Enter.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${CLAUDEX_DESKTOP_ENTER_APP:-$HOME/Applications/Claudex Desktop Enter.app}"
HELPER="${CLAUDEX_DESKTOP_ENTER_NATIVE:-$APP/Contents/MacOS/ClaudexDesktopEnter}"
STATUS="/tmp/claudex-native-check.$$"

if [ "${CLAUDEX_DESKTOP_ENTER_REBUILD:-0}" = "1" ] || [ ! -x "$HELPER" ]; then
  "$ROOT/bin/build-desktop-enter-helper.sh" >/dev/null
fi
rm -f "$STATUS"

echo "Running the helper once so macOS can grant Accessibility:"
echo "  $APP"

"$HELPER" --check --wait-for-trust --trust-timeout "${CLAUDEX_DESKTOP_ENTER_TRUST_TIMEOUT:-15}" --status-file "$STATUS" \
  >/tmp/claudex-native-check.out 2>/tmp/claudex-native-check.err || true

RC=3
if [ -f "$STATUS" ]; then
  RC="$(sed -n '1p' "$STATUS")"
  rm -f "$STATUS"
fi
case "$RC" in
  ''|*[!0-9]*) RC=3 ;;
esac

if [ "$RC" -eq 0 ]; then
  echo "Swift AX helper is trusted."
  exit 0
fi

cat >&2 <<EOF
Swift AX helper is not trusted yet.

Open System Settings > Privacy & Security > Accessibility, then enable:
  Claudex Desktop Enter

Make sure the entry points to this app bundle, not the older standalone helper:
  $APP

After granting it, run this again:
  bin/setup-desktop-enter-helper.sh
EOF
exit "$RC"
