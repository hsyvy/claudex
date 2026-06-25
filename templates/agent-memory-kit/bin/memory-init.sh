#!/usr/bin/env bash
# memory-init.sh — idempotent scaffolder for a project-local .agent-memory/ kit.
#
#   memory-init.sh <repo-path>                 scaffold the minimal core
#   memory-init.sh <repo-path> --add adr [title]    add a numbered decision record
#   memory-init.sh <repo-path> --add design <slug>  add a feature-design doc
#
# Minimal-core, grow-on-demand: scaffold creates ONLY the files that always carry
# real value. ADRs and designs are added on demand via --add. A second run never
# clobbers existing curated content — it creates only what is missing.
#
# The primary read path is the target repo's committed CLAUDE.md, into which this
# installs a pointer to .agent-memory/MEMORY.md (the eager boot index). It also
# points Claude Code's native autoMemoryDirectory at <repo>/.agent-memory, where
# the native loader expects that same MEMORY.md — both paths converge on it. No
# custom loader. Pure bash + standard Unix; no jq required.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT_ROOT="$(dirname "$SCRIPT_DIR")"
TEMPLATES="$KIT_ROOT/templates"

usage() {
  sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

[ $# -ge 1 ] || usage 1
case "${1:-}" in -h|--help) usage 0 ;; esac

REPO_RAW="$1"; shift
[ -d "$REPO_RAW" ] || { echo "memory-init: not a directory: $REPO_RAW" >&2; exit 1; }
REPO="$(cd "$REPO_RAW" && pwd)"            # absolute, tolerates spaces
MEM="$REPO/.agent-memory"

TODAY="$(date -u +%Y-%m-%d)"
# --verify --quiet prints nothing on an unborn HEAD (a plain `rev-parse HEAD`
# echoes "HEAD" to stdout AND fails, which would inject a newline into HEAD_SHA).
HEAD_SHA="$(git -C "$REPO" rev-parse --verify --quiet HEAD 2>/dev/null || true)"
HEAD_SHA="${HEAD_SHA:-none}"
PROJECT_ID="$(basename "$REPO")"

# Fill template placeholders while copying. Extra "key=value" pairs do further
# replacements (used by --add for NNNN). Values here contain no sed-special chars.
# One -e per substitution — portable across BSD (macOS) and GNU sed.
fill_template() {
  local src="$1" dst="$2"; shift 2
  local -a args=( -e "s|__LAST_VERIFIED__|$TODAY|g" \
                  -e "s|__SOURCE_COMMIT__|$HEAD_SHA|g" \
                  -e "s|__TRACKS__|[]|g" )
  local pair
  for pair in "$@"; do
    args+=( -e "s|${pair%%=*}|${pair#*=}|g" )
  done
  mkdir -p "$(dirname "$dst")"
  sed "${args[@]}" "$src" > "$dst"
}

# Copy a template into the memory root only if the destination is absent.
copy_if_missing() {
  local rel="$1"
  if [ -e "$MEM/$rel" ]; then
    echo "  skip (exists): $rel"
  else
    fill_template "$TEMPLATES/$rel" "$MEM/$rel"
    echo "  create: $rel"
  fi
}

# ---- --add subcommands -----------------------------------------------------
if [ "${1:-}" = "--add" ]; then
  TYPE="${2:-}"
  case "$TYPE" in
    adr)
      mkdir -p "$MEM/decisions"
      max=0
      for f in "$MEM"/decisions/adr-[0-9][0-9][0-9][0-9]*.md; do
        [ -e "$f" ] || continue
        n="$(basename "$f" | sed -n 's/^adr-\([0-9][0-9][0-9][0-9]\).*/\1/p')"
        if [ -n "$n" ] && [ "$((10#$n))" -gt "$max" ]; then max="$((10#$n))"; fi
      done
      num="$(printf '%04d' "$((max + 1))")"
      shift 2 || true
      title="${*:-untitled}"
      slug="$(printf '%s' "$title" | tr '[:upper:] ' '[:lower:]-' | tr -cd 'a-z0-9-')"
      dst="$MEM/decisions/adr-$num-${slug:-untitled}.md"
      fill_template "$TEMPLATES/decisions/adr-NNNN.md" "$dst" "NNNN=$num"
      echo "create: ${dst#$REPO/}"
      exit 0 ;;
    design)
      slug="${3:-feature}"
      slug="$(printf '%s' "$slug" | tr '[:upper:] ' '[:lower:]-' | tr -cd 'a-z0-9-')"
      mkdir -p "$MEM/design"
      dst="$MEM/design/${slug:-feature}.md"
      [ -e "$dst" ] && { echo "exists: ${dst#$REPO/}"; exit 0; }
      fill_template "$TEMPLATES/design/feature-design.md" "$dst"
      echo "create: ${dst#$REPO/}"
      exit 0 ;;
    *) echo "memory-init: unknown --add type: ${TYPE:-<none>} (want: adr|design)" >&2; exit 1 ;;
  esac
