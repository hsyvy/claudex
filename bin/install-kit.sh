#!/bin/bash
# install-kit.sh <project-path> — install the claudex project kit (hooks,
# settings, conventions) into a managed project. Idempotent.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:?usage: install-kit.sh <project-path>}"
TARGET="$(cd "$TARGET" && pwd)"
TPL="$ROOT/templates/project"

mkdir -p "$TARGET/.agent-shared/hooks" "$TARGET/.claude/state" "$TARGET/.codex/rules" "$TARGET/.agents"
cp "$TPL"/hooks/*.sh "$TARGET/.agent-shared/hooks/"
# Journal hook from the vendored AgentMemory kit (writes .agent-memory/journal/*.jsonl).
cp "$ROOT/templates/agent-memory-kit/hooks/journal-append.sh" "$TARGET/.agent-shared/hooks/"
chmod +x "$TARGET/.agent-shared/hooks/"*.sh

install_hook_link() { # $1 = link path, $2 = target relative to link dir
  local link="$1" rel="$2"
  if [ -L "$link" ]; then
    return 0
  elif [ ! -e "$link" ]; then
    ln -s "$rel" "$link"
  else
    # Existing projects may already have real .claude/hooks directories. Keep
    # them intact, but refresh the hook scripts so behavior stays current.
    cp "$TARGET/.agent-shared/hooks/"*.sh "$link/" 2>/dev/null || true
    echo "WARN: $link is not a symlink; refreshed scripts in place (new installs symlink to .agent-shared/hooks)" >&2
  fi
}
install_hook_link "$TARGET/.claude/hooks" "../.agent-shared/hooks"
install_hook_link "$TARGET/.codex/hooks" "../.agent-shared/hooks"
touch "$TARGET/.claude/state/QUESTIONS.md"
mkdir -p "$TARGET/.agent-state/claudex"

# Machine-local files must never be committed in the managed project.
for ig in ".claude/settings.local.json" ".claude/state/" ".agent-state/"; do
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

if [ ! -f "$TARGET/.codex/config.toml" ]; then
  cp "$TPL/codex/config.toml" "$TARGET/.codex/config.toml"
  echo "installed .codex/config.toml"
fi
if [ ! -f "$TARGET/.codex/hooks.json" ]; then
  cp "$TPL/codex/hooks.json" "$TARGET/.codex/hooks.json"
  echo "installed .codex/hooks.json"
fi
if [ ! -f "$TARGET/.codex/rules/default.rules" ]; then
  cp "$TPL/codex/rules/default.rules" "$TARGET/.codex/rules/default.rules"
  echo "installed .codex/rules/default.rules"
fi
if [ -d "$TARGET/.claude/skills" ] && [ ! -e "$TARGET/.agents/skills" ]; then
  ln -s ../.claude/skills "$TARGET/.agents/skills"
  echo "linked .agents/skills -> .claude/skills"
fi

# Scaffold the project-local .agent-memory/ kit (minimal core + manifest), vendor-pinned.
# memory-init also sets autoMemoryDirectory -> <target>/.agent-memory in the machine-local
# settings.local.json (never committed) and gitignores journal/episodes/run artifacts. Idempotent.
if "$ROOT/templates/agent-memory-kit/bin/memory-init.sh" "$TARGET" >/dev/null; then
  echo "scaffolded .agent-memory/ + set autoMemoryDirectory (machine-local)"
else
  echo "WARN: memory-init failed for $TARGET — autoMemoryDirectory NOT set" >&2
fi

SNIPPET_MARK="## claudex conventions (managed project)"
if [ -f "$TARGET/CLAUDE.md" ] && grep -qF "$SNIPPET_MARK" "$TARGET/CLAUDE.md"; then
  echo "CLAUDE.md snippet already present"
else
  { [ -f "$TARGET/CLAUDE.md" ] && echo ""; cat "$TPL/CLAUDE.snippet.md"; } >> "$TARGET/CLAUDE.md"
  echo "appended claudex conventions to CLAUDE.md"
fi

if [ -f "$TARGET/AGENTS.md" ] && grep -qF "$SNIPPET_MARK" "$TARGET/AGENTS.md"; then
  echo "AGENTS.md snippet already present"
else
  { [ -f "$TARGET/AGENTS.md" ] && echo ""; cat "$TPL/AGENTS.snippet.md"; } >> "$TARGET/AGENTS.md"
  echo "appended claudex conventions to AGENTS.md"
fi

# Seed the changelog hash so the commit hook only logs commits made after install.
# A brand-new repo has no commit yet: make a baseline commit so HEAD exists — the
# seed below, doctor.sh's path map, and dispatched work all want a real anchor, and
# it keeps the kit install itself out of the project changelog. Existing repos are
# never auto-committed (the user commits the kit; see /onboard step 6).
if git -C "$TARGET" rev-parse HEAD >/dev/null 2>&1; then
  git -C "$TARGET" rev-parse --short HEAD > "$TARGET/.claude/state/changelog-last-hash"
elif git -C "$TARGET" rev-parse --git-dir >/dev/null 2>&1; then
  if git -C "$TARGET" add -A && git -C "$TARGET" commit -q -m "chore: claudex onboarding baseline"; then
    BASE="$(git -C "$TARGET" rev-parse --short HEAD)"
    echo "$BASE" > "$TARGET/.claude/state/changelog-last-hash"
    echo "created onboarding baseline commit $BASE"
  else
    echo "WARN: baseline commit failed (git identity?) — changelog-last-hash not seeded" >&2
  fi
else
  echo "WARN: $TARGET is not a git repo — run 'git init -b main' first (see /onboard step 1)" >&2
fi
echo "kit installed in $TARGET"
