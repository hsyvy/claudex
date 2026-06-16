---
remote: gh:hsyvy/dadiAI
default_path: ~/Projects/dadiAI
permission_mode: bypassPermissions
model:
---
# dadiAI

## Purpose
In-browser multilingual AI voice companion for elderly Indian parents/grandparents. Pick a profile (name, language, facts), click "Talk to DadiAI," and have a live WebRTC voice conversation: the agent greets warmly, chats in Hindi/Hinglish/10+ Indian languages, and naturally checks on eating/sleeping/health. On hang-up the call is transcribed and summarized (wellbeing, topics, health notes), saved to per-person History, and recent summaries are fed into the next call so it "remembers." Deliberately-scoped MVP; telephony, family alerts, scheduling, and medicine reminders are explicitly deferred (an untracked Exotel/PSTN plan exists — likely next workstream).

## Structure
Polyrepo-in-one — three independent apps, three package managers (build/dispatch recipes are per-subdir):
- `agent/` — Python 3.10+, LiveKit Agents SDK 1.5.12, pkg mgr **uv**, lint ruff, tests pytest. Entry `agent/src/agent.py` (+ `persona.py`, `repetition.py`). Provider swappable via `VOICE_PROVIDER` (Sarvam STT→Claude→Sarvam TTS / openai-realtime / gemini-live). Own harness ref `agent/AGENTS.md` + vendored `livekit-agents` skill.
- `web/` — Next.js 16, React 19.2, TS 6, Tailwind 4, pkg mgr **pnpm**. Main app: `app/page.tsx`, `app/call/`, `app/history/`, `app/api/{token,summary,profiles}/`, `lib/db.ts`, `lib/summarize.ts`. Persistence via better-sqlite3 (`db/schema.sql`).
- `marketing/` — separate Next.js 16 site, pkg mgr **npm**, PostHog + Supabase (`marketing/supabase/schema.sql`).
- `dev.sh` — one-command local runner (LiveKit + agent + web).

## Agents
none yet (claudex). Pre-existing non-claudex config in `agent/`: AGENTS.md/CLAUDE.md/GEMINI.md + vendored livekit-agents skill.

## Skills
none yet (claudex). gstack `/browse` has touched the repo (`.gstack/` logs present).

## Memory links
none

## Routing notes
- 2026-06-15: Onboarded. main branch, 19 commits, gh:hsyvy/dadiAI. No prior claudex markers (no CHANGELOG.agent.md/QUESTIONS.md) — clean onboard.
- Cleanup candidates (not blocking): two stale `.claude/worktrees/` (angry-hugle-6ca622, upbeat-payne-ecf30d), stray `master` branch, untracked root HTML mockups (dadiai-final.html), several lingering feat/fix/claude branches.
- Active direction flag: untracked `docs/exotel-telephony-plan.md` (2026-06-13) proposes PSTN telephony (Exotel→LiveKit SIP), which README lists as deferred — confirm scope before dispatching telephony work.
