#!/bin/bash
# doctor.sh — verify environment, map registered remotes to local clones,
# rebuild paths.local.json, flag ABSENT projects, materialize machine-local
# project settings (autoMemoryDirectory needs an absolute path per machine).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ROOTS=("${HOME}/Projects")

echo "== claudex doctor =="
command -v claude >/dev/null && echo "ok: claude CLI" || echo "MISSING: claude CLI"
command -v codex >/dev/null && echo "ok: codex CLI" || echo "MISSING: codex CLI"
command -v jq >/dev/null && echo "ok: jq" || { echo "MISSING: jq (brew install jq)"; exit 1; }
# bin/claudex-data (the structured-data parser) is the only runtime dep beyond jq.
if command -v python3 >/dev/null && python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null; then
  echo "ok: python3 ($(python3 -V 2>&1 | awk '{print $2}')) — bin/claudex-data"
else
  echo "MISSING: python3 >= 3.9 — bin/claudex-data needs it (xcode-select --install or brew install python)"
fi
command -v gtimeout >/dev/null && echo "ok: gtimeout" || echo "warn: no gtimeout (brew install coreutils) — dispatches run without timeout"

# Headless dispatch auth: the long-lived OAuth token dispatch.sh/review.sh inject
# so detached workers don't hit the ~20h Keychain 401. (bin/lib/claude-auth.sh)
if source "$ROOT/bin/lib/claude-auth.sh" 2>/dev/null; then
  AUTH_FILE="$(claudex_oauth_token_file)"
  if [ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
    echo "ok: headless OAuth token (CLAUDE_CODE_OAUTH_TOKEN set in env)"
  elif [ -s "$AUTH_FILE" ]; then
    echo "ok: headless OAuth token ($AUTH_FILE)"
  else
    echo "warn: no headless OAuth token — detached dispatches 401 ~20h after 'claude login'. Fix once: bin/setup-auth-token.sh"
  fi
fi

# Codex dispatch auth: read-only consult/review already use this helper; the
# dispatch driver also relies on it when a dossier opts into `driver: codex`.
if source "$ROOT/bin/lib/codex-common.sh" 2>/dev/null; then
  if codex_preflight >/dev/null 2>&1; then
    echo "ok: codex auth"
  else
    echo "warn: codex CLI/auth not ready — run 'codex login' or set CODEX_API_KEY/OPENAI_API_KEY before using driver: codex"
  fi
fi

# Build remote -> path map of everything cloned under the roots
TMP_SCAN="$(mktemp)"
for root in "${ROOTS[@]}"; do
  for d in "$root"/*/; do
    [ -e "$d/.git" ] || continue   # -e not -d: worktrees/submodules have a .git file
    remote="$(git -C "$d" remote get-url origin 2>/dev/null || true)"
    printf '%s\t%s\n' "${remote:-no-remote}" "${d%/}" >> "$TMP_SCAN"
  done
done

# For each registered dossier, resolve its remote to a local path
TMP_MAP="$(mktemp)"
for dossier in "$ROOT"/registry/*.md; do
  base="$(basename "$dossier")"
  [ "$base" = "INDEX.md" ] && continue
  name="${base%.md}"
  remote="$(grep -E '^remote:' "$dossier" | head -1 | sed 's/^remote:[[:space:]]*//')"
  dp="$(grep -E '^default_path:' "$dossier" | head -1 | sed 's/^default_path:[[:space:]]*//' | sed "s|^~|$HOME|")"

  # Prefer the dossier's default_path when it exists and its remote matches —
  # a twin clone of the same remote (e.g. a -bk backup) must not win over it.
  path=""
  if [ -n "$dp" ] && [ -d "$dp" ]; then
    dpr="$(git -C "$dp" remote get-url origin 2>/dev/null || echo no-remote)"
    [ "$dpr" = "$remote" ] && path="$dp"
  fi
  # Otherwise resolve by remote from the scan (discovery on a new machine)
  [ -z "$path" ] && path="$(awk -F'\t' -v r="$remote" '$1==r{print $2; exit}' "$TMP_SCAN")"
  # Last resort: default_path even if its remote could not be verified
  if [ -z "$path" ] && [ -n "$dp" ] && [ -d "$dp" ]; then path="$dp"; fi

  dups="$(awk -F'\t' -v r="$remote" '$1==r' "$TMP_SCAN" | wc -l | tr -d ' ')"
  [ "${dups:-0}" -gt 1 ] && echo "warn: $name — $dups local clones share remote $remote; using $path"
  if [ -n "$path" ]; then
    echo "ok: $name -> $path"
    printf '%s\t%s\n' "$name" "$path" >> "$TMP_MAP"
  else
    echo "ABSENT: $name (remote: ${remote:-?}) — plan-only on this machine"
  fi
done

# Write paths.local.json via jq (never by string concatenation) and a temp file,
# so a failure can't truncate the existing map.
if jq -Rn '[inputs | split("\t") | {(.[0]): .[1]}] | add // {}' < "$TMP_MAP" > "$ROOT/paths.local.json.tmp"; then
  mv "$ROOT/paths.local.json.tmp" "$ROOT/paths.local.json"
  echo "wrote paths.local.json"
else
  rm -f "$ROOT/paths.local.json.tmp"
  echo "ERROR: failed to build paths.local.json — kept the previous map" >&2
fi

# Per resolved project with the kit installed: ensure machine-local settings
# and that the kit hooks are present and executable.
while IFS=$'\t' read -r name path; do
  [ -d "$path/.claude" ] || [ -d "$path/.codex" ] || continue
  if [ -d "$path/.claude" ]; then
    SL="$path/.claude/settings.local.json"
    [ -f "$SL" ] || echo '{}' > "$SL"
    # Prefer the in-repo .agent-memory/ (the v2 layer) when present; else the legacy memory/.
    mem="$path/.agent-memory"; [ -d "$mem" ] || mem="$path/memory"
    if jq --arg m "$mem" '.autoMemoryDirectory = $m' "$SL" > "$SL.tmp" 2>/dev/null; then
      mv "$SL.tmp" "$SL"
    else
      rm -f "$SL.tmp"
      echo "warn: $name — could not update $SL" >&2
    fi
  fi
  if [ -d "$path/.agent-shared/hooks" ]; then
    [ -L "$path/.claude/hooks" ] || echo "warn: $name — .claude/hooks is not symlinked to .agent-shared/hooks (re-run bin/install-kit.sh for new-layout installs)"
    [ -L "$path/.codex/hooks" ] || echo "warn: $name — .codex/hooks is not symlinked to .agent-shared/hooks (re-run bin/install-kit.sh)"
  else
    echo "warn: $name — missing .agent-shared/hooks (re-run bin/install-kit.sh)"
  fi
  [ -f "$path/.codex/config.toml" ] || echo "warn: $name — missing .codex/config.toml (re-run bin/install-kit.sh)"
  [ -f "$path/.codex/hooks.json" ] || echo "warn: $name — missing .codex/hooks.json (re-run bin/install-kit.sh)"
  [ -f "$path/AGENTS.md" ] || echo "warn: $name — missing AGENTS.md (re-run bin/install-kit.sh)"
  for hook in append-changelog.sh append-session-log.sh guard-changelog.sh; do
    if [ -e "$path/.claude/hooks" ] && [ ! -x "$path/.claude/hooks/$hook" ]; then
      echo "warn: $name — kit hook missing or not executable: .claude/hooks/$hook (re-run bin/install-kit.sh)"
    fi
    if [ -e "$path/.codex/hooks" ] && [ ! -x "$path/.codex/hooks/$hook" ]; then
      echo "warn: $name — kit hook missing or not executable: .codex/hooks/$hook (re-run bin/install-kit.sh)"
    fi
  done
  if [ -d "$path/.agent-memory" ]; then
    [ -x "$path/.claude/hooks/journal-append.sh" ] || echo "warn: $name — has .agent-memory/ but journal hook missing: .claude/hooks/journal-append.sh (re-run bin/install-kit.sh)"
    [ -x "$path/.codex/hooks/journal-append.sh" ] || echo "warn: $name — has .agent-memory/ but journal hook missing: .codex/hooks/journal-append.sh (re-run bin/install-kit.sh)"
  fi
done < "$TMP_MAP"

rm -f "$TMP_SCAN" "$TMP_MAP"
