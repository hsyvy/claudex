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
- 2026-06-18 (T-0049, follows T-0047) Win-screen refinements **done** (user-accepted on device; `main` **pushed** to origin 2026-06-18 — `origin/main` now `077d76a`, in sync): the 🎉 title is now a generated **image** (`Assets/Resources/UI/win_party_popper.png`) — **UITK can't font-render a color emoji** (monochrome text atlas → tofu box; the color path is sprite/image) — the campaign card's header is the 🎉 image ALONE (68px, no title text — user found a title word + the badge + subtitle one celebration too many); celebratory subtitle; **single "Next Level" CTA** (win-card Levels button removed; `OnLevelsClicked`/`ExitToSelect` KEPT — shared by the fail + 🏆-complete cards, so don't delete them); **continuous** confetti (was one-shot). **Reusable lessons (TAG: flush to `.agent-memory`):** (1) a transparent UITK Resources image with fine anti-aliased alpha edges on a non-black bg must set **`alphaIsTransparency: 1`** in its `.png.meta`, else downscaling fringes the edges; (2) CEO image-gen (gpt-image-2) **bakes an opaque checkerboard bg** (no alpha — the recurring T-0038 gotcha) → key it out (PIL low-saturation+light mask → alpha 0, autocrop) and downscale before staging.
- 2026-06-18 (T-0047) **Mid-Unity-session = ground-truth check, not a question.** Before dispatching any `Assets/`-touching work here, detect a live editor by the lock: `lsof ReflectArrowOut/Temp/UnityLockfile` (held ⇒ open) + `pgrep -fl "Unity.app/.../Unity .*reflect-arrow-out"`. If open, **hold dispatch** until closed (serialized checkout; worktree iso not wired) — a live editor races the worker on `.meta`/GUID generation for new files. **Memory-only (`.agent-memory/`) / `tools/` / web edits are safe even with Unity open** (no Assets/.meta). This supersedes the 2026-06-16 "mirror-level `.asset` WIP" caution below: that WIP is **committed/resolved** — the tree now only carries unrelated App-Store WIP (`docs/store/**`, `Settings/Build Profiles/**`, hook-owned `CHANGELOG.agent.md`) which dispatches must never stage.
- 2026-06-18 (T-0047) Rewarding level-complete screen landed (6 commits on `main`, **unpushed**, `review` pending user device play-test): entrance animation + UI-Toolkit confetti + flawless hearts/"Perfect!" badge + celebratory audio (`win-fanfare` drop-in hook) + light iOS haptic (first native `Plugins/iOS/` surface). New defect class flushed in-repo: **UI-Toolkit overlay FX = `VisualElement`s, never a `ParticleSystem`** (renders behind the UIDocument) — now in `.agent-memory/maintenance/recurring-failures.md`.
- 2026-06-16 (T-0031→T-0034) Input defect class — Apple Pencil = separate `Pen` device → **flushed into `.agent-memory/maintenance/recurring-failures.md`** (574f20f); canonical copy is in-repo. First proof of the dossier→in-repo write-back path (memory-keeper STALE→flush→FRESH).
- 2026-06-16 ⚠️ Likely **mid-Unity-session**: uncommitted Mirror-level `.asset` WIP sits in the working tree (mirror levels in progress). Do NOT dispatch work touching `Assets/`/scenes/`.asset` without confirming with the user; memory-only / `tools/` / web work is safe. (T-0029 memory migration ran cleanly alongside this WIP, untouched.)
- 2026-06-16 Harness reality: **no test runner** — builds are manual Unity→Xcode; verification = git log + CHANGELOG.agent.md + human play-test; `.asset`/scene diffs are hard to review textually. `CHANGELOG.agent.md` is HOOK-GUARDED append-only (terse `hash subject`; rich prose → commit messages). Open human-gated task: **T-0008** sign/device-verify/submit `[NEEDS-HUMAN]`.
- 2026-06-10 Twin clone `~/Projects/reflect-arrow-out-bk` shares the remote — **never dispatch to the -bk copy** (doctor prefers the canonical `default_path`; it warns about the duplicate).
- (Pre-2026-06-16 per-task history — defect-class lessons, the level-designer tool, audio/onboarding/icon work — migrated into `.agent-memory/` (codebase/, maintenance/recurring-failures.md, decisions/, episodes/). See git log + `ledger/archive/` for the dispatch records.)
- 2026-06-18 (user-task 3988 → T-0036/37/38, shipped to origin/main `5341a6c`) **iOS launch-screen "black on launch" = a layered Unity gotcha** (folded into `.agent-memory/`): (a) an in-scene splash CANNOT cover the pre-Unity-init black — only the iOS **launch screen** can; (b) the launch placeholder is tinted by `m_SplashScreenBackgroundColor` (the *general* Splash Screen bg), NOT the iOS-specific `iOSLaunchScreenBackgroundColor`; (c) the "Image and background" launch type silently falls back to the near-black **Default** unless BOTH iPhone portrait+landscape images are assigned. Fix = cream+logo launch image, relative-size, both orientations. Also: fire a runtime splash's completion callback at fade-START so the fade reveals the real first screen, not the scene default. Multi-session concurrency was live (T-0041/T-0049 interleaved on `main` cleanly via the dispatch lock).
