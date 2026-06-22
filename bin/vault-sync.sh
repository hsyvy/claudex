#!/bin/bash
# vault-sync.sh — publish human-authored Obsidian "reference" notes into managed
# project repos, so any session (interactive or headless) can read them as plain
# committed files. The REFERENCE lane, sibling of poll-obsidian.sh's TASK lane.
#
# Why copy, not symlink/hardlink/mount: the content must end up COMMITTED in the
# project repo (so it travels with the code + syncs to a remote) and readable by
# a headless worker that does not have your vault. A filesystem alias can't do
# that — git stores a symlink as a dangling pointer, a bind mount evaporates on
# reboot, a hardlink dies on Obsidian's atomic-rename-on-save. So we materialize
# a real copy. One-way only: the vault is the source of truth.
#
# A note opts in via frontmatter (mirrors the task lane's draft/new/sent gate):
#   claudex: reference         -> published & tracked (re-synced when it changes)
#   claudex: reference-draft   -> ignored (the draft gate)
#   project: <registered-name> -> REQUIRED route; a note with none is skipped
#
# Per note `<Title>.md` we write `<repo>/docs/product/<Title>.md` with:
#   - a provenance header (source path, synced timestamp, source hash)
#   - the body, frontmatter stripped
#   - image/PDF embeds `![[pic.png]]` copied into docs/product/_assets/ and
#     rewritten to repo-relative links `![pic.png](_assets/pic.png)` (absolute
#     paths would dangle on any clone). `[[wikilinks]]` and note transclusions
#     are left verbatim (deep resolution is a later iteration).
# Idempotent: the source hash is stored in the header, so re-running is a no-op
# until the source note actually changes. Commit-only (no push). Never commits
# into a repo a dispatch currently holds the lock on.
#
# Usage:
#   bin/vault-sync.sh <project>      sync the reference notes routed to one project
#   bin/vault-sync.sh --all          sync every project that has reference notes
#   bin/vault-sync.sh --all --dry-run / -n   preview, write/commit nothing
#
# Config (shared with poll-obsidian.sh): CLAUDEX_OBSIDIAN_DIR, else first line of
# $ROOT/obsidian.local. Test overrides: CLAUDEX_PATHS_FILE (project map).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PATHS="${CLAUDEX_PATHS_FILE:-$ROOT/paths.local.json}"
SUBDIR="docs/product"

# --- args ----------------------------------------------------------------------
DRY=0; ALL=0; ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --all)            ALL=1 ;;
    --dry-run|-n)     DRY=1 ;;
    -h|--help)        sed -n '2,40p' "$0"; exit 0 ;;
    -*)               echo "vault-sync: unknown flag $1" >&2; exit 2 ;;
    *)                ONLY="$1" ;;
  esac
  shift
done
[ "$ALL" = 1 ] || [ -n "$ONLY" ] || { echo "usage: vault-sync.sh <project> | --all [--dry-run]" >&2; exit 2; }

# --- locate the vault (same rules as poll-obsidian.sh) -------------------------
DIR="${CLAUDEX_OBSIDIAN_DIR:-}"
[ -z "$DIR" ] && [ -f "$ROOT/obsidian.local" ] && DIR="$(head -1 "$ROOT/obsidian.local" | tr -d '[:space:]')"
case "$DIR" in "~"/*) DIR="$HOME/${DIR#~/}" ;; "~") DIR="$HOME" ;; esac
[ -z "$DIR" ] && { echo "vault-sync: no vault configured (obsidian.local / CLAUDEX_OBSIDIAN_DIR)" >&2; exit 0; }
[ -d "$DIR" ] || { echo "vault-sync: vault dir not found: $DIR" >&2; exit 0; }
ls "$DIR" >/dev/null 2>&1 || { echo "vault-sync: cannot read $DIR — grant Full Disk Access or move the vault outside ~/Documents" >&2; exit 0; }
command -v jq >/dev/null || { echo "vault-sync: jq is required" >&2; exit 2; }

# --- frontmatter helpers (mirror poll-obsidian.sh) -----------------------------
claudex_fm() {  # lowercased `claudex:` value, empty if none
  awk '
    NR==1 && $0=="---"{infm=1; next}
    infm && $0=="---"{exit}
    infm && /^claudex:[[:space:]]*/{v=$0; sub(/^claudex:[[:space:]]*/,"",v); sub(/[[:space:]]*$/,"",v); print tolower(v); exit}' "$1"
}
project_fm() {  # `project:` value (trimmed), empty if none
  awk '
    NR==1 && $0=="---"{infm=1; next}
    infm && $0=="---"{exit}
    infm && /^project:[[:space:]]*/{v=$0; sub(/^project:[[:space:]]*/,"",v); sub(/[[:space:]]*$/,"",v); print v; exit}' "$1"
}
strip_frontmatter() {  # body only — drop a leading --- ... --- block
  awk 'NR==1 && $0=="---"{infm=1; next} infm && $0=="---"{infm=0; next} !infm{print}' "$1"
}

