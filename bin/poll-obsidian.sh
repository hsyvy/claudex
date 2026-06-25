#!/bin/bash
# poll-obsidian.sh — import tasks from an Obsidian vault as inbox items, then
# mark each consumed so nothing imports twice. Sibling of poll-reminders.sh.
#
# Marker lifecycle (three states), three notations:
#   file frontmatter:  claudex: draft | new | sent
#   inline checkbox:   - [ ] task #claudex      (checking the box = consumed)
#   callout block:     > [!claudex] ...         (flipping the type = consumed)
# "Ready" = `claudex: new` (file), a bare `#claudex` checkbox (line), or a
# `> [!claudex]` callout (block). `draft` is the gate: a half-written task is
# ignored until you flip it (`new`, drop `/draft`, or `[!claudex-draft]`->`[!claudex]`).
#
# Scope of a task = where the marker sits:
#   - file `claudex: new`, PROSE body      -> whole file = one task  (DEFAULT)
#   - file `claudex: new`, CHECKBOX body   -> fan-out, each `- [ ]` = one task
#   - no file flag, `> [!claudex]` callout -> each callout block = one task
#   - no file flag, `- [ ] ... #claudex`   -> each such line = one task
# A file flag wins over inline/callout markers inside it (no double-counting);
# a callout's `>`-prefixed lines never collide with a bare `- [ ]` inline box.
#
# Callout block (the multi-line directive): a contiguous Obsidian callout whose
# type is exactly `[!claudex]` (lowercase; `+`/`-` fold marker ok). The optional
# title after the type is a free-text HEADLINE (`> [!claudex] Fix the undo
# stutter`) — it leads the task body and becomes the item slug; it is NOT a route.
# The body = the following `>` lines (the `> ` prefix stripped), so a few quoted
# lines become one task — the gap between a single tagged line and a whole flagged
# note. ROUTING is the note's `project:` property, or triage if absent — exactly
# like the prose/box/inline lanes.
#
# Consume:
#   - prose    -> frontmatter `new` -> `sent` (+ claudex_sent/claudex_inbox)
#   - boxes    -> `- [ ]` -> `- [x]`; the file flips to `sent` once no unchecked
#                 box remains (a box that failed to import stays `[ ]` and retries)
#   - callouts -> opener `[!claudex]` -> `[!claudex-sent]` AND a visible header
#                 stamp (`✅ sent <date> · <label> · #<id>`, label = the title or,
#                 if titleless, the note's `project:`) so reading mode shows the
#                 task is sent without seeing the type token; the block stays as a
#                 record (a callout that failed to import keeps `[!claudex]`)
# Correctness is the status flag, never mtime/Obsidian's cache: a `sent` file,
# `[x]` line, or `[!claudex-sent]` callout is never re-imported.
#
# Efficiency: Layer 1 = scan only the configured vault dir; Layer 2 = ripgrep
# over *.md (multithreaded, skips binaries/attachments) to a candidate list,
# then exact per-file rules.
#
# Image embeds: an `![[shot.png|474]]` in a captured note is just text — a
# vault-internal wikilink the headless worker can't follow. Each image/PDF embed
# is rewritten to an absolute path the worker can Read (`![shot.png](</abs/shot.png>)`),
# resolved against the vault the way Obsidian does (match by basename, shortest
# path wins). Embeds we can't resolve are left untouched.
#
# Config: CLAUDEX_OBSIDIAN_DIR, else first line of $ROOT/obsidian.local
# (gitignored — launchd has no shell env). Unset/missing -> silent no-op.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INBOX_BIN="${CLAUDEX_INBOX_BIN:-$ROOT/bin/inbox.sh}"   # overridable for tests

