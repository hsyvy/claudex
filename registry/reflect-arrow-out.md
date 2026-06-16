---
remote: git@github.com:hsyvy/reflect-arrow-out.git
default_path: ~/Projects/reflect-arrow-out
permission_mode: bypassPermissions
---
# reflect-arrow-out

## Purpose
Mobile-portrait Unity puzzle game ("arrow-out" genre): tap an arrow and if its path is clear it slides off the board; clear all arrows to win. HTML mockups prototype every mechanic before porting to C#. Current focus: publishing push + mirror-themed levels (in progress).

## Structure
Unity 6.4 + URP 2D project; `ReflectArrowOut/` is the only build target. **Full repo map, architecture, conventions, and reusable functions now live in-repo at `.agent-memory/` — do not duplicate here.**

## Agents
none yet

## Skills
none yet

## Memory links
none

## Project memory — in-repo `.agent-memory/` (migrated 2026-06-16, T-0029)
The deep project model lives in the repo at **`.agent-memory/`** (the `autoMemoryDirectory`), not in this dossier. Boot index: `_index/current.md`; routing: `_index/task-routing.md`. **Before any dispatch here, READ `.agent-memory/maintenance/recurring-failures.md` and feed its defect classes to reviewers** — it carries the recurring runtime/canvas/audio/web-tool defect classes (the 4-twin march-rule invariant, "structural review isn't enough → require Unity→Xcode/device exercise", the web-tool security trio, BoardInput occlusion, the iOS `m_BuildTargetPlatformIcons` field). `memory-sync` validates it clean. *(Phase-3 TODO: make the `cto` skill read `.agent-memory/maintenance/recurring-failures.md` for every project systematically, not just via this pointer.)*

## Routing notes
- 2026-06-16 (T-0031) **Input defect class — Apple Pencil = separate `Pen` device.** Under the new Input System (`activeInputHandler: 1`), Apple Pencil on iPad enumerates as `UnityEngine.InputSystem.Pen`, NOT a `Touchscreen` touch or `Mouse`. `BoardInput` read only `EnhancedTouch.activeTouches` + `Mouse.current`, so Pencil taps were silently dropped (finger worked). Fix = a `Pen.current` branch (`HandlePen`) mirroring `HandleMouse` → shared `TryTap`. **Any new interactive input surface must handle `Pen` alongside touch/mouse, and be exercised with an Apple Pencil on device — not just finger.** TODO: fold this defect class into in-repo `.agent-memory/maintenance/recurring-failures.md` on the next memory-sync (the CEO session can't write in-repo memory).
- 2026-06-16 ⚠️ Likely **mid-Unity-session**: uncommitted Mirror-level `.asset` WIP sits in the working tree (mirror levels in progress). Do NOT dispatch work touching `Assets/`/scenes/`.asset` without confirming with the user; memory-only / `tools/` / web work is safe. (T-0029 memory migration ran cleanly alongside this WIP, untouched.)
- 2026-06-16 Harness reality: **no test runner** — builds are manual Unity→Xcode; verification = git log + CHANGELOG.agent.md + human play-test; `.asset`/scene diffs are hard to review textually. `CHANGELOG.agent.md` is HOOK-GUARDED append-only (terse `hash subject`; rich prose → commit messages). Open human-gated task: **T-0008** sign/device-verify/submit `[NEEDS-HUMAN]`.
- 2026-06-10 Twin clone `~/Projects/reflect-arrow-out-bk` shares the remote — **never dispatch to the -bk copy** (doctor prefers the canonical `default_path`; it warns about the duplicate).
- (Pre-2026-06-16 per-task history — defect-class lessons, the level-designer tool, audio/onboarding/icon work — migrated into `.agent-memory/` (codebase/, maintenance/recurring-failures.md, decisions/, episodes/). See git log + `ledger/archive/` for the dispatch records.)
