#!/bin/bash
# Build the stable native Return sender used by bin/desktop-enter.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${CLAUDEX_DESKTOP_ENTER_APP:-$HOME/Applications/Claudex Desktop Enter.app}"
OUT="${CLAUDEX_DESKTOP_ENTER_NATIVE:-$APP/Contents/MacOS/ClaudexDesktopEnter}"
CACHE="${CLANG_MODULE_CACHE_PATH:-/private/tmp/claudex-clang-cache}"

command -v swiftc >/dev/null || {
  echo "build-desktop-enter-helper.sh: swiftc not found" >&2
  exit 127
}

mkdir -p "$(dirname "$OUT")" "$APP/Contents/Resources" "$CACHE"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>ClaudexDesktopEnter</string>
  <key>CFBundleIdentifier</key>
  <string>com.claudex.desktop-enter</string>
  <key>CFBundleName</key>
  <string>Claudex Desktop Enter</string>
  <key>CFBundleDisplayName</key>
  <string>Claudex Desktop Enter</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
PLIST
CLANG_MODULE_CACHE_PATH="$CACHE" swiftc -O "$ROOT/tools/desktop-enter-helper.swift" -o "$OUT"
chmod +x "$OUT"
if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - --identifier com.claudex.desktop-enter "$OUT" >/dev/null
fi
echo "$OUT"