# --- Layer 1: locate the vault -------------------------------------------------
DIR="${CLAUDEX_OBSIDIAN_DIR:-}"
[ -z "$DIR" ] && [ -f "$ROOT/obsidian.local" ] && DIR="$(head -1 "$ROOT/obsidian.local" | tr -d '[:space:]')"
case "$DIR" in "~"/*) DIR="$HOME/${DIR#~/}" ;; "~") DIR="$HOME" ;; esac
[ -z "$DIR" ] && exit 0                                # not configured -> no-op
[ -d "$DIR" ] || { echo "poll-obsidian: vault dir not found: $DIR" >&2; exit 0; }
# ~/Documents, ~/Desktop, ~/Downloads are TCC-protected: a launchd job reads
# them only if its interpreter has Full Disk Access. Make that block loud
# instead of a silent zero-import.
if ! ls "$DIR" >/dev/null 2>&1; then
  echo "poll-obsidian: cannot read $DIR — grant Full Disk Access to the capture job, or move the vault outside ~/Documents" >&2
  exit 0
fi

# --- helpers -------------------------------------------------------------------

# claudex frontmatter value (lowercased), empty if no frontmatter claudex key
claudex_fm() {
  awk '
    NR==1 && $0=="---"{infm=1; next}
    infm && $0=="---"{exit}
    infm && /^claudex:[[:space:]]*/{
      v=$0; sub(/^claudex:[[:space:]]*/,"",v); sub(/[[:space:]]*$/,"",v)
      print tolower(v); exit
    }' "$1"
}

# value of the `project:` frontmatter key (trimmed), empty if absent. A routing
# hint the user puts on a prose note; rides into the inbox item (filename +
# frontmatter) so the task says which project it's for.
project_fm() {
  awk '
    NR==1 && $0=="---"{infm=1; next}
    infm && $0=="---"{exit}
    infm && /^project:[[:space:]]*/{
      v=$0; sub(/^project:[[:space:]]*/,"",v); sub(/[[:space:]]*$/,"",v)
      print v; exit
    }' "$1"
}