fi

# ---- scaffold the minimal core --------------------------------------------
echo "memory-init: scaffolding $MEM"
mkdir -p "$MEM/journal"

# MEMORY.md is the eager boot index: the FIRST file any agent reads (and the file
# the native autoMemoryDirectory loader expects). Both read paths converge here.
copy_if_missing "MEMORY.md"
copy_if_missing "_index/current.md"
copy_if_missing "_index/map.md"
copy_if_missing "_index/task-routing.md"
copy_if_missing "codebase/repo-map.md"
copy_if_missing "codebase/architecture.md"
copy_if_missing "codebase/conventions.md"

# manifest.json — create only if missing (never clobber a curated one).
MANIFEST="$MEM/manifest.json"
if [ -e "$MANIFEST" ]; then
  echo "  skip (exists): manifest.json"
else
  cat > "$MANIFEST" <<EOF
{
  "schema_version": "1.0",
  "project_id": "$PROJECT_ID",
  "project_type": "coding",
  "memory_root": ".agent-memory",
  "privacy": { "store_secrets": false, "project_local_only": true },
  "boot_files": ["MEMORY.md", "_index/current.md", "_index/map.md", "_index/task-routing.md"]
}
EOF
  echo "  create: manifest.json"
fi

# ---- point native autoMemoryDirectory at .agent-memory --------------------
# Merge into <repo>/.claude/settings.local.json without destroying other keys.
SETTINGS="$REPO/.claude/settings.local.json"
mkdir -p "$REPO/.claude"
# JSON-escape the path value: backslash first, then double-quote (a path may
# legitimately contain either; an unescaped " or \ would break the JSON).
JSON_MEM="$MEM"
JSON_MEM="${JSON_MEM//\\/\\\\}"
JSON_MEM="${JSON_MEM//\"/\\\"}"
# "Compact" content (whitespace stripped) so an empty object is detected whether
# it is {}, { }, or split across lines. Guard the input redirect with -f: on a
# fresh repo the file does not exist yet, and a bare `< "$SETTINGS"` redirect
# failure is reported by the shell itself (the command's 2>/dev/null cannot catch
# it), printing a spurious "no such file or directory".
COMPACT="$([ -f "$SETTINGS" ] && tr -d '[:space:]' < "$SETTINGS" 2>/dev/null || true)"
if [ ! -s "$SETTINGS" ] || [ "$COMPACT" = "{}" ]; then
  cat > "$SETTINGS" <<EOF
{
  "autoMemoryDirectory": "$JSON_MEM"
}
EOF
  echo "  settings.local.json: set autoMemoryDirectory"
elif grep -q '"autoMemoryDirectory"' "$SETTINGS"; then
  # Replace the existing value. The value is a JSON string that may itself contain
  # an escaped quote (\"), so match a full JSON string — (\\.|[^"\\])* — not the
  # naive "[^"]*". A ^A (SOH) delimiter is used because the pattern needs a literal
  # | for alternation, and no filesystem path contains a control character.
  # Escape the (already JSON-escaped) value for the sed RHS: backslash then &.
  SED_RHS="${JSON_MEM//\\/\\\\}"; SED_RHS="${SED_RHS//&/\\&}"
  D=$'\001'
  sed -E -i.bak "s${D}\"autoMemoryDirectory\"[[:space:]]*:[[:space:]]*\"(\\\\.|[^\"\\\\])*\"${D}\"autoMemoryDirectory\": \"${SED_RHS}\"${D}" "$SETTINGS"
  rm -f "$SETTINGS.bak"
  echo "  settings.local.json: updated autoMemoryDirectory"
