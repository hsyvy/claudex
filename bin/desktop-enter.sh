#!/bin/bash
# desktop-enter.sh — submit the staged Claude Desktop Code composer without CUA.
#
# spawn-session.sh opens claude://code/new?q=...&folder=... after syncing Claude's
# external workspace trust. This helper sends one Return through the Swift AX
# app and verifies that the Enter landed by watching Claude's main.log for
# LocalSessions.start.
#
# Exit 0 = Claude logged a new local session start after Return.
# Exit 2 = Return was sent, but no start was observed within the verify window.
# Exit 3 = no non-CUA key sender is available/trusted.
#
# Default helper:
#   native                   stable Swift AX helper; grant Accessibility once
#
# Optional fallbacks when CLAUDEX_DESKTOP_ENTER_FALLBACKS=1:
#   cliclick                 Homebrew key sender; grant Accessibility once
#   tools/send-return.swift  CoreGraphics event sender; grant its runner once
#   osascript/System Events  requires Automation permission to System Events
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BASE="${1:-}"

DELAY_SECS="${CLAUDEX_DESKTOP_ENTER_DELAY_SECS:-2}"
VERIFY_SECS="${CLAUDEX_DESKTOP_ENTER_VERIFY_SECS:-18}"
NATIVE_WAIT_SECS="${CLAUDEX_DESKTOP_ENTER_NATIVE_WAIT_SECS:-5}"
LOG="$HOME/Library/Logs/Claude/main.log"
NATIVE_APP="${CLAUDEX_DESKTOP_ENTER_APP:-$HOME/Applications/Claudex Desktop Enter.app}"
DEFAULT_NATIVE_HELPER="$NATIVE_APP/Contents/MacOS/ClaudexDesktopEnter"
NATIVE_HELPER="${CLAUDEX_DESKTOP_ENTER_NATIVE:-$DEFAULT_NATIVE_HELPER}"

find_bin() {
  command -v "$1" 2>/dev/null || {
    for d in "$HOME/.local/bin" /opt/homebrew/bin /usr/local/bin /usr/bin /bin; do
      [ -x "$d/$1" ] && { echo "$d/$1"; return; }
    done
    return 1
  }
}

log_size() {
  [ -f "$LOG" ] && wc -c < "$LOG" 2>/dev/null || echo 0
}

activate_claude() {
  osascript -e 'tell application id "com.anthropic.claudefordesktop" to activate' \
    >/tmp/claudex-activate-claude.out 2>/tmp/claudex-activate-claude.err ||
    open -a Claude >/dev/null 2>&1 ||
    true
}

new_log_contains_start() {
  local before="$1"
  [ -f "$LOG" ] || return 1
  tail -c +"$((before + 1))" "$LOG" 2>/dev/null | grep -q 'LocalSessions.start:'
}

send_with_cliclick() {
  local cc
  cc="$(find_bin cliclick)" || return 127
  "$cc" kp:enter >/tmp/claudex-cliclick.out 2>/tmp/claudex-cliclick.err
  local rc=$?
  if grep -qi 'Accessibility privileges not enabled' /tmp/claudex-cliclick.err 2>/dev/null; then
    return 3
  fi
  return "$rc"
}

send_with_native() {
  if [ ! -x "$NATIVE_HELPER" ]; then
    "$ROOT/bin/build-desktop-enter-helper.sh" >/tmp/claudex-native-build.out 2>/tmp/claudex-native-build.err || return $?
  fi

  local prompt_arg="--no-prompt"
  local status="/tmp/claudex-native-status.$$"
  if [ "${CLAUDEX_DESKTOP_ENTER_REQUEST_TRUST:-0}" = "1" ]; then
    prompt_arg="--prompt"
  fi
  local focus_arg="--focus-composer"
  if [ "${CLAUDEX_DESKTOP_ENTER_FOCUS_COMPOSER:-1}" = "0" ]; then
    focus_arg=""
  fi
  local trust_arg="--accept-trust"
  if [ "${CLAUDEX_DESKTOP_ENTER_ACCEPT_TRUST:-1}" = "0" ]; then
    trust_arg=""
  fi
  rm -f "$status"

  "$NATIVE_HELPER" "$prompt_arg" $trust_arg $focus_arg --delay 0.15 --wait "$NATIVE_WAIT_SECS" --status-file "$status" \
    >/tmp/claudex-native-return.out 2>/tmp/claudex-native-return.err
  local rc=$?
  if [ -f "$status" ]; then
    rc="$(sed -n '1p' "$status")"
    rm -f "$status"
  fi
  case "$rc" in
    ''|*[!0-9]*) rc=1 ;;
  esac
  return "$rc"
}

send_with_swift() {
  command -v swift >/dev/null 2>&1 || return 127
  mkdir -p /private/tmp/claudex-clang-cache 2>/dev/null || true
  CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/private/tmp/claudex-clang-cache}" \
    swift "$ROOT/tools/send-return.swift" >/tmp/claudex-swift-return.out 2>/tmp/claudex-swift-return.err
}

send_with_osascript() {
  osascript \
    -e 'tell application "Claude" to activate' \
    -e "delay 0.2" \
    -e 'tell application "System Events" to tell process "Claude" to key code 36' \
    >/tmp/claudex-osascript-return.out 2>/tmp/claudex-osascript-return.err
}

try_sender() {
  local name="$1"
  local before="$2"
  case "$name" in
    native) send_with_native ;;
    cliclick) send_with_cliclick ;;
    swift) send_with_swift ;;
    osascript) send_with_osascript ;;
    *) return 127 ;;
  esac
  local rc=$?
  [ "$rc" -eq 0 ] || return "$rc"

  local start=$SECONDS
  while [ $((SECONDS - start)) -lt "$VERIFY_SECS" ]; do
    new_log_contains_start "$before" && return 0
    sleep 1
  done
  return 2
}

activate_claude
sleep "$DELAY_SECS"

BEFORE="$(log_size)"

if [ -n "${CLAUDEX_DESKTOP_ENTER_HELPER:-}" ]; then
  HELPERS="$CLAUDEX_DESKTOP_ENTER_HELPER"
elif [ "${CLAUDEX_DESKTOP_ENTER_FALLBACKS:-0}" = "1" ]; then
  HELPERS="native cliclick swift osascript"
else
  HELPERS="native"
fi

sent=no
for helper in $HELPERS; do
  rc=0
  try_sender "$helper" "$BEFORE" || rc=$?
  case "$rc" in
    0)
      echo "desktop-enter: started via $helper${BASE:+ for $BASE}"
      exit 0
      ;;
    2)
      sent=yes
      echo "desktop-enter: $helper sent Return, but start was not observed"
      ;;
    127)
      ;;
    *)
      echo "desktop-enter: $helper unavailable or not trusted (rc=$rc)"
      ;;
  esac
done

[ "$sent" = yes ] && exit 2
exit 3
