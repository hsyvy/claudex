#!/usr/bin/env bash
# memory-sync.sh — the per-project staleness/drift reconciler.
#
#   memory-sync.sh <repo-path> [--quiet] [--write-report]
#
# Curated memory rots silently: the contract "scripts/hooks write truth; the model
# only curates" only holds if drift is *detectable*. This is the detector. It is
# strictly READ-ONLY — it NEVER edits curated files, it only reports — so a run
# leaves `git status` clean (the optional --write-report file is gitignored).
#
# It checks three kinds of drift and emits a Markdown report to stdout:
#
#   Stale          A curated file declares `source_commit` + `tracks:` globs, and
#                  `git log <source_commit>..HEAD -- <globs>` is non-empty — i.e.
#                  the code it summarizes moved since it was last verified.
#   Broken routing _index/map.md or _index/task-routing.md points at a memory file
#                  that does not exist on disk.
#   Uncurated      The journal has events newer than the last curation (a
#                  `last_curated:` marker in _index/current.md, else newest
#                  episodes/*.md mtime).
#
# Exit: 1 if any drift is found (so claudex /sweep can gate on it), 0 if clean,
# 2 on usage/setup error. --quiet prints only the one-line summary.
#
# Frontmatter parsing contract (shared with the templates / memory-init.sh): read
# ONLY the leading frontmatter block — the lines between the first `---` and the
# next `---`. Never grep the whole file, or an in-body schema example (e.g. a
# fenced ```yaml block documenting the frontmatter) would be read as a real field.
#
# TWO on-disk frontmatter shapes are accepted, because agents commonly write the
# second (it mirrors the global memory `metadata:` envelope):
#
#   flat (kit-canonical)         block / metadata-nested (agent-written)
#     source_commit: <sha>         metadata:
#     tracks: ["src/**"]             source_commit: <sha>
#                                    tracks:
#                                      - src/**
#
# So keys are matched INDENT-TOLERANTLY (fm_value) and `tracks:` accepts an inline
# JSON array OR a YAML block list (parse_tracks). Without this, a block-nested
# source_commit/tracks reads as empty and the file is silently skipped — a false
# "0 stale" for an entire project (the bug this contract exists to prevent).
#
# Pure bash + git + standard Unix (sed/awk/grep/find/date/stat). No jq.
set -euo pipefail

usage() {
  sed -n '2,8p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

# ---- arg parsing -----------------------------------------------------------
REPO_RAW=""; QUIET=0; WRITE_REPORT=0
for arg in "$@"; do
  case "$arg" in
    -h|--help)      usage 0 ;;
    --quiet)        QUIET=1 ;;
    --write-report) WRITE_REPORT=1 ;;
    -*)             echo "memory-sync: unknown flag: $arg" >&2; usage 2 ;;
    *)              [ -z "$REPO_RAW" ] && REPO_RAW="$arg" || { echo "memory-sync: too many arguments" >&2; usage 2; } ;;
  esac
done
[ -n "$REPO_RAW" ] || usage 2
[ -d "$REPO_RAW" ] || { echo "memory-sync: not a directory: $REPO_RAW" >&2; exit 2; }
REPO="$(cd "$REPO_RAW" && pwd)"            # absolute, tolerates spaces
MEM="$REPO/.agent-memory"
JDIR="$MEM/journal"
[ -d "$MEM" ] || { echo "memory-sync: no .agent-memory/ in $REPO (run memory-init.sh first)" >&2; exit 2; }

IS_GIT=0
git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 && IS_GIT=1

# ---- frontmatter helpers ---------------------------------------------------
# Print ONLY the leading frontmatter block (between the first `---` and the next).
# A trailing carriage return is stripped from every line first, so a file saved
# with CRLF endings ("---\r" != "---") is not silently treated as having no
# frontmatter — which would skip a stale file and report it clean.
frontmatter() {
  awk '
    { sub(/\r$/, "") }
    NR==1 && $0 != "---" { exit }      # no frontmatter block at all
    NR==1 { in_fm=1; next }
    in_fm && $0 == "---" { exit }
    in_fm { print }
  ' "$1"
}

# Print the value of a scalar key from frontmatter text on stdin. Indent-tolerant:
# matches the key at column 0 (flat schema) OR indented under a `metadata:`
# envelope (block schema). Without the leading-whitespace tolerance a nested
# source_commit/last_verified reads as empty and the file is silently skipped.
fm_value() {  # fm_value <key>   (frontmatter on stdin)
  sed -n "s/^[[:space:]]*$1:[[:space:]]*\(.*\)$/\1/p" | head -n1
}

