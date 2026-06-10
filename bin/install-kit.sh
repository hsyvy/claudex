#!/bin/bash
# install-kit.sh <project-path> — install the claudex project kit (hooks,
# settings, conventions) into a managed project. Idempotent.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:?usage: install-kit.sh <project-path>}"
TARGET="$(cd "$TARGET" && pwd)"
TPL="$ROOT/templates/project"

mkdir -p "$TARGET/.claude/hooks" "$TARGET/.claude/state" "$TARGET/memory"
cp "$TPL"/hooks/*.sh "$TARGET/.claude/hooks/"
chmod +x "$TARGET/.claude/hooks/"*.sh
touch "$TARGET/.claude/state/QUESTIONS.md"

# Machine-local files must never be committed in the managed project.
for ig in ".claude/settings.local.json" ".claude/state/"; do
  grep -qxF "$ig" "$TARGET/.gitignore" 2>/dev/null || echo "$ig" >> "$TARGET/.gitignore"
done

if [ -f "$TARGET/.claude/settings.json" ]; then
  if command -v jq >/dev/null; then
    # Merge: existing settings win on conflicts other than hooks; hook entries are
    # concatenated and deduped by (matcher, command set) — old first, so a
    # user-customized variant of a kit hook wins over the pristine kit entry.
    jq -s '
      .[0] as $old | .[1] as $kit |
      ($kit * $old) |
      .hooks = (
        ((($old.hooks // {}) | keys) + (($kit.hooks // {}) | keys) | unique) as $evs |
        reduce $evs[] as $e ({}; .[$e] = (
          (($old.hooks[$e] // []) + ($kit.hooks[$e] // []))
          | unique_by([(.matcher // ""), ((.hooks // []) | map(.command))])
        ))
      )
    ' "$TARGET/.claude/settings.json" "$TPL/settings.json" > "$TARGET/.claude/settings.json.tmp" \
      && mv "$TARGET/.claude/settings.json.tmp" "$TARGET/.claude/settings.json"
    echo "merged kit into existing .claude/settings.json"
  else
    cp "$TPL/settings.json" "$TARGET/.claude/settings.claudex.json"
    echo "WARN: existing settings.json and no jq — wrote settings.claudex.json, merge manually"
  fi
else
  cp "$TPL/settings.json" "$TARGET/.claude/settings.json"
  echo "installed .claude/settings.json"
fi

# autoMemoryDirectory requires an absolute path, so it lives in the machine-local
# settings.local.json (never committed), not the shared kit settings.
SL="$TARGET/.claude/settings.local.json"
if [ -f "$SL" ] && command -v jq >/dev/null; then
  jq --arg m "$TARGET/memory" '.autoMemoryDirectory = $m' "$SL" > "$SL.tmp" && mv "$SL.tmp" "$SL"
else
  printf '{\n  "autoMemoryDirectory": "%s/memory"\n}\n' "$TARGET" > "$SL"
fi
echo "set autoMemoryDirectory in .claude/settings.local.json (machine-local)"

# Seed the changelog hash so the commit hook only logs commits made after install.
git -C "$TARGET" rev-parse --short HEAD > "$TARGET/.claude/state/changelog-last-hash" 2>/dev/null || true

SNIPPET_MARK="## claudex conventions (managed project)"
if [ -f "$TARGET/CLAUDE.md" ] && grep -qF "$SNIPPET_MARK" "$TARGET/CLAUDE.md"; then
  echo "CLAUDE.md snippet already present"
else
  { [ -f "$TARGET/CLAUDE.md" ] && echo ""; cat "$TPL/CLAUDE.snippet.md"; } >> "$TARGET/CLAUDE.md"
  echo "appended claudex conventions to CLAUDE.md"
fi
echo "kit installed in $TARGET"
