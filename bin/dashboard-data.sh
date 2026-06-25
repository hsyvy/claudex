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

TMP_P="$(mktemp)"; TMP_T="$(mktemp)"; TMP_E="$(mktemp)"; TMP_L="$(mktemp)"; TMP_C="$(mktemp)"
trap 'rm -f "$TMP_P" "$TMP_T" "$TMP_E" "$TMP_L" "$TMP_C"' EXIT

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

# --- capture loop (launchd job health + last cycle) — read-only
LOG="$HOME/Library/Logs/claudex/capture.log"
LABEL="com.claudex.capture"; UID_="$(id -u)"
CAP_PRINT="$(launchctl print "gui/$UID_/$LABEL" 2>/dev/null || true)"
CAP_LOADED=false; [ -n "$CAP_PRINT" ] && CAP_LOADED=true
CAP_RUNS="$(printf '%s\n' "$CAP_PRINT" | awk -F'= ' '/^[[:space:]]*runs =/{gsub(/[^0-9]/,"",$2);print $2;exit}')"
CAP_EXIT="$(printf '%s\n' "$CAP_PRINT" | awk -F'= ' '/last exit code =/{gsub(/[^0-9-]/,"",$2);print $2;exit}')"
CAP_MODE="$(grep -E '^intake_mode:' "$ROOT/policies.md" 2>/dev/null | head -1 | awk '{print $2}')"
CAP_INT="$(grep -E '^capture_interval_mins:' "$ROOT/policies.md" 2>/dev/null | head -1 | sed 's/[^0-9]//g')"
LAST_CAP="$(grep -E ' capture: ' "$LOG" 2>/dev/null | tail -1)"
CAP_TS="$(printf '%s' "$LAST_CAP" | awk '{print $1}')"
CAP_SPAWNED="$(printf '%s' "$LAST_CAP" | sed -n 's/.*spawned=\([0-9]*\).*/\1/p')"
LAST_OBS="$(grep -E 'poll-obsidian:' "$LOG" 2>/dev/null | tail -1)"
OBS_IMPORTED=""; OBS_DIR=""; OBS_ERR=""
if printf '%s' "$LAST_OBS" | grep -q 'cannot read'; then
  OBS_ERR="$(printf '%s' "$LAST_OBS" | sed 's/^poll-obsidian:[[:space:]]*//')"
elif [ -n "$LAST_OBS" ]; then
  OBS_IMPORTED="$(printf '%s' "$LAST_OBS" | sed -n 's/.*imported=\([0-9]*\).*/\1/p')"
  OBS_DIR="$(printf '%s' "$LAST_OBS" | sed -n 's/.*dir=\(.*\)$/\1/p')"
fi
OBS_CONF=false; { [ -f "$ROOT/obsidian.local" ] || [ -n "${CLAUDEX_OBSIDIAN_DIR:-}" ]; } && OBS_CONF=true
PENDING="$(grep -El '^status: new$' "$ROOT"/inbox/*.md 2>/dev/null | wc -l | tr -d ' ')"
LOGTAIL="$(tail -10 "$LOG" 2>/dev/null | jq -R . | jq -s . 2>/dev/null || echo '[]')"
jq -n \
  --argjson loaded "$CAP_LOADED" --arg runs "$CAP_RUNS" --arg exit "$CAP_EXIT" \
  --arg mode "$CAP_MODE" --arg intv "$CAP_INT" --arg ts "$CAP_TS" --arg spawned "$CAP_SPAWNED" \
  --argjson obsConf "$OBS_CONF" --arg obsImp "$OBS_IMPORTED" --arg obsDir "$OBS_DIR" --arg obsErr "$OBS_ERR" \
  --arg pending "$PENDING" --argjson logtail "$LOGTAIL" \
  --arg kick "launchctl kickstart -k gui/$UID_/$LABEL" \
  --arg pause "launchctl bootout gui/$UID_/$LABEL" \
  --arg resume "launchctl bootstrap gui/$UID_ ~/Library/LaunchAgents/$LABEL.plist" \
  '{loaded:$loaded, runs:($runs|tonumber? // null), lastExit:($exit|tonumber? // null),
    mode:$mode, intervalMin:($intv|tonumber? // null), lastRun:($ts|if .=="" then null else . end),
    spawned:($spawned|tonumber? // null), pending:($pending|tonumber? // 0),
    obsidianConfigured:$obsConf,
    obsidian:{imported:($obsImp|tonumber? // null), dir:($obsDir|if .=="" then null else . end),
              error:($obsErr|if .=="" then null else . end)},
    logTail:$logtail, controls:{runNow:$kick, pause:$pause, resume:$resume}}' > "$TMP_C"

jq -n --slurpfile projects "$TMP_P" --slurpfile tasks "$TMP_T" \
      --slurpfile events "$TMP_E" --slurpfile inflight "$TMP_L" \
      --slurpfile capture "$TMP_C" \
      --arg generated "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{generated:$generated, projects:$projects, tasks:$tasks,
    events:($events|reverse), inflight:$inflight, capture:($capture[0] // null)}' > "$OUT.tmp" \
  && mv "$OUT.tmp" "$OUT"