# Emit one tracks glob per line, reading the FULL frontmatter on stdin. Handles
# both shapes (see the parsing contract above):
#   inline array   tracks: ["src/**", "bin/"]      (`[]` or absent -> nothing)
#   block list     tracks:\n  - src/**\n  - bin/    (often nested under metadata:)
# The block list is the YAML list items (`<indent>- glob`, quoted or bare) on the
# lines after `tracks:`, up to the first non-list line (a sibling key / block end).
parse_tracks() {  # frontmatter on stdin
  awk '
    !found && /^[[:space:]]*tracks:[[:space:]]*/ {
      found=1
      rest=$0; sub(/^[[:space:]]*tracks:[[:space:]]*/, "", rest)
      if (rest ~ /[^[:space:]]/) {                  # inline value on the tracks: line
        while (match(rest, /"[^"]*"/)) {            # pull JSON-array quoted strings
          print substr(rest, RSTART+1, RLENGTH-2)
          rest=substr(rest, RSTART+RLENGTH)
        }
        exit                                        # inline form: no block list follows
      }
      next                                          # empty value -> a block list follows
    }
    found {
      if (/^[[:space:]]*-[[:space:]]*/) {            # a YAML block-list item
        item=$0
        sub(/^[[:space:]]*-[[:space:]]*/, "", item) # strip the "  - " marker
        sub(/[[:space:]]+#.*$/, "", item)           # strip a trailing " # comment" (YAML): an
                                                    # un-stripped comment becomes part of the glob,
                                                    # matches nothing, and SILENTLY hides staleness
        sub(/[[:space:]]+$/, "", item)              # strip trailing whitespace
        sub(/^"/, "", item); sub(/"$/, "", item)    # strip optional surrounding quotes
        if (item ~ /[^[:space:]]/) print item
        next
      }
      exit                                          # non-list line -> end of tracks
    }
  '
}

# Print "yes" iff `tracks:` resolves to the empty opt-out `[]` — written either
# inline (`tracks: []`) or as a block scalar (`tracks:\n    []`, which the block /
# metadata-nested schema uses). Frontmatter on stdin. Used to tell a legitimate
# "tracks nothing" file apart from a genuinely malformed tracks: (so the former is
# skipped silently and only the latter warns).
tracks_is_optout() {  # frontmatter on stdin
  awk '
    !f && /^[[:space:]]*tracks:[[:space:]]*/ {
      f=1; v=$0; sub(/^[[:space:]]*tracks:[[:space:]]*/, "", v); gsub(/[[:space:]]/, "", v)
      if (v != "") { if (v == "[]") print "yes"; exit }   # inline value present
      next                                                # empty inline -> inspect block
    }
    f {
      v=$0; gsub(/[[:space:]]/, "", v)
      if (v == "") next                                   # skip blank lines
      if (v == "[]") print "yes"                          # block-scalar [] opt-out
      exit                                                # first content line decides
    }
  '
}

# ---- portable time helpers -------------------------------------------------
mtime_iso() {  # file -> ISO-8601 UTC string (lexically comparable to journal ts)
  local e
  e="$(stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null)" || return 1
  date -r "$e" -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$e" +%Y-%m-%dT%H:%M:%SZ
}

# Newest "ts" across every journal/*.jsonl (lexical max works for ISO-8601 Z).
newest_journal_ts() {
  local f
  for f in "$JDIR"/*.jsonl; do
    [ -f "$f" ] || continue
    grep -oE '"ts":"[^"]*"' "$f"
  done 2>/dev/null | sed -E 's/.*"ts":"([^"]*)".*/\1/' | sort | tail -n1
}

# The instant memory was last curated, or empty if it cannot be determined.
last_curated_ts() {
  local cur="$MEM/_index/current.md" val newest="" f m
  if [ -f "$cur" ]; then
    val="$(sed -n 's/^[[:space:]]*last_curated:[[:space:]]*\(.*\)$/\1/p' "$cur" | head -n1 \
           | tr -d '"' | sed 's/[[:space:]]*$//')"
    if [ -n "$val" ]; then
      # A date-only marker means "curated as of end of that day" — normalize so
      # same-day journal events are not spuriously flagged uncurated.
      case "$val" in *T*) printf '%s' "$val" ;; *) printf '%sT23:59:59Z' "$val" ;; esac
      return 0
    fi
  fi
  if [ -d "$MEM/episodes" ]; then
    for f in "$MEM"/episodes/*.md; do
      [ -f "$f" ] || continue
      m="$(mtime_iso "$f")" || continue
      [ "$m" \> "$newest" ] && newest="$m"
    done
  fi
  [ -n "$newest" ] && { printf '%s' "$newest"; return 0; }
  return 1
}

# ---- 1. staleness ----------------------------------------------------------
STALE=()        # human-readable lines for the report
WARN=()         # non-fatal advisories (malformed / unverifiable curated files)

check_staleness() {
  [ "$IS_GIT" -eq 1 ] || { WARN+=("staleness skipped: $REPO is not a git work tree"); return; }
  local file fm sc tracks_raw rel
  while IFS= read -r file; do
    fm="$(frontmatter "$file")"
    [ -n "$fm" ] || continue                       # raw note (no frontmatter) — skip
    rel="${file#$REPO/}"
    sc="$(printf '%s\n' "$fm" | fm_value source_commit)"
    # Collect this file's tracks globs (inline array OR block list) into an array.
    local globs=() g
    while IFS= read -r g; do [ -n "$g" ] && globs+=("$g"); done < <(printf '%s\n' "$fm" | parse_tracks)
    if [ "${#globs[@]}" -eq 0 ]; then
      # No globs. An empty `tracks: []` — inline OR block-scalar (`tracks:\n  []`) —
      # or an absent tracks: is an intentional opt-out (index files / fresh
      # templates): skip silently. But a `tracks:` that is present and not `[]`, yet
      # still parsed to no globs, is a real authoring bug (a malformed list): warn
      # rather than silently treat it as tracking nothing — but only when a
      # source_commit exists to anchor against.
      if printf '%s\n' "$fm" | grep -qE '^[[:space:]]*tracks:' \
         && [ -z "$(printf '%s\n' "$fm" | tracks_is_optout)" ] \
         && [ -n "$sc" ] && [ "$sc" != "none" ]; then
        WARN+=("$rel: tracks: present but parsed to no globs — check the frontmatter (treated as tracking nothing)")
      fi
      continue
    fi
    if [ -z "$sc" ] || [ "$sc" = "none" ]; then
      WARN+=("$rel: has tracks: but no source_commit — cannot verify staleness")
      continue
    fi
    if ! git -C "$REPO" cat-file -e "${sc}^{commit}" 2>/dev/null; then
      WARN+=("$rel: source_commit ${sc:0:12} not found in repo history — cannot verify staleness")
      continue
    fi
    # Commits touching ANY tracked glob since the file was last verified.
    local hashes lv n short
    hashes="$(git -C "$REPO" log --format=%h "${sc}..HEAD" -- "${globs[@]}" 2>/dev/null || true)"
    if [ -n "$hashes" ]; then
      n="$(printf '%s\n' "$hashes" | grep -c .)"
      lv="$(printf '%s\n' "$fm" | fm_value last_verified)"
      short="$(printf '%s' "$hashes" | tr '\n' ' ' | sed 's/ $//')"
      # Cap the displayed hash list so a long window stays readable.
      if [ "$n" -gt 10 ]; then
        short="$(printf '%s\n' "$hashes" | head -n10 | tr '\n' ' ' | sed 's/ $//') …"
      fi
      STALE+=("\`$rel\` — $n commit(s) touched tracked paths since last_verified (${lv:-unknown}): $short")
    fi
  done < <(find "$MEM" -type f -name '*.md' ! -path "$JDIR/*" ! -name 'sync-report.md' | sort)
}

# ---- 2. broken routing -----------------------------------------------------
BROKEN=()

# Resolve a routing token to an on-disk path if it looks like a memory reference,
# else print nothing. Memory refs are either `.agent-memory/...` (repo-relative)
# or a `<memory-dir>/...file.ext` path (relative to .agent-memory/).
resolve_memory_ref() {  # resolve_memory_ref <token>  -> path | (nothing)
  local tok="$1"
  case "$tok" in
    *" "*) return ;;                               # has spaces -> prose, not a path
  esac
  case "$tok" in
    .agent-memory/*) printf '%s/%s' "$REPO" "$tok"; return ;;
  esac
  local first="${tok%%/*}"
  case "$tok" in */*) ;; *) return ;; esac          # must be a path with a dir
  case "$first" in
    _index|codebase|decisions|design|maintenance|artifacts) ;;
    *) return ;;                                    # not a memory subdir
  esac
  case "${tok##*/}" in *.*) ;; *) return ;; esac     # basename must look like a file
  printf '%s/%s' "$MEM" "$tok"
}

