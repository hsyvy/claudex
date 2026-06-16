# Final Design: claudex — a global Claude Code harness

*Synthesis of the judged competition. Spine: **native-minimalist**. Grafts: project-identity-by-remote, per-task ledger, deterministic hooks, verification-not-claims sweep, proactivity governance. All shared weaknesses addressed inline (marked **[fix]**). Updated 2026-06-10 to fold in the user's decisions (see §Decisions) — macOS-only notifications, local-only scheduling, auto mode + per-project `bypassPermissions`, no budgets.*

## 1. Architecture overview

**claudex** is a git repo at `~/Projects/claudex` that you open with plain `claude`. Its `CLAUDE.md` is the CEO system context; `registry/` is global memory; `ledger/` is the task system; `.claude/skills/` are the CEO's standard operating procedures. Delegation is `bin/dispatch.sh` wrapping `claude -p` inside a managed project, so every project keeps its own native `CLAUDE.md`, agents, skills, and hooks.

The synthesis changes one philosophical commitment of the winning design: **anything that must be true is written by a script or hook; the model only curates.** The winning design let the model write ledgers and changelogs at session close, with prompt-hooks as nags. Real sessions crash, compact, and forget **[fix: memory-write-on-model-discipline]**. So the backbone is now:

- `bin/dispatch.sh` — the only way work is delegated. It writes ledger events *itself*, before and after the `claude -p` call, under a lock (mkdir-based; macOS has no flock(1)). The child session cannot fail to be recorded.
- Project-side command hooks (installed by the standard kit) that append to the project changelog on every `git commit` and log every session at `SessionEnd` — *regardless of who started the session* **[fix: direct-work blindness, completion-tracking-is-pull]**.
- `/sweep` reconciles global state *from* project git logs and changelogs (ground truth), never from a session's self-reported success.