else
  # Insert immediately after the opening brace CHARACTER, so it is valid for both
  # pretty-printed and inline objects. The value comes via ENVIRON (not -v) to
  # avoid awk's backslash-escape processing mangling the JSON escaping.
  J="$JSON_MEM" awk '
    BEGIN { key = "\"autoMemoryDirectory\": \"" ENVIRON["J"] "\"," }
    !done {
      p = index($0, "{")
      if (p > 0) { print substr($0,1,p) "\n  " key substr($0,p+1); done=1; next }
    }
    { print }
  ' "$SETTINGS" > "$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"
  echo "  settings.local.json: inserted autoMemoryDirectory"
fi

# ---- gitignore: keep journal/episodes/run artifacts out of git ------------
GITIGNORE="$REPO/.gitignore"
[ -e "$GITIGNORE" ] || : > "$GITIGNORE"
for line in "/.agent-memory/journal/" "/.agent-memory/episodes/" "/.agent-memory/artifacts/runs/" "/.agent-memory/_index/sync-report.md"; do
  if grep -qxF "$line" "$GITIGNORE" 2>/dev/null; then
    echo "  skip (gitignored): $line"
  else
    printf '%s\n' "$line" >> "$GITIGNORE"
    echo "  gitignore += $line"
  fi
done

# ---- install the read/update protocol into the target repo's CLAUDE.md --------
# CLAUDE.md is the PRIMARY, agent-agnostic entry point: every session loads it,
# so this is what tells ANY worker (claudex, plain claude, Cursor, a teammate) to
# read .agent-memory/MEMORY.md. Marker-guarded by the heading so a re-run is a
# no-op — mirrors the gitignore/settings idempotency above. Content stays lazy in
# .agent-memory/; this block carries only the pointer + protocol, never facts.
CLAUDE_MD="$REPO/CLAUDE.md"
# Marker-match must be ANCHORED to the start of a line: an unanchored substring
# match would false-skip a CLAUDE.md that merely *quotes* the heading text, and
# then never install the block. Match the heading at column 0 only.
if [ -f "$CLAUDE_MD" ] && grep -q '^## Project memory' "$CLAUDE_MD"; then
  echo "  skip (CLAUDE.md already has memory protocol)"
else
  # Separate from any preceding content with exactly one blank line. The existing
  # file may or may not end in a newline; guarantee the heading lands at column 0
  # after a blank line in both cases. Append, never clobber — a repo's CLAUDE.md
  # holds other instructions.
  if [ -s "$CLAUDE_MD" ]; then
    if [ -n "$(tail -c1 "$CLAUDE_MD")" ]; then
      printf '\n\n' >> "$CLAUDE_MD"   # no trailing newline: terminate line + blank line
    else
      printf '\n' >> "$CLAUDE_MD"     # ends in newline: add the blank line
    fi
  fi
  cat >> "$CLAUDE_MD" <<'EOF'
## Project memory — `.agent-memory/`

This project's durable memory lives in `.agent-memory/`. **Start every task by reading `.agent-memory/MEMORY.md`** (the boot index) — it routes you to current state, per-task reading, and recurring defect classes. Read only what the task needs.

**Before you finish**, update the curated `.agent-memory/` files for any durable fact you introduced (a new/changed command, module responsibility, architecture constraint, reusable helper, defect class, artifact path, or project-state change) and bump their `last_verified`/`source_commit`. The journal is written automatically by a hook — never hand-edit it.
EOF
  echo "  CLAUDE.md: installed memory protocol block"
fi

echo "memory-init: done. Boot index: ${MEM#$REPO/}/MEMORY.md"
