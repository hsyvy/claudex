#!/usr/bin/env bash
# memory-sync.sh — per-project memory staleness/drift reconciler (+ commit re-stamp).
#
#   memory-sync.sh <repo-path> [--quiet] [--write-report]    report drift (read-only)
#   memory-sync.sh <repo-path> --bump-to-head [<file>...]    re-stamp to HEAD (writes)
#
# Curated memory rots silently: the contract "scripts/hooks write truth; the model
# only curates" only holds if drift is *detectable*. This is the detector. In the
# default (report) mode it is strictly READ-ONLY — it NEVER edits curated files, it
# only reports — so a run leaves `git status` clean (the optional --write-report
# file is gitignored). The one mutating mode is `--bump-to-head` (see below).
#
# It checks three kinds of drift and emits a Markdown report to stdout:
#
#   Stale          A curated file declares `source_commit` + `tracks:` git
#                  pathspecs (path globs like `src/**`, NOT bare labels), and
#                  `git log <source_commit>..HEAD -- <globs>` is non-empty — i.e.
#                  the code it summarizes moved since it was last verified. A
#                  tracks entry that matches no path in history is warned (a bare
#                  label / wrong path can never flag stale — a silent false-clean).
#   Broken routing _index/map.md or _index/task-routing.md points at a memory file
#                  that does not exist on disk.
#   Uncurated      The journal has events newer than the last curation (a
#                  `last_curated:` marker in _index/current.md, else newest
#                  episodes/*.md mtime).
#
# Exit: 1 if any drift is found (so claudex /sweep can gate on it), 0 if clean,
# 2 on usage/setup error. --quiet prints only the one-line summary.
#
# --bump-to-head re-stamps `source_commit: <HEAD>` AND `last_verified: <today UTC>`
# (a coherent pair — re-stamping only one re-creates the half-state this prevents)
# in the leading frontmatter of curated files, then exits WITHOUT a drift report.
# With no <file> args it re-stamps every curated file that tracks ≥1 glob (the
# staleness participants), so a round of curation can't half-miss one and leave a
# residual STALE. With <file> args it re-stamps exactly those (each must resolve to
# a file UNDER .agent-memory/). It edits ONLY the leading frontmatter block (never a
# body example) and only files whose value actually changes; run it AFTER curating
# the content those files describe (the stamp asserts "verified as of HEAD/now").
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
  sed -n '2,5p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

# ---- arg parsing -----------------------------------------------------------
# Positionals are collected into POS so the parse is order-independent: POS[0] is
# the repo, and (only in --bump-to-head mode) POS[1..] are the curated files to
# stamp. In report mode a second positional is the historical "too many arguments".
REPO_RAW=""; QUIET=0; WRITE_REPORT=0; BUMP=0; POS=()
for arg in "$@"; do
  case "$arg" in
    -h|--help)      usage 0 ;;
    --quiet)        QUIET=1 ;;
    --write-report) WRITE_REPORT=1 ;;
    --bump-to-head) BUMP=1 ;;
    -*)             echo "memory-sync: unknown flag: $arg" >&2; usage 2 ;;
    *)              POS+=("$arg") ;;
  esac
done
[ "${#POS[@]}" -ge 1 ] || usage 2
REPO_RAW="${POS[0]}"
# POS[1..] -> files to bump (bump mode only). Build the slice conditionally: a bare
# "${POS[@]:1}" on a one-element array trips `set -u` under bash 3.2 (macOS).
BUMP_FILES=()
[ "${#POS[@]}" -gt 1 ] && BUMP_FILES=("${POS[@]:1}")
if [ "$BUMP" -eq 0 ] && [ "${#BUMP_FILES[@]}" -gt 0 ]; then
  echo "memory-sync: too many arguments (extra positionals need --bump-to-head)" >&2; usage 2
fi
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

# ---- bump mode (the ONLY writer) -------------------------------------------
# Rewrite `source_commit:` (-> HEAD) and `last_verified:` (-> today) inside the
# LEADING frontmatter block of one file, in place, preserving indentation (flat OR
# metadata-nested) and any trailing CR. Only the value token changes — everything
# else stays byte-identical, and the file is rewritten only if a value differs.
# Returns: 0 changed, 1 unchanged, 2 on error.
stamp_file() {  # stamp_file <file> <sha> <today>
  local f="$1" sha="$2" today="$3" tmp
  tmp="$(mktemp 2>/dev/null || mktemp -t memsync-bump)" || return 2
  awk -v sc="$sha" -v lv="$today" '
    BEGIN { infm=0 }
    NR==1 {
      l=$0; sub(/\r$/,"",l)
      if (l=="---") { infm=1 }                      # frontmatter opens on line 1
      print; next                                   # line 1 itself carries no value
    }
    infm {
      l=$0; sub(/\r$/,"",l)
      if (l=="---") { infm=0; print; next }          # frontmatter closes
      cr=($0 ~ /\r$/)?"\r":""
      if (l ~ /^[[:space:]]*source_commit:[[:space:]]*/) {
        match(l,/^[[:space:]]*/); print substr(l,1,RLENGTH) "source_commit: " sc cr; next
      }
      if (l ~ /^[[:space:]]*last_verified:[[:space:]]*/) {
        match(l,/^[[:space:]]*/); print substr(l,1,RLENGTH) "last_verified: " lv cr; next
      }
      print; next
    }
    { print }                                        # body (post-frontmatter) verbatim
  ' "$f" > "$tmp" || { rm -f "$tmp"; return 2; }
  if cmp -s "$f" "$tmp"; then rm -f "$tmp"; return 1; fi
  cat "$tmp" > "$f"; rm -f "$tmp"; return 0           # cat> preserves perms/inode
}

