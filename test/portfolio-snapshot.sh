#!/bin/bash
# test/portfolio-snapshot.sh — the portfolio snapshot feeds /sweep + /board-meeting
# outcome judgment; a silent parse break (INDEX table / dossier frontmatter /
# events) would blind them. Sandboxed: mktemp root, copied bin/, fixture data.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null || { echo "jq required" >&2; exit 2; }
PASS=0; FAIL=0
ok() { if [ "$2" = "$3" ]; then echo "PASS  $1"; PASS=$((PASS+1)); else echo "FAIL  $1: expected '$3', got '$2'"; FAIL=$((FAIL+1)); fi; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

S="$WORK/root"
mkdir -p "$S/bin" "$S/registry" "$S/ledger/tasks"
cp "$REPO/bin/portfolio-snapshot.sh" "$S/bin/"

cat > "$S/registry/INDEX.md" <<'EOF'
# Project registry — one line per project

| project | remote | purpose | status | dossier |
|---|---|---|---|---|
| alpha | no-remote | first project | active | registry/alpha.md |
| beta | gh:x/beta | second project | spec | registry/beta.md |
EOF
cat > "$S/registry/alpha.md" <<'EOF'
---
remote: no-remote
north_star: first paying user
---
# alpha
EOF
cat > "$S/registry/beta.md" <<'EOF'
---
remote: gh:x/beta
---
# beta
EOF
printf '{"review_pass_rate":0.5,"blockers_total":3}\n' > "$S/registry/alpha.quality.json"
cat > "$S/ledger/tasks/T-0001.md" <<'EOF'
---
id: T-0001
status: review
project: alpha
---
EOF
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf '{"ts":"%s","event":"run_usage","task":"T-0001","project":"alpha","cost_usd":2.5}\n' "$NOW" > "$S/ledger/events.jsonl"
printf '{"ts":"2020-01-01T00:00:00Z","event":"run_usage","task":"T-0002","project":"beta","cost_usd":9.9}\n' >> "$S/ledger/events.jsonl"

"$S/bin/portfolio-snapshot.sh" >/dev/null
J="$S/registry/portfolio.json"
ok "two projects parsed from INDEX" "$(jq '.projects | length' "$J")" "2"
ok "north_star read from dossier"   "$(jq -r '.projects[0].north_star' "$J")" "first paying user"
ok "missing north_star is null"     "$(jq -r '.projects[1].north_star' "$J")" "null"
ok "status column carried"          "$(jq -r '.projects[1].status' "$J")" "spec"
ok "quality scorecard attached"     "$(jq -r '.projects[0].quality.review_pass_rate' "$J")" "0.5"
ok "task pressure counted"          "$(jq -r '.projects[0].tasks.review' "$J")" "1"
ok "30d spend windowed in"          "$(jq -r '.projects[0].spend_30d_usd' "$J")" "2.5"
ok "old spend windowed out"         "$(jq -r '.projects[1].spend_30d_usd' "$J")" "0"
ok "fresh activity ~0 days idle"    "$(jq -r '.projects[0].days_idle' "$J")" "0"
ok "stale activity counted in days" "$(jq -r '.projects[1].days_idle > 2000' "$J")" "true"
MD="$("$S/bin/portfolio-snapshot.sh" --md | grep -c '^| alpha ')"
ok "--md renders a table row" "$MD" "1"

echo "=================="
echo "PASS=$PASS  FAIL=$FAIL"
[ "$FAIL" = 0 ] && { echo "portfolio-snapshot: ALL GREEN"; exit 0; } || { echo "portfolio-snapshot: FAILED" >&2; exit 1; }