# unchecked checkbox lines in the body as "FNR<TAB>rawline".
# mode=fanout -> every `- [ ]`; mode=line -> only those with a bare #claudex tag.
extract_boxes() {
  awk -v mode="$2" '
    NR==1 && $0=="---"{infm=1; next}
    infm && $0=="---"{infm=0; next}
    infm{next}
    /^[[:space:]]*-[[:space:]]\[[[:space:]]\]/{
      if(mode=="fanout"){ print FNR "\t" $0 }
      else if($0 ~ /#claudex([^[:alnum:]_\/-]|$)/){ print FNR "\t" $0 }
    }' "$1"
}

# Opener line numbers of claudex callouts (one FNR per line). A callout opens with
# `> [!claudex]` — exact type, so `[!claudex-draft]`/`[!claudex-sent]` are skipped
# (draft is ignored, sent is already consumed). A trailing `+`/`-` fold marker and
# a title are tolerated. Frontmatter is skipped so a `claudex:` key is never
# mistaken for a callout. (The title is a free-text headline, captured into the
# task body by callout_body — NOT a route; routing is the note's `project:` or
# triage, like every other intake mode.)
extract_callouts() {
  awk '
    NR==1 && $0=="---"{infm=1; next}
    infm && $0=="---"{infm=0; next}
    infm{next}
    /^[[:space:]]*>[[:space:]]*\[!claudex\]/{ print FNR }' "$1"
}

# Body text of the callout whose opener is at line $2: the contiguous `>` lines
# from the opener onward, `> ` prefix stripped. On the opener line the type and
# fold marker are removed but the **title is kept as the task's first line** (a
# headline like "Fix the undo stutter" leads the directive and becomes the item
# slug); a titleless opener contributes no leading blank line. The callout ends at
# the first line that is not a blockquote (`>`).
callout_body() {
  awk -v start="$2" '
    NR<start{next}
    NR==start{incb=1}
    incb{
      if($0 !~ /^[[:space:]]*>/) exit
      line=$0; sub(/^[[:space:]]*>[[:space:]]?/, "", line)
      if(NR==start){
        sub(/^\[!claudex\][+-]?[[:space:]]*/, "", line)   # drop type+fold, keep the title
        if(line=="") next                                 # titleless opener -> no leading blank
      }
      print line
    }' "$1"
}

# Consume callouts: flip each imported opener `[!claudex]` to `[!claudex-sent]`
# AND stamp a human-visible marker into the callout *header* (the part Obsidian
# renders in reading mode, where the bare type token is invisible):
#   > [!claudex] example-game      ->  > [!claudex-sent] ✅ sent 2026-06-24 · example-game · #1234
# The header LABEL = the inline callout title if present, else the note`s YAML
# `project:` ($3 fileproj) — so a titled callout shows its headline and a titleless
# one shows where it routed. (Label only — routing already happened.) Any `+`/`-`
# fold marker is preserved; the
# item-id fragment (`· #1234`) is appended when known, enabling `answer 1234:`
# routeback from the vault. $2 is a CSV of `line:idfrag` pairs (idfrag may be
# empty). Line count is preserved so other line-scoped markers keep their numbers.
rewrite_callouts() {
  local f="$1" pairs="$2" fileproj="$3" tmp ts; tmp="$f.claudex.$$"; ts="$(date -u +%Y-%m-%d)"
  awk -v pairs="$pairs" -v ts="$ts" -v fileproj="$fileproj" '
    BEGIN{
      n=split(pairs,a,",")
      for(i=1;i<=n;i++){ split(a[i],kv,":"); flip[kv[1]]=1; idf[kv[1]]=kv[2] }
    }
    FNR in flip && match($0, /\[!claudex\]/) {
      pre=substr($0,1,RSTART-1); rest=substr($0,RSTART+RLENGTH); fold=""
      if(match(rest,/^[+-]/)){ fold=substr(rest,1,1); rest=substr(rest,2) }
      sub(/^[[:space:]]+/,"",rest); sub(/[[:space:]]+$/,"",rest)   # original inline title
      hint = (rest!="" ? rest : fileproj)   # display label: title, else the route
      stamp="✅ sent " ts
      if(hint!="")      stamp=stamp " · " hint
      if(idf[FNR]!="")  stamp=stamp " · #" idf[FNR]
      print pre "[!claudex-sent]" fold " " stamp; next
    }
    { print }' "$f" > "$tmp" && mv "$tmp" "$f"
}

# rewrite a vault file: check the given lines, optionally flip frontmatter -> sent
#   $1 file  $2 checked-line CSV  $3 setsent(0/1)  $4 inbox-id (optional)
rewrite_file() {
  local f="$1" checked="$2" setsent="$3" inbox="$4" ts tmp
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  tmp="$f.claudex.$$"
  awk -v checked="$checked" -v setsent="$setsent" -v inbox="$inbox" -v ts="$ts" '
    BEGIN{ n=split(checked,a,","); for(i=1;i<=n;i++) chk[a[i]]=1 }
    NR==1 && $0=="---"{infm=1; print; next}
    infm && $0=="---"{infm=0; print; next}
    infm && setsent=="1" && /^claudex:[[:space:]]/{
      print "claudex: sent"; print "claudex_sent: " ts
      if(inbox!="") print "claudex_inbox: " inbox
      next
    }
    {
      if(FNR in chk){ line=$0; sub(/-[[:space:]]\[[[:space:]]\]/,"- [x]",line); print line; next }
      print
    }' "$f" > "$tmp" && mv "$tmp" "$f"
}

# strip the `- [ ]` prefix and the #claudex trigger tag; keep other tags
clean_task() {
  printf '%s' "$1" | sed -E \
    -e 's/^[[:space:]]*-[[:space:]]\[[ ]\][[:space:]]*//' \
    -e 's,[[:space:]]*#claudex([^[:alnum:]_/-]|$),\1,g' \
    -e 's/[[:space:]]*$//'
}

blank() { [ -z "$(printf '%s' "$1" | tr -d '[:space:]')" ]; }

# Rewrite Obsidian image/PDF embeds (`![[shot.png|474]]`) in stdin text to an
# absolute path the worker can Read (`![shot.png](</vault/abs/shot.png>)`).
# Resolution mimics Obsidian: match the embed's basename against the vault,
# shortest path wins. Embeds that don't resolve to a file — wrong name, or a
# note transclusion with no image extension — are left exactly as-is. The vault
# image index is built once, lazily, and only when a candidate file is processed.
_EMBED_INDEX=""
_EMBED_INDEX_BUILT=0
build_embed_index() {
  [ "$_EMBED_INDEX_BUILT" = 1 ] && return
  _EMBED_INDEX_BUILT=1
  _EMBED_INDEX="$(find "$DIR" -type f \( \
       -iname '*.png'  -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.gif' \
    -o -iname '*.webp' -o -iname '*.svg' -o -iname '*.bmp'  -o -iname '*.heic' \
    -o -iname '*.heif' -o -iname '*.pdf' \) 2>/dev/null)"
}

resolve_embeds() {
  local text; text="$(cat)"
  # no `![[` anywhere -> nothing to resolve; skip the vault-wide find entirely
  [ "${text#*"![["}" = "$text" ] && { printf '%s' "$text"; return; }
  build_embed_index
  [ -z "$_EMBED_INDEX" ] && { printf '%s' "$text"; return; }   # no vault images
  printf '%s' "$text" | EMBED_INDEX="$_EMBED_INDEX" awk '
    BEGIN {
      n = split(ENVIRON["EMBED_INDEX"], paths, "\n")
      for (i = 1; i <= n; i++) {
        p = paths[i]; if (p == "") continue
        b = p; sub(/.*\//, "", b); bl = tolower(b)         # basename, lowercased
        if (!(bl in best) || length(p) < length(best[bl])) best[bl] = p
      }
    }
    {
      line = $0; out = ""
      while (match(line, /!\[\[[^]]*\]\]/)) {               # next ![[ ... ]]
        out  = out substr(line, 1, RSTART - 1)
        emb  = substr(line, RSTART, RLENGTH)
        line = substr(line, RSTART + RLENGTH)
        tgt = emb; sub(/^!\[\[/, "", tgt); sub(/\]\]$/, "", tgt)
        sub(/[|#].*$/, "", tgt)                             # drop |width and #anchor
        b = tgt; sub(/.*\//, "", b); bl = tolower(b)
        if (bl in best) out = out "![" b "](<" best[bl] ">)"
        else            out = out emb                       # unresolved: keep verbatim
      }
      print out line
    }
  '
}

IMPORTED=0

import_prose() {
  local f="$1" title body text path id proj
  title="$(basename "$f" .md)"
  # A file-flagged note IS the spec: capture it whole (frontmatter + prose) so the
  # project and every other bit of context survives into the item — the user-task
  # session adopts the declared route instead of re-deriving it. (Box/line tasks
  # stay line-scoped; only whole-note prose carries the full file.)
  body="$(cat "$f")"
  proj="$(project_fm "$f")"   # also lift project: to a machine field on the item
  # capture whole; rewrite image embeds to absolute paths the worker can Read
  text="$(printf '%s\n\n%s' "$title" "$body" | resolve_embeds)"
  blank "$text" && return
  if path="$(printf '%s' "$text" | "$INBOX_BIN" --source obsidian --project "$proj")"; then
    id="$(basename "$path")"
    rewrite_file "$f" "" 1 "$id"
    IMPORTED=$((IMPORTED+1)); echo "imported (prose): $title"
  fi
}

import_boxes() {
  local f="$1" mode="$2" boxes ln raw task checked="" total=0 ok=0 proj
  boxes="$(extract_boxes "$f" "$mode")"
  [ -z "$boxes" ] && return
  proj="$(project_fm "$f")"   # note's project: property — every box here inherits it (empty ok)
  while IFS="$(printf '\t')" read -r ln raw; do
    [ -z "$ln" ] && continue
    task="$(clean_task "$raw" | resolve_embeds)"
    total=$((total+1))
    blank "$task" && continue
    if printf '%s' "$task" | "$INBOX_BIN" --source obsidian --project "$proj" >/dev/null; then
      checked="${checked:+$checked,}$ln"; ok=$((ok+1)); IMPORTED=$((IMPORTED+1))
      echo "imported (box): $task"
    fi
  done < <(printf '%s\n' "$boxes")
  [ -z "$checked" ] && return
  local setsent=0
  [ "$mode" = fanout ] && [ "$ok" -eq "$total" ] && setsent=1
  rewrite_file "$f" "$checked" "$setsent" ""
}

# Callout blocks in an UNFLAGGED note: each `> [!claudex]` callout = one task, the
# title + following `>` lines its multi-line directive. Routing is the note's
# `project:` property (or triage if absent) — the SAME as the prose/box/inline
# lanes; the callout title is a headline, never a route. Each imported opener is
# flipped to `[!claudex-sent]`; one that fails to import keeps `[!claudex]` and
# retries next cycle (parity with the box lane).
import_callouts() {
  local f="$1" openers ln task proj fileproj pairs="" path id idfrag
  openers="$(extract_callouts "$f")"
  [ -z "$openers" ] && return
  fileproj="$(project_fm "$f")"; proj="$fileproj"   # note-level route; title never routes
  while IFS= read -r ln; do
    [ -z "$ln" ] && continue
    task="$(callout_body "$f" "$ln" | resolve_embeds)"
    blank "$task" && continue
    if path="$(printf '%s' "$task" | "$INBOX_BIN" --source obsidian --project "$proj")"; then
      id="$(basename "$path")"                            # item filename
      idfrag="$(printf '%s' "${id%.md}" | grep -oE '[0-9]+$' || true)"   # trailing id fragment
      pairs="${pairs:+$pairs,}${ln}:${idfrag}"; IMPORTED=$((IMPORTED+1))
      echo "imported (callout): $(printf '%s' "$task" | sed -n '1p')"
    fi
  done < <(printf '%s\n' "$openers")
  [ -n "$pairs" ] && rewrite_callouts "$f" "$pairs" "$fileproj"
}

process_file() {
  local f="$1" val
  val="$(claudex_fm "$f")"
  case "$val" in
    draft|sent) return ;;
    reference|reference-draft) return ;;   # the REFERENCE lane (vault-sync.sh), not a task
    new)
      if [ -n "$(extract_boxes "$f" fanout)" ]; then import_boxes "$f" fanout
      else import_prose "$f"; fi ;;
    *) import_callouts "$f"; import_boxes "$f" line ;;
  esac
}

# --- Layer 2: candidate files, then exact rules --------------------------------
list_candidates() {
  if command -v rg >/dev/null 2>&1; then
    rg -l -i --glob '*.md' -e 'claudex' "$DIR" 2>/dev/null
  else
    grep -rliE --include='*.md' 'claudex' "$DIR" 2>/dev/null
  fi
}

while IFS= read -r f; do
  [ -f "$f" ] || continue
  process_file "$f"
done < <(list_candidates)

echo "poll-obsidian: imported=$IMPORTED dir=$DIR"

# Reference lane: publish claudex:reference notes into project repos (idempotent —
# a no-op when nothing changed). A thin call to the standalone engine, so the task
# lane above is unaffected if it errors. This is what makes reference auto-sync on
# the same capture cycle as task intake.
[ -x "$ROOT/bin/vault-sync.sh" ] && "$ROOT/bin/vault-sync.sh" --all || true
exit 0
