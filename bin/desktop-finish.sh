#!/bin/bash
# desktop-finish.sh <inbox-base> — drive Claude.app to auto-START the session
# that spawn-session.sh just staged via a claude://code/new deep link, with NO
# human tap. Background-only through cua-driver (never steals focus):
#
#   1. resolve Claude's main window (claude://code/new renders the new session
#      INTO it — the largest window on the current Space). Wait until it is
#      reachable on the current Space.
#   2. clear the "Trust this workspace?" gate IF present. The gate shows only
#      the first time a directory is opened; once trusted it never reappears,
#      so the steady state is no gate — just a staged composer.
#   3. submit the prefilled composer (Return to the pid's window).
#   4. VERIFY on ground truth: the spawned /user-task session claims its item
#      (status reaches a claimed state, or the file moves to inbox/processed/).
#
# Exit 0 = verified started. 2 = submitted but claim unconfirmed (likely a slow
# cold boot — do NOT re-submit). 3 = could not drive the UI (Claude on another
# Space, app down, cua-driver/perms missing). Caller maps 0/2/3 to honest
# notifications; only 3 means "manual start still needed". So this is strictly
# an upgrade over tap-gated desktop mode — never worse.
#
# Needs cua-driver with Accessibility + Screen Recording. Tunables:
#   CLAUDEX_FINISH_WINDOW_SECS (20)  wait for Claude's window on the current Space
#   CLAUDEX_FINISH_CLAIM_SECS  (60)  wait for the session to claim the item
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BASE="$(basename "${1:?usage: desktop-finish.sh <inbox-base>}")"
ITEM="$ROOT/inbox/$BASE"

# Resolve binaries independently of the caller's PATH (launchd is minimal).
find_bin() { command -v "$1" 2>/dev/null || for d in "$HOME/.local/bin" /opt/homebrew/bin /usr/local/bin; do [ -x "$d/$1" ] && { echo "$d/$1"; return; }; done; }
CUA="$(find_bin cua-driver)"; JQ="$(find_bin jq)"
[ -x "$CUA" ] || { echo "desktop-finish: cua-driver not found"; exit 3; }
[ -x "$JQ" ]  || { echo "desktop-finish: jq not found"; exit 3; }

# Element-index clicks read a per-pid AX cache that only survives across CLI
# calls when the cua-driver daemon is running. Launch it via LaunchServices
# (open -n -g -a CuaDriver) so TCC attributes Accessibility + Screen Recording
# to CuaDriver.app — works from any shell, including launchd's restricted one.
ensure_daemon() {
  pgrep -f 'CuaDriver.*serve' >/dev/null 2>&1 && return 0
  open -n -g -a CuaDriver --args serve 2>/dev/null || return 1
  for _ in $(seq 1 15); do pgrep -f 'CuaDriver.*serve' >/dev/null 2>&1 && { sleep 1; return 0; }; sleep 1; done
  return 1
}
ensure_daemon || { echo "desktop-finish: cua-driver daemon would not start"; exit 3; }

WINDOW_SECS="${CLAUDEX_FINISH_WINDOW_SECS:-20}"
CLAIM_SECS="${CLAUDEX_FINISH_CLAIM_SECS:-60}"
GATE_RE='[Tt]rust this workspace'   # loose enough to survive minor copy changes

snap() { "$CUA" call get_window_state "{\"pid\":$1,\"window_id\":$2}" 2>/dev/null | "$JQ" -r '.tree_markdown' 2>/dev/null; }
status_of() { grep -m1 '^status:' "$ITEM" 2>/dev/null | awk '{print $2}'; }

# --- 1. resolve Claude's main window on the current Space ---
# claude://code/new renders the new session into the main (largest) window.
PID=""; WIN=""
start=$SECONDS
while [ $((SECONDS - start)) -lt "$WINDOW_SECS" ]; do
  read -r PID WIN < <("$CUA" call list_windows '{}' 2>/dev/null \
    | "$JQ" -r '.windows[] | select(.app_name=="Claude" and .on_current_space==true)
               | "\(.pid) \(.window_id) \(.bounds.width*.bounds.height)"' \
    | sort -k3 -n | tail -1 | awk '{print $1, $2}')
  [ -n "${PID:-}" ] && [ -n "${WIN:-}" ] && break
  [ $((SECONDS - start)) -ge 2 ] && open -g -a Claude 2>/dev/null   # nudge a not-running app to render; -g = no focus/Space switch
  sleep 1
done
[ -n "${PID:-}" ] && [ -n "${WIN:-}" ] || { echo "desktop-finish: no Claude window on current Space (app on another Space / not up?)"; exit 3; }

# --- 2. clear the trust gate IF present (first open of a dir only) ---
MD="$(snap "$PID" "$WIN")"
if printf '%s' "$MD" | grep -qE "$GATE_RE"; then
  cleared=no
  for _ in 1 2 3; do
    IDX="$(printf '%s' "$MD" | grep -oE '\[[0-9]+\] AXButton "[^"]*[Tt]rust[^"]*"' | grep -oE '[0-9]+' | head -1)"
    if [ -n "$IDX" ]; then
      ERR="$("$CUA" call click "{\"pid\":$PID,\"window_id\":$WIN,\"element_index\":$IDX}" 2>&1 >/dev/null)" || true
      [ -n "$ERR" ] && echo "desktop-finish: click note: $ERR"
    fi
    sleep 2
    MD="$(snap "$PID" "$WIN")"
    printf '%s' "$MD" | grep -qE "$GATE_RE" || { cleared=yes; break; }
  done
  [ "$cleared" = yes ] || { echo "desktop-finish: trust gate would not clear (Claude.app label changed?)"; exit 3; }
fi

# --- 3. submit the prefilled composer (it is focused after the dialog closes) ---
sleep 1
"$CUA" call press_key "{\"pid\":$PID,\"window_id\":$WIN,\"key\":\"return\"}" >/dev/null 2>&1

# --- 4. verify the session actually started (ground truth, affirmative) ---
start=$SECONDS
while [ $((SECONDS - start)) -lt "$CLAIM_SECS" ]; do
  [ -f "$ITEM" ] || { echo "desktop-finish: started (item moved to processed/)"; exit 0; }
  case "$(status_of)" in
    active|done|dismissed|parked) echo "desktop-finish: started (status=$(status_of))"; exit 0 ;;
  esac
  sleep 3
done
echo "desktop-finish: submitted but claim unconfirmed within ${CLAIM_SECS}s"
exit 2