# Re-stamp curated files to HEAD. With no <file> args, every curated file that
# tracks >=1 glob (the staleness participants) — so a curation round can't half-miss
# one and leave a residual STALE. Exits 2 on setup error; returns 0 otherwise.
do_bump() {
  [ "$IS_GIT" -eq 1 ] || { echo "memory-sync: --bump-to-head needs a git work tree: $REPO" >&2; exit 2; }
  local head_sha today
  head_sha="$(git -C "$REPO" rev-parse --verify HEAD 2>/dev/null || true)"
  [ -n "$head_sha" ] || { echo "memory-sync: --bump-to-head: $REPO has no HEAD commit to stamp" >&2; exit 2; }
  today="$(date -u +%Y-%m-%d)"

  local targets=() f abs d rel
  if [ "${#BUMP_FILES[@]}" -gt 0 ]; then
    # Named files: resolve (absolute / repo-relative / .agent-memory-relative), then
    # REFUSE anything outside .agent-memory/ — bump must never touch arbitrary repo
    # files. The realpath of the parent dir is prefix-checked against $MEM.
    local t
    for t in "${BUMP_FILES[@]}"; do
      case "$t" in
        /*)              f="$t" ;;
        .agent-memory/*) f="$REPO/$t" ;;
        *)               if [ -e "$MEM/$t" ]; then f="$MEM/$t"; else f="$REPO/$t"; fi ;;
      esac
      d="$(cd "$(dirname "$f")" 2>/dev/null && pwd)" || { echo "memory-sync: no such file: $t" >&2; exit 2; }
      abs="$d/$(basename "$f")"
      case "$abs" in "$MEM"/*) ;; *) echo "memory-sync: refusing to bump outside .agent-memory/: $t" >&2; exit 2 ;; esac
      # A symlinked final component would write THROUGH to its target (the parent dir
      # is realpath'd above, but not the file itself). Curated files are never
      # symlinks — refuse one rather than follow it out of tree.
      [ -L "$abs" ] && { echo "memory-sync: refusing to bump a symlink: $t" >&2; exit 2; }
      [ -f "$abs" ] || { echo "memory-sync: no such curated file: $t" >&2; exit 2; }
      targets+=("$abs")
    done
  else
    local fm ng g
    while IFS= read -r f; do
      fm="$(frontmatter "$f")"; [ -n "$fm" ] || continue
      ng=0
      while IFS= read -r g; do [ -n "$g" ] && ng=$((ng+1)); done < <(printf '%s\n' "$fm" | parse_tracks)
      [ "$ng" -ge 1 ] && targets+=("$f")
    done < <(find "$MEM" -type f -name '*.md' ! -path "$JDIR/*" ! -name 'sync-report.md' | sort)
  fi

  if [ "${#targets[@]}" -eq 0 ]; then
    [ "$QUIET" -eq 1 ] || echo "memory-sync: --bump-to-head: no curated files to stamp"
    return 0
  fi

  local nch=0 ntot=0 rc
  for f in "${targets[@]}"; do
    ntot=$((ntot+1)); rel="${f#$REPO/}"
    # A target with no source_commit: field is the silent half-miss this mode kills
    # (a file you meant to anchor but never did) — surface it instead of no-op'ing.
    if ! printf '%s\n' "$(frontmatter "$f")" | grep -qE '^[[:space:]]*source_commit:'; then
      [ "$QUIET" -eq 1 ] || echo "  warn (no source_commit: field): $rel" >&2
    fi
    if stamp_file "$f" "$head_sha" "$today"; then
      nch=$((nch+1)); [ "$QUIET" -eq 1 ] || echo "  bumped:    $rel"
    else
      rc=$?
      [ "$rc" -eq 2 ] && { echo "memory-sync: failed to rewrite $rel" >&2; exit 2; }
      [ "$QUIET" -eq 1 ] || echo "  unchanged: $rel"
    fi
  done
  echo "memory-sync: bumped $nch/$ntot curated file(s) to ${head_sha:0:12} (last_verified $today)"
  return 0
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
    # Vacuous-glob guard. A tracks entry that matches NO path in the repo's history
    # is almost always a bare label (e.g. `content`, `marketing`) or a wrong/typo'd
    # path (the non-root-relative-prefix bug), not a pathspec — and it makes the
    # staleness window below silently empty for that entry. Same git matching as the
    # window, so this flags exactly the entries that can never report stale. Cheap
    # ls-files first (current tracked files); fall back to log so a glob for a path
    # that existed then was deleted is NOT mis-warned. Non-fatal (a WARN, not drift).
    local gg
    for gg in "${globs[@]}"; do
      if [ -n "$(git -C "$REPO" ls-files -- "$gg" 2>/dev/null | head -n1)" ]; then
        :                                          # matches a tracked file now
      elif [ -n "$(git -C "$REPO" log -1 --format=%h -- "$gg" 2>/dev/null)" ]; then
        :                                          # matched something historically
      else
        WARN+=("$rel: tracks entry \`$gg\` matches no path in repo history — tracks: must be git pathspecs (path globs like \`src/**\`), not bare labels; this entry can never flag stale")
      fi
    done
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
# --bump-to-head is a distinct subcommand: it WRITES, then exits without a report.
if [ "$BUMP" -eq 1 ]; then do_bump; exit $?; fi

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
