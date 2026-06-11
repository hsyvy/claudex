#!/bin/bash
# dashboard-data.sh — compile harness state into dashboard/data.json.
# Strictly read-only over shared state (registry/, ledger/, .locks/);
# the output file is derived and gitignored.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/dashboard/data.json"
command -v jq >/dev/null || { echo "dashboard-data.sh: jq required" >&2; exit 1; }
mkdir -p "$ROOT/dashboard"

fm() { grep -E "^$2:" "$1" 2>/dev/null | head -1 | sed "s/^$2:[[:space:]]*//"; }
sec() { awk -v want="## $2" '$0==want{f=1;next} /^## /{f=0} f' "$1"; }

TMP_P="$(mktemp)"; TMP_T="$(mktemp)"; TMP_E="$(mktemp)"; TMP_L="$(mktemp)"
trap 'rm -f "$TMP_P" "$TMP_T" "$TMP_E" "$TMP_L"' EXIT

# --- projects (registry dossiers + per-machine path resolution)
for d in "$ROOT"/registry/*.md; do
  base="$(basename "$d")"; [ "$base" = "INDEX.md" ] && continue
  name="${base%.md}"
  path="$(jq -r --arg p "$name" '.[$p] // ""' "$ROOT/paths.local.json" 2>/dev/null || echo "")"
  purpose="$(awk '/^## Purpose/{f=1;next} /^## /{f=0} f&&NF{print;exit}' "$d")"
  jq -cn --arg name "$name" --arg remote "$(fm "$d" remote)" \
         --arg pm "$(fm "$d" permission_mode)" --arg model "$(fm "$d" model)" \
         --arg path "$path" --arg purpose "$purpose" \
    '{name:$name, remote:$remote, permission_mode:($pm|if .=="" then "acceptEdits" else . end),
      model:($model|if .=="" then null else . end), path:($path|if .=="" then null else . end),
      absent:($path==""), purpose:$purpose}' >> "$TMP_P"
done

# --- tasks (active + archived)
for f in "$ROOT"/ledger/tasks/*.md "$ROOT"/ledger/archive/*.md; do
  [ -f "$f" ] || continue
  case "$(basename "$f")" in .gitkeep) continue;; esac
  arch=no; case "$f" in */archive/*) arch=yes;; esac   # bash 3.2 can't parse case inside $(...)
  id="$(fm "$f" id)"
  cost="$(jq -rs --arg t "$id" \
    '[ .[] | select(.task==$t and (.event=="dispatch_finished" or .event=="review_run") and (.cost_usd != null)) | .cost_usd ] | add // 0' \
    "$ROOT/ledger/events.jsonl" 2>/dev/null || echo 0)"
  jq -cn --arg id "$id" --arg status "$(fm "$f" status)" \
         --arg project "$(fm "$f" project)" --arg created "$(fm "$f" created)" \
         --arg session "$(fm "$f" session)" \
         --arg title "$(grep -m1 '^# ' "$f" | sed 's/^# //')" \
         --arg lastLog "$(grep -E '^- ' "$f" | tail -1 | sed 's/^- //')" \
         --arg directive "$(sec "$f" Directive)" \
         --arg followups "$(sec "$f" Follow-ups)" \
         --arg reviews "$(sec "$f" Reviews)" \
         --arg outcome "$(sec "$f" Outcome)" \
         --arg log "$(awk '/^## Log$/{f=1;next} f' "$f")" \
         --arg cost "$cost" --arg archived "$arch" \
    '{id:$id, status:$status, project:$project, created:$created,
      session:($session|if .=="" or .=="none" then null else . end),
      title:$title, lastLog:$lastLog, archived:($archived=="yes"),
      directive:$directive, followups:$followups, reviews:$reviews,
      outcome:$outcome, log:$log, cost:(($cost|tonumber?) // 0)}' >> "$TMP_T"
done

# --- events (last 100, newest last; tolerate corrupt lines)
tail -100 "$ROOT/ledger/events.jsonl" 2>/dev/null | while IFS= read -r line; do
  echo "$line" | jq -c . 2>/dev/null || true
done >> "$TMP_E"

# --- in-flight dispatch locks
for l in "$ROOT"/.locks/dispatch-*.lock; do
  [ -d "$l" ] || continue
  n="$(basename "$l")"; n="${n#dispatch-}"; n="${n%.lock}"
  pid="$(cat "$l/pid" 2>/dev/null || echo "")"
  live=false
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && live=true
  jq -cn --arg project "$n" --arg pid "$pid" --argjson live "$live" \
    '{project:$project, pid:$pid, live:$live}' >> "$TMP_L"
done

jq -n --slurpfile projects "$TMP_P" --slurpfile tasks "$TMP_T" \
      --slurpfile events "$TMP_E" --slurpfile inflight "$TMP_L" \
      --arg generated "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{generated:$generated, projects:$projects, tasks:$tasks,
    events:($events|reverse), inflight:$inflight}' > "$OUT.tmp" \
  && mv "$OUT.tmp" "$OUT"