Identity convention: **a project is identified by its git remote URL, not its path**. `~/Projects/<name>` is the default location, not a requirement; a gitignored `paths.local.json` maps project names to local clones per machine (`doctor.sh` resolves each dossier's remote to a clone), and a project whose remote has no local clone is in the designed `ABSENT` state (plan-only) rather than an error **[fix: path-convention brittleness]**.

Engine/state discipline: `bin/`, `playbooks/`, `templates/`, skills = **engine** (upgraded by pulling claudex). `registry/`, `ledger/`, `inbox/`, `policies.md` = **state** (never touched by engine upgrades).

## 2. Repo & directory layout

```
~/Projects/claudex/
├── CLAUDE.md                  # CEO context: identity, routing, single-writer rules (<120 lines)
├── vision.md
├── policies.md                # Proactivity dial, scheduling, notify config (state)
├── paths.local.json           # gitignored: project → local-path map for this machine
├── bin/                       # The deterministic backbone (engine)
│   ├── dispatch.sh            # lock + ledger events + timeout + claude -p + cost capture + resume mode
│   ├── append.sh              # sanctioned locked append to JSONL/changelog files
│   ├── install-kit.sh         # installs the project kit (hooks/settings/conventions)
│   ├── notify.sh              # macOS notifications via osascript (per decision)
│   ├── doctor.sh              # match remotes→clones, rebuild paths.local.json, flag ABSENT
│   ├── ledger-index.sh        # (v0.5) regenerates ledger/INDEX.md from task files
│   └── gen-access.sh          # (v0.5) regenerates cross-project grants from registry
├── registry/
│   ├── INDEX.md               # eager: one line per project — @imported by CLAUDE.md
│   └── <project>.md           # lazy dossier; header: `remote: git@github.com:h/inkdrop.git`
├── ledger/
│   ├── INDEX.md               # eager: all non-done tasks (regenerated)
│   ├── events.jsonl           # append-only, script-written event log
│   ├── tasks/T-0042.md        # one file per task (merge-friendly)
│   ├── runs/                  # full per-run records (usage, modelUsage, cost, result)
│   └── archive/
├── inbox/                     # intake substrate: captured items + proposals — the ONLY write target for scheduled runs (processed/ = audit trail)
├── playbooks/                 # subagents.md, skills.md, hooks.md — each stamped `distilled: <date>`
├── templates/project/         # standard kit copied by /new-project (see §10)
├── dashboard/                 # state visualizer: static page + generated data.json (gitignored)
└── .claude/
    ├── settings.json          # additionalDirectories (generated), hooks below
    ├── agents/
    │   ├── scout.md           # read-only researcher (Read, Grep, Glob; no Bash writes)
    │   └── recruiter.md       # agent/skill author; preloads playbooks via skills:
    └── skills/
        ├── delegate/  sweep/  new-project/  new-agent/
        ├── connect/   sync/   consolidate/  board-meeting/
        └── refresh-playbooks/
```

Claudex `.claude/settings.json` hooks:

```json
{
  "hooks": {
    "SessionStart": [
      { "matcher": "compact", "hooks": [{ "type": "command", "command": "cat \"$CLAUDE_PROJECT_DIR\"/ledger/INDEX.md \"$CLAUDE_PROJECT_DIR\"/registry/INDEX.md" }] }
    ]
  }
}
```

**Dashboard:** `bin/dashboard.sh [port]` serves `dashboard/index.html` locally (default :7777) and regenerates `dashboard/data.json` every 2s via `bin/dashboard-data.sh`, a strictly read-only compile of registry + ledger + events + dispatch locks — projects, task board, activity feed, and a live in-flight indicator. It is engine code maintained by the CEO session, deliberately NOT a registry project: dispatching headless sessions into claudex itself would violate the single-writer rule.

The `compact` hook re-injects the task index and project index after compaction, so open tasks survive long CEO sessions **[fix: compaction context loss]**. Context caps (`CLAUDE.md` < 120 lines, `registry/INDEX.md` 1 line/project, `ledger/INDEX.md` non-`done` tasks only) are stated in CLAUDE.md and checked during `/sweep`, with `/consolidate` (v0.5) as the remediation. The originally-designed `check-budgets.sh` enforcement hook was cut with the no-budgets decision; revisit if the caps rot in practice.

## 3. Vision traceability

| Vision bullet | Mechanism |
|---|---|
| Harness inside Claude Code, controls projects | claudex is a plain Claude Code project; `cd ~/Projects/claudex && claude`. |
| Global project with own memory | `registry/` + `ledger/`; native CLAUDE.md hierarchy. |
| GitHub repo, portable | All state is committed files; identity = git remote; `doctor.sh` + `paths.local.json` per machine (§10). |
| Knows about all projects | `registry/INDEX.md` (eager) + dossiers (lazy). |
| Deduce & delegate any task | Routing rules + `/delegate` (§5). |
| Track to completion | Per-task ledger files with lifecycle states; `/sweep` verifies against git/changelog ground truth, not claims (§5). |
| Knows structure/memory/agents per project, routes to right agent | Dossier sections; dispatch pins role with `--agent cto`. |
| Create subagents per project | `/new-agent` via the **recruiter** subagent (§6). |
| Agent suited to task, with specific skills | Native `description` matching + `tools:`/`skills:` frontmatter, enforced by playbooks. |
| Harness maintains all agents/skills | Dossier rosters; `/sweep` re-scans `.claude/{agents,skills}/`. |
| Proactive, tweakable, invokable | `/board-meeting` + `policies.md` dial off\|suggest\|auto (§9). |
| Create new project/department | `/new-project` copies the standard kit (§10). |
| CEO / per-project CTO, different per project | CEO = claudex session; roles = per-project agent files. Org depth: CEO → project session → that session's subagents — and a project session may itself launch further headless runs via Bash (depth 3, bounded by policy), the documented workaround for the no-nested-subagents ceiling **[fix: two-level flattening]**. |
| Knows how to build great skills/agents | `playbooks/` + `/refresh-playbooks` re-distills from live docs on staleness (§6). |
| Global memory: eager index, lazy per-project, updated on completion | §4; updates are script-written events, model-written notes. |
| Per-project memory, regularly updated | Native auto-memory redirected into the repo (`autoMemoryDirectory`). |
| Append-only changelog | Deterministic commit hook + write-guard from day one (§8). |
| Projects connected via memory | `/connect` → `gen-access.sh` (§7). |

## 4. Global memory design

**Eager (every CEO session):** `CLAUDE.md` (<120 lines) `@`-imports `registry/INDEX.md` and `ledger/INDEX.md` only.

```markdown
| project | remote | purpose | status | dossier |
|---|---|---|---|---|
| inkdrop | gh:h/inkdrop | note-taking app (SwiftUI) | active | registry/inkdrop.md |
| inkdrop-mktg | gh:h/inkdrop-mktg | marketing for inkdrop | active | registry/inkdrop-mktg.md |
```

**Lazy:** dossiers (`registry/<project>.md`) with fixed sections — Purpose, Structure, Agents, Skills, Memory links, Routing notes (max 30 lines, newest first) — and a header line `remote:` + `default_path:`. CLAUDE.md forbids importing dossiers; they're `Read` on demand.

**Per-project memory:** native auto-memory redirected into the repo: `autoMemoryDirectory` requires an **absolute** path, so `install-kit.sh` and `doctor.sh` write `{ "autoMemoryDirectory": "<abs-path>/memory" }` into each project's machine-local `.claude/settings.local.json` (never committed) — while the `memory/` directory itself is committed and portable. `memory/MEMORY.md` index plus lazy topic files, zero custom code.

**Update path is layered, deterministic first:**
1. `dispatch.sh` appends `dispatch_started`/`dispatch_finished` events to `ledger/events.jsonl` itself — recording happens even if the child crashes **[fix: ledger truthfulness]**.
2. Project-side hooks write changelog and session-log entries unconditionally (§8).
3. The model adds *curation*: dossier Routing notes after `/delegate`, memory topic files during work.
4. `/sweep` and `/consolidate` (v0.5) are periodic repair: sweep rebuilds task statuses from ground truth; consolidate compacts MEMORY/INDEX/dossiers down into lazy files when the eager files outgrow their stated caps.

### Per-project memory v2 — `.agent-memory/` (decided 2026-06-15; adopting the AgentMemory project; phased build)

The thin native `memory/` above graduates to a richer, structured project brain **without abandoning native-minimalism**: `.agent-memory/` *is* the `autoMemoryDirectory` (its `_index/current.md` is the eager index the native loader reads), so there is still **zero custom loader**. Layered roles:

- **`.agent-memory/` (in-repo, agent-agnostic)** holds the deep maintenance model — repo map, architecture, module boundaries, reusable functions, decisions/ADRs, risk areas, design templates, task-routing. Every agent in the repo uses it (a dispatch, a standalone `claude`, the human), not just the CEO.
- **The dossier shrinks to a thin pointer** — Purpose + Routing + a link into `_index/current.md`; deep knowledge stops being duplicated centrally. Today's dense routing notes (codebase model / episodes / decisions) migrate *into* the repo's memory.
- **`journal/*.jsonl` is the existing §8 hooks' output**, not a model-written log — same determinism guarantee; the model only curates `episodes/` and durable files *from* the journal.
- **`memory-sync`** (per-project `/sweep` analog) reconciles curated files against `git log` via `last_verified`/`source_commit` frontmatter and reports drift — the keystone against rot **[fix: model-curated memory staleness]**.
- The user's global `~/.claude` profile memory (user/feedback facts) stays **separate** — `.agent-memory/` is project-local by principle; claudex itself is the one legitimately-global "project" and self-hosts its own `.agent-memory/`.

Reference kit (`memory-init` scaffolder + `memory-sync` + journal-hook templates) lives in the **AgentMemory** repo as an installable kit; `install-kit.sh` becomes a consumer. Build path: dogfood on AgentMemory → pilot one project → generalize into `install-kit.sh` / `/onboard` / `/new-project` / `/sweep`. Full build spec: `docs/agent-memory.md`.

## 5. Project registry & delegation flow

A project is *managed* iff it has an INDEX row + dossier. `doctor.sh` resolves each remote to a local clone via `paths.local.json`; unresolved projects show `ABSENT` in INDEX and the CEO can still plan, draft specs, and queue tasks for them — it just can't dispatch **[fix: path brittleness]**.

**Task lifecycle** (frontmatter `status:` in `ledger/tasks/T-NNNN.md`): `open → dispatched → review → done`, with branches `blocked-needs-input`, `stalled`, `failed`.

```markdown
---
id: T-0042            status: dispatched
project: inkdrop      created: 2026-06-10
session: 9f3a12cd     agent: cto
retries: 0
---
## Directive (exact prompt sent)
Add PDF export to the notes list. Spec: ...
## Follow-ups
- 2026-06-10 retry 1: review found export crashed on empty notes; resumed with fix directive
## Reviews
- 2026-06-10 adversarial panel (3 reviewers): pass/fail/fail — 1 blocker (crash on empty note), 2 minors
## Outcome
pending  <!-- filled at close-out: commits + evidence + totals from usage lines -->
## Log
- 2026-06-10 14:02 dispatched (session 9f3a12cd)
- 2026-06-10 14:31 usage: model=claude-opus-4-8[1m] tokens_in=812345 tokens_out=24567 cost_usd=4.18 turns=42 duration_s=730
```

Task anatomy: `## Directive` is the exact dispatched prompt; `## Follow-ups` records every correction resumed into the session; `## Reviews` records verdicts of verification passes; `## Outcome` is filled at close-out (what landed, evidence, cost/token/model totals) so the archive answers "what came of this" without replaying the log. `## Log` stays last — scripts append there, including a per-run `usage:` line written by `dispatch.sh` (full JSON run records land in `ledger/runs/`).

**Flow:**

1. **Clarify before dispatch.** `/delegate` requires the CEO to resolve ambiguity *in the interactive session* — if the directive has open questions, ask the user now; never dispatch a guess **[fix: headless can't ask]**.
2. CEO Reads the dossier, creates `T-NNNN.md` with the exact directive, then runs:
   ```bash
   bin/dispatch.sh inkdrop T-0042 cto   # internally:
   # mkdir .locks/dispatch-inkdrop.lock  → one in-flight dispatch per project
   # append dispatch_started → events.jsonl (locked via append.sh)
   # gtimeout $dispatch_timeout_secs claude -p "$(directive)" --agent cto \
   #   --permission-mode <from dossier: acceptEdits | bypassPermissions> \
   #   --model <from dossier model: field, if set> \
   #   --output-format json
   # parse session_id, total_cost_usd, result → append dispatch_finished
   # set task status; check project's .claude/state/QUESTIONS.md for new entries
   # on blocked/failed/timeout → bin/notify.sh (macOS notification)
   ```
   `--agent cto` pins the role deterministically instead of "Use the cto subagent" prose. The permission mode comes from the project's dossier frontmatter (`permission_mode:`) — `acceptEdits` by default, `bypassPermissions` for projects the user has marked fully trusted (per decision 3). An optional dossier `model:` field pins the dispatch model per project; empty means the CLI's default. `gtimeout` + the wrapper's exit-path guarantee no task stays `dispatched` forever: timeout ⇒ `stalled`, notify fires **[fix: dispatch failure surface]**.
3. **Question channel:** the project-template CLAUDE.md instructs sessions: *"If you need a human decision, append the question to `.claude/state/QUESTIONS.md` and stop cleanly — never guess."* The wrapper detects new questions, sets `blocked-needs-input`, and `notify.sh` pushes the exact question to the user. Answering = CEO resumes **through the wrapper**, which reuses the dossier's permission mode, the project lock, the timeout, and ledger events: `bin/dispatch.sh inkdrop T-0042 --resume 9f3a12cd "<answer>"`. The resumed project session checks off its own question — the harness never edits a managed project's files **[fix: no escalation channel]**.
4. **Close-out = verification, not claims.** `/delegate`'s final step (and `/sweep` for anything missed): in the target repo, check `git log` since dispatch and the changelog entry written by the commit hook. Only ground-truth evidence moves a task to `done`; the headless JSON saying "done" moves it to `review`. Failures are retried by the CEO (or `/sweep`) via `dispatch.sh --resume`, bumping `retries:` up to `max_retries_per_task`, then `failed` + notify **[fix: registry freshness as model-duty]**.
5. `cost_usd` from the JSON output is recorded on the event line — observability only; by decision 4, nothing gates on cost.

**Single-writer rules** (stated in CLAUDE.md, enforced by structure): every shared mutation goes through `bin/*` scripts under locks (`task-new.sh` ids, `ledger-index.sh` INDEX, `append.sh` events) so multiple interactive claudex sessions — the main CEO session plus spawned user-task sessions — coexist safely; an inbox item is written only by its `owner:` session. Scheduled/proactive runs write **only** `inbox/`. Automation writes are appends (JSONL) or whole-file creates (task files) — both git-merge trivially. Two in-flight dispatches to one project are impossible (project lock); two CEO surfaces racing on one machine are serialized by `append.sh`'s lock **[fix: no concurrency control, single-session bottleneck]**. Concurrency across *different* projects is fine and encouraged: dispatches are background processes; the CEO polls or gets notified.

## 6. Subagent & skill lifecycle

Locations and naming as in the winning design: CEO-level agents/skills in claudex; role agents (`cto.md`, `growth-lead.md`) in each project's `.claude/agents/`, versioned with that project, so every CTO genuinely differs.

**Creation routes through the recruiter.** `/new-agent inkdrop cto "owns architecture"` spawns the `recruiter` subagent, which preloads `playbooks/subagents.md` via its `skills:` field — authoring quality no longer depends on how much CEO context survived compaction. It writes the agent file (description tuned for routing, `tools:` minimal, `memory: project` for a committable "employee notebook" at `.claude/agent-memory/cto/`), then updates the dossier roster.

**Knowledge freshness:** every playbook carries a `distilled: YYYY-MM-DD` stamp. `/sweep` flags stamps older than 90 days; `/refresh-playbooks` re-fetches the live docs (code.claude.com), re-distills, re-stamps. The harness never confidently scaffolds deprecated frontmatter for more than one quarter **[fix: playbook rot]**.

**Maintenance:** `/sweep` re-scans every managed project's `.claude/{agents,skills}/`, diffs against dossier rosters, flags name collisions (silently dropped by Claude Code otherwise) and descriptions too vague to route to.

**Officer layer (2026-06-11).** Domain leadership (CTO; later CMO, …) is a *playbook, not a process*: an officer is (a) a lazily-loaded CEO skill carrying domain doctrine — decomposition rules, skill attachment, review gates, verification recipes, delivery/isolation policy; (b) a team of read-only judge agents (`verifier`, `code-reviewer`, `security-reviewer`, `memory-keeper`); (c) the same dispatch pipeline as hands. Three constraints force this shape: only the long-lived CEO session owns time (dispatch notifications, user dialogue), skills execute inside the invoking session so the single-writer rule survives, and inline doctrine keeps working when session-side agent spawns are unavailable. Officer tasks add frontmatter (`officer:`, `parent:`, `skills:`, `delivery: main|branch-pr`, `isolation: checkout|worktree`) and a `## Verification` checklist declared *before* dispatch. Review fallback ladder: agent panel → `bin/review.sh` (read-only `claude -p --permission-mode plan` in the project repo, CLI-billed, events + run record but no lock or status writes) → inline CEO review, explicitly marked degraded. New officers are authored on the first real task of their domain, never speculatively.

## 7. Cross-project memory access

`/connect inkdrop-mktg inkdrop` edits **only the registry** (both dossiers' "Memory links" sections), then runs `bin/gen-access.sh`, which regenerates each managed project's grant block idempotently from the registry — single source of truth, no hand-edited settings **[fix: drift between registry and grants]**. Grants contain machine-resolved absolute paths, so they're generated into the machine-local `~/Projects/inkdrop-mktg/.claude/settings.local.json` (like `autoMemoryDirectory`), never committed:

```json
{
  "permissions": {
    "additionalDirectories": ["~/Projects/inkdrop/memory", "~/Projects/inkdrop/CHANGELOG.agent.md"],
    "deny": ["Edit(~/Projects/inkdrop/**)", "Write(~/Projects/inkdrop/**)"]
  }
}
```

Deny always beats allow at every scope, so links are strictly read-only; marketing reads inkdrop's memory and changelog in place, always current. `gen-access.sh` resolves paths through `paths.local.json`, so regeneration per machine is part of `doctor.sh`.

## 8. Changelog mechanism

Every managed project has append-only `CHANGELOG.agent.md`, written **deterministically from day one** — the winning design's prompt-hook nag is demoted to garnish:

In each project's `.claude/settings.json` (from the template):

```json
{
  "permissions": {
    "deny": ["Bash(git push origin main:*)", "Bash(git push origin master:*)", "Bash(git push --force:*)"]
  },
  "hooks": {
    "PostToolUse": [{ "matcher": "Bash",
      "hooks": [{ "type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/append-changelog.sh" }] }],
    "PreToolUse": [{ "matcher": "Edit|Write",
      "hooks": [{ "type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/guard-changelog.sh" }] }],
    "SessionEnd": [{ "hooks": [{ "type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/append-session-log.sh" }] }]
  }
}
```

(The changelog hook matches all Bash calls and filters for `git commit` inside the script — simpler than maintaining an `if:` matcher in JSON.)

- `append-changelog.sh`: appends `## 2026-06-10T14:32 — <session_id>` + the commit one-liner, but only after verifying HEAD actually moved (last logged hash kept in `.claude/state/changelog-last-hash`, seeded at kit install) — failed commits and lookalike commands never log phantom entries. Ground truth that survives even when the model forgets everything. (Plain `>>` append: hook lines are short enough to be atomic, and the per-project dispatch lock already serializes harness sessions.)
- `guard-changelog.sh`: exit 2 on any Edit/Write targeting `CHANGELOG.agent.md` — only the append script may touch it. "Nothing deleted" is now mechanism, not convention.
- `append-session-log.sh`: one JSONL line `{ts, session_id, dirty, last_commit}` to `.claude/state/sessions.jsonl` for **every** session — including the daily `cd inkdrop && claude` you run directly. `/sweep` reconciles the global ledger and dossiers *from* these files and `git log`, so the CEO's picture is rebuilt from project ground truth rather than rotting **[fix: direct-work blindness — the central fix of this synthesis]**.

Richer prose entries (what was learned, why) remain a model duty stated in the template CLAUDE.md — nice when present, never load-bearing.

## 9. Proactivity

`/board-meeting` (v0.5, `disable-model-invocation: true`) reads `policies.md`, INDEX files, and recent changelogs; flags stale (`dispatched`/`blocked` too long) tasks; proposes 1–3 ideas per focus project. Governance lives in `policies.md`:

```yaml
mode: suggest            # off | suggest | auto
focus: []                # projects the board-meeting pays extra attention to
notify: osascript        # macOS notifications only (per decision 1)
scheduling: local        # local Desktop scheduled tasks only (per decision 2)
dispatch_timeout_secs: 3600
max_retries_per_task: 2
```

- **off**: skill exits immediately. **suggest** (default): writes proposals to `inbox/` only and notifies. **auto**: may call `dispatch.sh` directly; each project's dossier `permission_mode` (`acceptEdits` | `bypassPermissions`) sets how much the dispatched session may do — the trust dial is per project, set by the user (decision 3). No cost or per-day caps (decision 4); runaway protection is the dispatch timeout plus `max_retries_per_task`.
- **Scheduling — local only (decision 2):** a Desktop scheduled task runs `/board-meeting` when the machine is awake. Cloud Routines are deferred — the all-state-is-committed property keeps that door open later. Scheduled runs never write shared state directly, only `inbox/` — single-writer rule holds **[fix: double-dispatch across devices]**.
- **Outbound channel (decision 1):** every board meeting and every blocked/stalled/failed dispatch ends with `bin/notify.sh` — a macOS `osascript` notification. Accepted limitation: notifications only reach you at the Mac; away-from-desk push was considered and cut.

### Intake (v0.3 capture 2026-06-11; v0.4 user-task sessions 2026-06-11)

The inbound half of the same subsystem. Core concept: an inbox item is a **user task** — a unit of user intent owned end-to-end by one session. Ledger tasks (T-NNNN) are *downstream artifacts* that session may create: zero (a question answered directly), one, or many (a decomposed feature). User task ↔ session is the binding; T-NNNN ↔ dispatch stays what it always was.

- **Capture.** Everything funnels into `inbox/` as one small md file per item (frontmatter: `source`, `captured`, `status`) written only by `bin/inbox.sh`. Channels: `clx` shell alias, Apple Shortcuts (share sheet / Siri on Mac), and the Apple Reminders list "claudex" — the phone path: Siri → iCloud → `bin/poll-reminders.sh` (JXA), which imports and then completes each reminder. `bin/capture.sh` runs the pollers every `capture_interval_mins` on a launchd job (`bin/install-capture.sh`). Capture only ADDS files — pure bash, zero model cost.
- **Spawn (`intake_mode: auto`).** capture.sh spawns one interactive claudex session per new item via `bin/spawn-session.sh`, which flips the item `new → spawned`. Two targets (`spawn_target` in policies.md):
  - **terminal** (robust default) — generated `.command` opened with `open -a Terminal` (LaunchServices, no AppleEvents/TCC — osascript `do script` fails from launchd), running `claude --permission-mode bypassPermissions "/user-task <item>"`. Works from any Space, fully automatic.
  - **desktop** — `open "claude://code/new?q=<prefilled /user-task prompt>&folder=<claudex>"` opens the session in the Claude app with the prompt prefilled and rooted in claudex. Before opening, `bin/spawn-session.sh` syncs Claude's separate `dispatchTrustedCodeWorkspaces` list with `bin/trust-claude-code-workspace.sh`, so the external workspace trust prompt should not appear; `CLAUDEX_DESKTOP_WITHOUT_FOLDER=1` omits `folder=` if needed. `bin/desktop-enter.sh` then sends one Return using the repo-owned Swift AX helper app built by `bin/build-desktop-enter-helper.sh`; `bin/setup-desktop-enter-helper.sh` handles the one-time Accessibility grant. It verifies on Claude's log (`LocalSessions.start:`). If macOS has not trusted the helper, it leaves the composer staged for a manual Enter. **Still true:** the Code deeplink itself has no auto-submit param, and the composer/Send control are not exposed as clean AX targets. Claude Desktop does contain internal direct `startCodeSession` and scheduled-task paths, but they are wired through renderer/remote IPC and scheduled tasks are loaded into memory only at initialization, not a live local endpoint. **Rejected:** the old cua-driver auto-submit finisher (`bin/desktop-finish.sh`, commits `17a3e15`/`80a6ab9`) because it added a daemon and current-Space fragility for the same Return keypress.
  The spawned session is a full CEO session (CLAUDE.md, skills, ledger access): it claims the item (`status: active`, `owner:`), **asks the user in its own window** when anything is unclear (clarify-before-dispatch satisfied interactively), executes via the normal machinery (`/cto`, `/delegate`, dispatch.sh), verifies, writes the item's `## Outcome`, moves it to `processed/`, commits once, notifies. Statuses: `new → spawned → active → done | dismissed | parked`.
- **Multi-session ledger safety.** Spawned sessions create T-NNNNs concurrently, so the single-writer rule evolved to single-writer-per-scope: ids allocated by `bin/task-new.sh` under a lock (stale-PID reclaim), `ledger/INDEX.md` regenerated only by `bin/ledger-index.sh` (titles from `title:` frontmatter), events already lock-appended, each inbox item written only by its `owner:` session.
- **Manual lane.** `/inbox` remains for `intake_mode: suggest`, recovery of stale spawned items (via `/sweep`, >24h no progress → re-parked), and answer-routeback: "answer \<id-fragment\>: …" through ANY capture channel merges into a parked item — the clarify loop also works from a phone.
- **Next:** Gmail label poller (desktop scheduled task; connector MCPs don't exist in headless CLI — probe first), GitHub issues labeled `claudex` once repos have remotes, weekly proposal runs into `inbox/proposals/` with cost estimates calibrated from ledger run records. Proposals never auto-execute regardless of mode — only user-authored items spawn sessions.

## 10. Bootstrap & portability

**New machine:** `git clone gh:h/claudex ~/Projects/claudex && ./bin/doctor.sh`. Doctor verifies the `claude` CLI and jq, scans configured roots (default `~/Projects`) for clones matching dossier remotes, writes `paths.local.json`, marks unresolved projects `ABSENT` (plan-only), materializes each resolved project's machine-local settings (`autoMemoryDirectory`), and checks the kit hooks are present and executable. v0.5 additions: offer to clone ABSENT repos, run `gen-access.sh` for cross-project grants.

**Cross-device sync:** `/sync` (v0.5) runs `git pull --rebase` before any shared-state write and pushes after, as the prelude of `/delegate`, `/sweep`, and `/board-meeting`. v0.1 is effectively single-machine. Because automation state is JSONL appends and per-task files, concurrent edits from two devices merge trivially **[fix: two-device divergence]**.

**Secrets** **[fix: no secrets story]**: never in any repo. Shared credentials via `~/.claude/settings.json` `apiKeyHelper` (keychain) and per-project `.envrc` loaded through the native `CLAUDE_ENV_FILE` SessionStart pattern in the project template. Push trust follows the per-project `permission_mode` (decision 3): `acceptEdits` projects get deny rules blocking `git push origin main*` so unattended sessions push only `claude/`-prefixed branches and humans merge; `bypassPermissions` projects are fully trusted by definition — the user opts in per project knowing that.

**New project:** `/new-project inkdrop-mktg "marketing department"` (v0.5) copies `templates/project/` (CLAUDE.md with memory/changelog/QUESTIONS duties; `settings.json` with the three §8 hooks and baseline push-deny rules; machine-local `settings.local.json` with `autoMemoryDirectory`; default role agent named per department), `git init`s, creates remote, adds INDEX row + dossier, updates `paths.local.json`, offers memory links. Onboarding an existing repo = same minus the copy; `/sweep` then builds the dossier by scouting.

## 11. Phased roadmap

- **v0.1 — built (2026-06-10):** claudex repo: CLAUDE.md, registry + ledger structure, `append.sh` + `dispatch.sh` (lock/timeout/cost capture/per-project permission mode) + `doctor.sh` + `notify.sh` (osascript) + `install-kit.sh`, skills `/delegate` `/onboard` `/sweep`, scout agent, compact re-injection hook, project kit (three §8 hooks + QUESTIONS convention + auto-memory settings). Next step: `/onboard` the first real projects.
- **v0.2 — officer layer (built 2026-06-11):** `/cto` doctrine skill; `verifier`/`code-reviewer`/`security-reviewer` judge agents; `bin/review.sh` read-only review dispatch; task frontmatter `officer/parent/skills/delivery/isolation` + pre-declared `## Verification`. Phase 2 deferred: `isolation: worktree` plumbing in dispatch.sh (per-worktree locks + `merge=union` on CHANGELOG.agent.md). `delivery: branch-pr` needs no plumbing — it is expressed as directive steps (branch, push, `gh pr create`) and available now, officer-gated. `/cmo` on first marketing task.
- **v0.3 — intake capture (built 2026-06-11):** `inbox/` substrate; `bin/inbox.sh` universal capture; channels `clx` / Shortcuts / Reminders ("Hey Siri" from iPhone); `bin/capture.sh` launchd cycle + `bin/install-capture.sh`; SessionStart inbox count (`bin/inbox-status.sh`); `/inbox` interactive triage with parked-question answer-routeback.
- **v0.4 — user-task sessions (built 2026-06-11):** inbox items become user tasks owned end-to-end by auto-spawned interactive claudex sessions (`bin/spawn-session.sh` osascript→Terminal, `/user-task` runbook, `intake_mode: auto`); multi-session ledger safety (`bin/task-new.sh` locked ids + `title:` frontmatter, `bin/ledger-index.sh` regenerated INDEX); `/sweep` reclaims stale spawned items. Next: Gmail poller (desktop scheduled task), GitHub issues, weekly proposal runs (§9 Intake).
- **v0.5:** `/new-project`; `/new-agent` + recruiter + playbooks; `/connect` + `gen-access.sh`; `/sync`; `ledger-index.sh`; `/board-meeting` in suggest mode on a **local Desktop scheduled task** (decision 2); `/consolidate`.
- **v1.0:** auto mode (governed by `policies.md` `mode: auto` + per-project `permission_mode`, decision 3); `/refresh-playbooks`; depth-3 sub-dispatch policy; package stabilized CEO skills + project kit as a versioned plugin so managed projects get hook upgrades via `claude plugin update` instead of file copies.
- **Deferred by decision (revisit on demand):** Cloud Routines (away-from-desk proactivity), push notifications (ntfy/Slack), cost/dispatch budget caps and `check-budgets.sh`.

## 12. Risks & failure modes

1. **Registry/ledger drift** — bounded: status transitions come from `dispatch.sh` and `/sweep`-verified ground truth; only dossier *prose* depends on the model, and sweep repairs it from changelogs.
2. **Prompt injection from project content** **[fix: unattended security]** — a malicious README steering a write-everywhere session. Mitigations: scout is read-only; dispatched sessions are confined to their own repo (deny rules on everything outside it, generated by `gen-access.sh` in v0.5); proactive mode proposes by default; changelog + git history as forensic trail. Residual risk acknowledged and accepted per decision 3: the per-project `permission_mode` is the trust boundary, and `bypassPermissions` projects trade safety for autonomy explicitly.
3. **Dispatch stalls/misfires** — timeout ⇒ `stalled` + notify; QUESTIONS channel ⇒ `blocked-needs-input` + notify; retries capped (`max_retries_per_task`); escalation = resume the recorded session interactively.
4. **Cost runaway** — accepted per decision 4 (no budget caps). Remaining bounds: dispatch timeout, retry cap, and suggest-mode default (auto mode is opt-in). Cost per dispatch is still recorded in `ledger/events.jsonl`, so a surprise bill is diagnosable; add caps back if it ever bites.
5. **Context bloat** — caps are conventions checked at `/sweep`; `/consolidate` (v0.5) is the remediation; dossiers never imported. Weakened from hook-enforced to convention by decision 4 — watch this one.
6. **Hook brittleness** (a broken hook blocking work) — hooks are tiny, engine-versioned, and `doctor.sh` checks they're present and executable; the changelog guard fails open for non-changelog files; stale locks from crashed processes are reclaimed by PID check.
7. **Two-machine races** — single-writer rules, inbox-only scheduled writes, locked appends, pull-rebase `/sync`, merge-friendly formats. Worst case is a duplicated proposal, never a corrupted ledger.

## Decisions (2026-06-10)

User decisions, folded into the sections above:

1. **Notifications: macOS only.** `bin/notify.sh` uses `osascript` display notifications; no ntfy/Slack. Accepted: notifications don't reach you away from the Mac.
2. **Proactivity: local only.** Scheduling via local Desktop scheduled tasks; no Cloud Routines for now.
3. **Auto mode: yes, with per-project trust.** `policies.md` supports `mode: auto`, and each project's dossier declares a `permission_mode` (`acceptEdits` default, `bypassPermissions` for fully trusted projects) that `dispatch.sh` passes to `claude -p`. This is also the trust boundary for unattended pushes: `acceptEdits` projects keep branch-scoped deny rules; `bypassPermissions` projects are trusted end to end.
4. **Budgets: cut for now.** No cost caps, no per-day dispatch caps, no `check-budgets.sh` enforcement hook. Cost from dispatch JSON is still recorded in the ledger (free observability), but nothing gates on it. Remaining runaway bounds: `dispatch_timeout_secs` and `max_retries_per_task` in `policies.md`.
