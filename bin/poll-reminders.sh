#!/bin/bash
# poll-reminders.sh — import incomplete reminders from the "claudex" list as
# inbox items, completing each reminder after a successful import so nothing
# is imported twice. Phone path: "Hey Siri, add <task> to my claudex list"
# → iCloud sync → this poller. Override list name: CLAUDEX_REMINDERS_LIST.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIST="${CLAUDEX_REMINDERS_LIST:-claudex}"
command -v jq >/dev/null || { echo "poll-reminders.sh: jq required" >&2; exit 1; }

JSON="$(osascript -l JavaScript - "$LIST" <<'JXA' 2>/dev/null || echo '[]'
function run(argv) {
  const app = Application('Reminders');
  const lists = app.lists.whose({ name: argv[0] });
  if (lists.length === 0) return '[]';
  const rs = lists[0].reminders.whose({ completed: false });
  const out = [];
  for (let i = 0; i < rs.length; i++) {
    out.push({ id: rs[i].id(), name: rs[i].name(), body: rs[i].body() || '' });
  }
  return JSON.stringify(out);
}
JXA
)"
[ -z "$JSON" ] && JSON='[]'

echo "$JSON" | jq -c '.[]' 2>/dev/null | while IFS= read -r item; do
  id="$(echo "$item" | jq -r '.id')"
  name="$(echo "$item" | jq -r '.name')"
  body="$(echo "$item" | jq -r '.body')"
  text="$name"
  [ -n "$body" ] && [ "$body" != "null" ] && text="$name
$body"
  if "$ROOT/bin/inbox.sh" --source reminders "$text" >/dev/null; then
    osascript -l JavaScript -e '
      function run(argv) {
        Application("Reminders").reminders.byId(argv[0]).completed = true;
        return "ok";
      }' "$id" >/dev/null 2>&1 \
      || echo "poll-reminders.sh: imported but could not complete reminder: $name" >&2
    echo "imported: $name"
  fi
done