# --- embed materialization -----------------------------------------------------
# Build a vault image/PDF index once (lazily), like the poller does.
EMBED_INDEX=""; _INDEX_BUILT=0
ensure_index() {
  [ "$_INDEX_BUILT" = 1 ] && return
  _INDEX_BUILT=1
  EMBED_INDEX="$(find "$DIR" -type f \( \
       -iname '*.png'  -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.gif' \
    -o -iname '*.webp' -o -iname '*.svg' -o -iname '*.bmp'  -o -iname '*.heic' \
    -o -iname '*.heif' -o -iname '*.pdf' \) 2>/dev/null)"
  export EMBED_INDEX
}
# stdin body -> stdout body with `![[img]]` rewritten to `![img](_assets/img)`;
# every resolved source path is appended to the copy-list file in $1 as "src\tbase".
materialize() {
  local cl="$1"
  if [ -z "$EMBED_INDEX" ]; then cat; return; fi
  CL="$cl" awk '
    BEGIN{
      n=split(ENVIRON["EMBED_INDEX"],paths,"\n")
      for(i=1;i<=n;i++){p=paths[i]; if(p=="")continue; b=p; sub(/.*\//,"",b); bl=tolower(b)
        if(!(bl in best)||length(p)<length(best[bl])) best[bl]=p}
      cl=ENVIRON["CL"]
    }
    {
      line=$0; out=""
      while(match(line,/!\[\[[^]]*\]\]/)){
        out=out substr(line,1,RSTART-1)
        emb=substr(line,RSTART,RLENGTH); line=substr(line,RSTART+RLENGTH)
        tgt=emb; sub(/^!\[\[/,"",tgt); sub(/\]\]$/,"",tgt); sub(/[|#].*$/,"",tgt)
        b=tgt; sub(/.*\//,"",b); bl=tolower(b)
        if(bl in best){ out=out "![" b "](_assets/" b ")"; print best[bl] "\t" b >> cl }
        else          { out=out emb }
      }
      print out line
    }'
}

# --- sync one note -> repo. echoes action; returns 0 if it wrote, 1 if unchanged
sync_note() {
  local src="$1" repo="$2" base destdir dest relsrc new_hash old_hash ts cl body
  base="$(basename "$src" .md)"
  destdir="$repo/$SUBDIR"
  dest="$destdir/$base.md"
  relsrc="${src#"$DIR"/}"
  new_hash="$(shasum -a 256 "$src" | awk '{print $1}')"
  old_hash=""
  [ -f "$dest" ] && old_hash="$(awk '/^[[:space:]]*synced_hash:/{print $2; exit}' "$dest")"
  if [ -n "$old_hash" ] && [ "$new_hash" = "$old_hash" ]; then
    return 1   # source unchanged since last sync
  fi
  if [ "$DRY" = 1 ]; then echo "  would sync: $relsrc -> $SUBDIR/$base.md"; return 0; fi
  ensure_index
  mkdir -p "$destdir"
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  cl="$(mktemp)"; : > "$cl"
  body="$(strip_frontmatter "$src" | materialize "$cl")"
  if [ -s "$cl" ]; then
    sort -u "$cl" | while IFS="$(printf '\t')" read -r asrc ab; do
      [ -z "$asrc" ] && continue
      mkdir -p "$destdir/_assets"; cp -f "$asrc" "$destdir/_assets/$ab"
    done
  fi
  rm -f "$cl"
  {
    printf '%s\n' '<!-- SYNCED FROM OBSIDIAN — do not edit here.'
    printf '%s\n' '     Edit the source note in your vault, then re-sync (/reference or bin/vault-sync.sh).'
    printf '     source: %s\n' "$relsrc"
    printf '     synced: %s\n' "$ts"
    printf '     synced_hash: %s\n' "$new_hash"
    printf '%s\n\n' '-->'
    printf '%s\n' "$body"
  } > "$dest"
  echo "  synced: $relsrc -> $SUBDIR/$base.md"
  return 0
}

# --- collect (project<TAB>notepath) pairs from the vault ------------------------
list_candidates() {
  if command -v rg >/dev/null 2>&1; then rg -l -i --glob '*.md' -e 'claudex' "$DIR" 2>/dev/null
  else grep -rliE --include='*.md' 'claudex' "$DIR" 2>/dev/null; fi
}
PAIRS="$(mktemp)"; : > "$PAIRS"
while IFS= read -r f; do
  [ -f "$f" ] || continue
  [ "$(claudex_fm "$f")" = "reference" ] || continue
  proj="$(project_fm "$f")"
  if [ -z "$proj" ]; then echo "vault-sync: skip (no project:) ${f#"$DIR"/}" >&2; continue; fi
  printf '%s\t%s\n' "$proj" "$f" >> "$PAIRS"
done < <(list_candidates)

projects="$(awk -F'\t' '{print $1}' "$PAIRS" | sort -u)"
if [ -z "$projects" ]; then echo "vault-sync: no claudex:reference notes found"; rm -f "$PAIRS"; exit 0; fi
if [ -n "$ONLY" ] && ! printf '%s\n' "$projects" | grep -qx "$ONLY"; then
  echo "vault-sync: no claudex:reference notes routed to '$ONLY'"; rm -f "$PAIRS"; exit 0
fi

# --- process each project ------------------------------------------------------
TOTAL_SYNCED=0; TOTAL_COMMITS=0
for proj in $projects; do
  [ "$ALL" = 1 ] || [ "$proj" = "$ONLY" ] || continue
  repo="$(jq -r --arg p "$proj" '.[$p] // empty' "$PATHS" 2>/dev/null)"
  if [ -z "$repo" ] || [ ! -d "$repo" ]; then
    echo "vault-sync: project '$proj' is absent on this machine — skip" >&2; continue
  fi
  lock="$ROOT/.locks/dispatch-$proj.lock"
  if [ -d "$lock" ]; then
    holder="$(cat "$lock/pid" 2>/dev/null || true)"
    if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
      echo "vault-sync: '$proj' busy (dispatch pid $holder) — will sync next run" >&2; continue
    fi
  fi
  echo "vault-sync: $proj -> $repo"
  changed=0
  while IFS="$(printf '\t')" read -r p notef; do
    [ "$p" = "$proj" ] || continue
    if sync_note "$notef" "$repo"; then changed=$((changed+1)); fi
  done < "$PAIRS"
  TOTAL_SYNCED=$((TOTAL_SYNCED+changed))
  if [ "$changed" -gt 0 ] && [ "$DRY" = 0 ]; then
    if git -C "$repo" rev-parse --git-dir >/dev/null 2>&1; then
      git -C "$repo" add "$SUBDIR" >/dev/null 2>&1 || true
      if ! git -C "$repo" diff --cached --quiet -- "$SUBDIR" 2>/dev/null; then
        if git -C "$repo" commit -q -m "docs: sync product reference from Obsidian ($changed file(s))" -- "$SUBDIR" 2>/dev/null; then
          echo "  committed $changed file(s)"; TOTAL_COMMITS=$((TOTAL_COMMITS+1))
        else
          echo "  WARN: commit failed in $repo (mid-merge/rebase?) — files written, not committed" >&2
        fi
      fi
    else
      echo "  ($proj path is not a git repo — files written, no commit)" >&2
    fi
  fi
done
rm -f "$PAIRS"
drynote=""; [ "$DRY" = 1 ] && drynote=" (dry-run)"
echo "vault-sync: synced=$TOTAL_SYNCED commits=$TOTAL_COMMITS$drynote dir=$DIR"
exit 0
