#!/bin/bash
# install-capture.sh — install (or reinstall) the launchd capture cycle.
# Interval comes from policies.md capture_interval_mins (default 15).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LABEL="com.claudex.capture"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOGDIR="$HOME/Library/Logs/claudex"

MINS="$(grep -E '^capture_interval_mins:' "$ROOT/policies.md" 2>/dev/null | head -1 | sed 's/[^0-9]//g')"
[ -z "$MINS" ] && MINS=15
SECS=$((MINS * 60))

# launchd hands jobs a minimal PATH (/usr/bin:/bin:/usr/sbin:/sbin) that omits
# ~/.local/bin and Homebrew, where claude/cua-driver/jq live. Bake their dirs
# into the job's PATH so capture → spawn-session → desktop-finish can find them.
BINDIRS=""
for b in claude cua-driver jq; do
  p="$(command -v "$b" 2>/dev/null)" || continue
  d="$(dirname "$p")"
  case ":$BINDIRS:" in *":$d:"*) ;; *) BINDIRS="${BINDIRS:+$BINDIRS:}$d" ;; esac
done
JOB_PATH="${BINDIRS:+$BINDIRS:}/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

mkdir -p "$HOME/Library/LaunchAgents" "$LOGDIR"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$ROOT/bin/capture.sh</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key><string>$JOB_PATH</string>
  </dict>
  <key>StartInterval</key><integer>$SECS</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$LOGDIR/capture.log</string>
  <key>StandardErrorPath</key><string>$LOGDIR/capture.log</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "installed: $LABEL every ${MINS}m (log: $LOGDIR/capture.log)"
echo "uninstall: launchctl bootout gui/\$(id -u)/$LABEL && rm '$PLIST'"
