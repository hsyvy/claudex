#!/bin/bash
# desktop-finish.sh <inbox-base> — drive Claude.app to auto-START a session
# that spawn-session.sh just staged via a claude://code/new deep link, with
# NO human tap. Background-only (never steals focus) through cua-driver:
#
#   1. resolve Claude's main window (dynamic — pid/window_id change per launch)
#   2. clear the per-spawn "Trust this workspace?" gate (click "Trust Workspace")
#   3. submit the prefilled composer (Return delivered to the pid's event queue)
#   4. VERIFY via ground truth: the spawned /user-task session claims its item
#      (status leaves new/spawned, or the file moves to inbox/processed/)
#
# Exit 0 = verified auto-start. Nonzero = could not drive the UI; caller should
# leave the composer staged for a manual Trust+Enter and notify the user. So
# this is strictly an upgrade over tap-gated desktop mode — never worse.
#
# Requires cua-driver with Accessibility + Screen Recording granted. Tunables:
#   CLAUDEX_FINISH_WINDOW_SECS (20)  wait for the Claude window to appear
#   CLAUDEX_FINISH_GATE_SECS   (25)  wait to see+clear the trust gate
#   CLAUDEX_FINISH_CLAIM_SECS  (35)  wait for the session to claim the item
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BASE="$(basename "${1:?usage: desktop-finish.sh <inbox-base>}")"
ITEM="$ROOT/inbox/$BASE"

command -v cua-driver >/dev/null || { echo "desktop-finish: cua-driver not installed"; exit 3; }
command -v jq >/dev/null || { echo "desktop-finish: jq required"; exit 3; }

WIN_SECS="${CLAUDEX_FINISH_WINDOW_SECS:-20}"
GATE_SECS="${CLAUDEX_FINISH_GATE_SECS:-25}"
CLAIM_SECS="${CLAUDEX_FINISH_CLAIM_SECS:-35}"

# --- 1. resolve Claude's main window (largest on-current-space window) ---
# cua-driver can only drive a window on the CURRENT macOS Space. If the Claude
# app is parked on another Space (user looking elsewhere), we activate it once
# to try to pull it over, then poll. If it never reaches the current Space we
# exit 3 → caller leaves the composer staged for a manual Trust+Enter.
resolve_win() {
  cua-driver call list_windows '{}' 2>/dev/null \
    | jq -r '.windows[] | select(.app_name=="Claude" and .on_current_space==true)
             | "\(.pid) \(.window_id) \(.bounds.width*.bounds.height)"' \
    | sort -k3 -n | tail -1 | awk '{print $1, $2}'
}
PID=""; WIN=""
for i in $(seq 1 "$WIN_SECS"); do
  read -r PID WIN < <(resolve_win)
  [ -n "${PID:-}" ] && [ -n "${WIN:-}" ] && break
  [ "$i" = 2 ] && open -a Claude 2>/dev/null   # one nudge to the current Space
  sleep 1
done
[ -n "${PID:-}" ] && [ -n "${WIN:-}" ] || { echo "desktop-finish: no Claude window on current Space (app on another Space?)"; exit 3; }

snap() { cua-driver call get_window_state "{\"pid\":$PID,\"window_id\":$WIN}" 2>/dev/null | jq -r '.tree_markdown' 2>/dev/null; }
status_of() { grep -m1 '^status:' "$ITEM" 2>/dev/null | awk '{print $2}'; }

# --- 2. clear the trust gate; --- 3. submit ---
# The gate appears on EVERY deep link (it is a per-link confirmation, not a
# trust cache). Loop: if it's showing, click it; once it's gone, the composer
# is focused, so a pid-targeted Return submits.
saw_gate=no; submitted=no; start=$SECONDS
while [ $((SECONDS - start)) -lt "$GATE_SECS" ]; do
  MD="$(snap)"
  if printf '%s' "$MD" | grep -q "Trust this workspace"; then
    saw_gate=yes
    IDX="$(printf '%s' "$MD" | grep -oE '\[[0-9]+\] AXButton "Trust Workspace"' | grep -oE '[0-9]+' | head -1)"
    [ -n "$IDX" ] && cua-driver call click "{\"pid\":$PID,\"window_id\":$WIN,\"element_index\":$IDX}" >/dev/null 2>&1
    sleep 2; continue
  fi
  # No gate visible. Submit once we've either cleared a gate or given the
  # dialog time to render (covers the rare pre-trusted race).
  if [ "$saw_gate" = yes ] || [ $((SECONDS - start)) -ge 5 ]; then
    sleep 2  # let the composer settle + focus after the dialog dismisses
    cua-driver call press_key "{\"pid\":$PID,\"window_id\":$WIN,\"key\":\"return\"}" >/dev/null 2>&1
    submitted=yes; break
  fi
  sleep 1
done
[ "$submitted" = yes ] || { echo "desktop-finish: could not clear trust gate / submit"; exit 1; }

# --- 4. verify the session actually started (ground truth) ---
start=$SECONDS
while [ $((SECONDS - start)) -lt "$CLAIM_SECS" ]; do
  [ -f "$ITEM" ] || { echo "desktop-finish: started (item moved to processed/)"; exit 0; }
  case "$(status_of)" in
    new|spawned|"") ;;
    *) echo "desktop-finish: started (status=$(status_of))"; exit 0 ;;
  esac
  sleep 3
done
echo "desktop-finish: submitted but item unclaimed within ${CLAIM_SECS}s"
exit 2