check_routing() {
  local idx f tok target seen=""
  for idx in _index/map.md _index/task-routing.md; do
    f="$MEM/$idx"
    [ -f "$f" ] || continue
    # Candidate tokens: backtick-quoted spans and markdown-link targets.
    while IFS= read -r tok; do
      [ -n "$tok" ] || continue
      tok="${tok#\`}"; tok="${tok%\`}"             # strip backticks
      tok="${tok#](}"; tok="${tok%)}"             # strip markdown-link wrapper
      tok="${tok%.}"; tok="${tok%,}"; tok="${tok%\)}"   # trailing sentence punctuation
      target="$(resolve_memory_ref "$tok")"
      [ -n "$target" ] || continue
      [ -e "$target" ] && continue
      case "$seen" in *"|$idx::$tok|"*) continue ;; esac   # dedupe per (file, token)
      seen="$seen|$idx::$tok|"
      BROKEN+=("\`$idx\` -> \`$tok\` (no such file)")
    done < <(grep -oE '`[^`]+`|\]\([^)]+\)' "$f" 2>/dev/null)
  done
}

# ---- 3. uncurated work -----------------------------------------------------
UNCURATED=()

check_uncurated() {
  local newest_j cur_ts n ts f baseline
  newest_j="$(newest_journal_ts)" || true
  [ -n "$newest_j" ] || return 0                    # empty journal -> nothing to curate
  if cur_ts="$(last_curated_ts)"; then
    baseline="last curation ($cur_ts)"
  else
    # No curation baseline at all (no last_curated: marker, no episodes/*.md) yet
    # the journal HAS events: none of them have been curated. Use an empty
    # threshold (every ts sorts after "") so ALL events are counted — never
    # silently report "no uncurated work" when there is in fact uncurated work.
    cur_ts=""
    baseline="no curation baseline (no last_curated: marker or episodes/*.md)"
  fi
  [ "$newest_j" \> "$cur_ts" ] || return 0          # journal not ahead of curation
  n=0
  while IFS= read -r ts; do
    [ -n "$ts" ] || continue
    [ "$ts" \> "$cur_ts" ] && n=$((n+1))
  done < <(for f in "$JDIR"/*.jsonl; do [ -f "$f" ] && grep -oE '"ts":"[^"]*"' "$f"; done 2>/dev/null \
           | sed -E 's/.*"ts":"([^"]*)".*/\1/')
  [ "$n" -gt 0 ] && UNCURATED+=("$n uncurated journal event(s) since $baseline; newest event $newest_j")
  return 0
}

# ---- run -------------------------------------------------------------------
# These populate the report arrays as a side effect; their return status is
# meaningless. The `|| true` also makes `set -e` ignored within each body (bash:
# -e is suppressed for a function invoked in a `||`/`&&` list), so a benign
# non-zero from a guard like `[ -n "$x" ] || return` never aborts the whole run.
check_staleness || true
check_routing   || true
check_uncurated || true

DRIFT=$(( ${#STALE[@]} + ${#BROKEN[@]} + ${#UNCURATED[@]} ))

# ---- report ----------------------------------------------------------------
emit_report() {
  printf '# memory-sync report\n\n'
  printf 'Repo: `%s`\n\n' "$REPO"
  if [ "$DRIFT" -eq 0 ]; then
    printf '**No drift detected.** Curated memory is consistent with the code it tracks.\n'
  fi

  printf '\n## Stale\n\n'
  if [ "${#STALE[@]}" -eq 0 ]; then printf '_None._\n'; else
    local s; for s in "${STALE[@]}"; do printf -- '- %s\n' "$s"; done
  fi

  printf '\n## Broken routing\n\n'
  if [ "${#BROKEN[@]}" -eq 0 ]; then printf '_None._\n'; else
    local b; for b in "${BROKEN[@]}"; do printf -- '- %s\n' "$b"; done
  fi

  printf '\n## Uncurated\n\n'
  if [ "${#UNCURATED[@]}" -eq 0 ]; then printf '_None._\n'; else
    local u; for u in "${UNCURATED[@]}"; do printf -- '- %s\n' "$u"; done
  fi

  if [ "${#WARN[@]}" -gt 0 ]; then
    printf '\n## Warnings (non-fatal)\n\n'
    local w; for w in "${WARN[@]}"; do printf -- '- %s\n' "$w"; done
  fi
}

SUMMARY="memory-sync: ${#STALE[@]} stale, ${#BROKEN[@]} broken routing, ${#UNCURATED[@]} uncurated"
[ "$DRIFT" -eq 0 ] && SUMMARY="memory-sync: clean (no drift)"

if [ "$QUIET" -eq 1 ]; then
  printf '%s\n' "$SUMMARY"
else
  emit_report
  printf '\n%s\n' "$SUMMARY"
fi

if [ "$WRITE_REPORT" -eq 1 ]; then
  # Written under _index/ but gitignored (see memory-init.sh / .gitignore), so a
  # run with --write-report still leaves `git status` clean.
  emit_report > "$MEM/_index/sync-report.md"
  [ "$QUIET" -eq 1 ] || printf 'wrote %s\n' "${MEM#$REPO/}/_index/sync-report.md"
fi

[ "$DRIFT" -eq 0 ]
