---
remote: git@github.com:hsyvy/reflect-arrow-out.git
default_path: ~/Projects/reflect-arrow-out
permission_mode: bypassPermissions
---
# reflect-arrow-out

## Purpose
Mobile-portrait Unity puzzle game ("arrow-out" genre): tap an arrow and if its path is clear it slides off the board; clear all arrows to win. The repo pairs the Unity project with HTML mockups that prototype every mechanic before porting to C#. Current focus: wordless first-run onboarding (merged) and mirror-themed levels (in progress).

## Structure
- Unity 6.4 + URP 2D, C#, Input System, UI Toolkit HUD; manual iOS builds via Unity Hub/Xcode.
- `ReflectArrowOut/` — the Unity project (only buildable target; not a monorepo).
- `ReflectArrowOut/Assets/ReflectArrowOut/` — first-party code: `Scripts/Runtime`, `Scripts/Editor`, `Data/` (level assets), `Art/`, `UI/`.
- `mockups/` — HTML design proofs (`interactive.html` is a playable prototype).
- `docs/onboarding/` — first-play design spec + brainstorm log.
- `refs/unity6-2d-mobile.md` — Unity/URP/Input System reference.

## Agents
none yet

## Skills
none yet

## Memory links
none

## Routing notes
- 2026-06-11 T-0007 done: store package drafted ($1.10). Privacy policy needs hosting before ASC; screenshot capture is a guided script, not automated.
- 2026-06-11 T-0004 done: release polish, 7 commits, $2.90. Scene is now named Game; orphan dev levels purged; changelog tracked.
- 2026-06-11 T-0005 done: audio + mute toggle (3 commits, $3.28). Sounds are synthesized placeholders — audition on device; swap = same-name WAV in Assets/Resources/Audio/.
- 2026-06-11 T-0003 done after 2 review-driven retries: undo + lose/retry landed (4 commits, $11.57). Lesson encoded: BoardInput reads raw devices with no UI-occlusion check — ANY future overlay/UI work in this project must gate board input explicitly (run-ended/load-frame pattern in BoardController).
- 2026-06-11 T-0002 done: solvability validator landed (d7959ec); all 39 levels certified winnable. Solver mirrors TryMarchExit with a drift warning — future march-rule changes must update LevelSolverCore.cs.
- 2026-06-11 T-0001 done: 30-level campaign landed (2b4592d); CHANGELOG.agent.md now active in repo (untracked until T-0004 commits it).
- 2026-06-10 Publish push (T-0001..T-0008): full v1 scope; implement undo+hearts; FREE, no monetization; display name "Reflect: Arrow Out"; level gating stays off. Readiness verdict: gameplay near-done, blockers are packaging (campaign uncommitted, icon, screenshots, privacy policy, metadata) + unproven solvability of levels 11-30.
- 2026-06-10 Working tree had significant uncommitted WIP (mirror-level campaign, ~30 untracked .asset files) — check the user isn't mid-Unity-session before dispatching work that touches Assets/.
- 2026-06-10 No test runner found; builds are manual Unity/Xcode. Verification = git log + CHANGELOG.agent.md + asking the user to play-test; .asset/scene diffs are hard to review textually.
- 2026-06-10 README status checklist (scene wiring, audio+haptics, undo) is a reliable backlog source.
- 2026-06-10 A twin clone `~/Projects/reflect-arrow-out-bk` shares the same remote; doctor.sh prefers the dossier's `default_path`, so the canonical `~/Projects/reflect-arrow-out` wins (it warns about the duplicate). Never dispatch to the -bk copy.
