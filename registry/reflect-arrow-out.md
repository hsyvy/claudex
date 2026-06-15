---
remote: git@github.com:hsyvy/reflect-arrow-out.git
default_path: ~/Projects/reflect-arrow-out
permission_mode: bypassPermissions
codex_review: true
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
- 2026-06-14 T-0015 done ($10.39): **level-designer web tool — FRONTEND** landed at
  `tools/level-designer/web/` (vanilla-JS editor + faithful in-browser Play). **The tool is now
  COMPLETE** (T-0014 backend + T-0015 frontend): `python3 tools/level-designer/serve.py` →
  http://127.0.0.1:8770 to browse/edit/create/play the 40 campaign levels; `?selftest=1` is the
  engine-parity + play-render regression page. `web/engine.js` is a hand-maintained 4th twin of the
  canonical march/reflect rule (LevelSolverCore / leveltool / BoardController) — any march-rule change
  must update it too; the `?selftest=1` parity page is the drift guard. **DEFECT-CLASS / process
  lesson:** the first frontend pass shipped a Play-mode **blank-board** bug (a stray
  `ctx.globalAlpha = 0.0` in drawBodyCell, never restored → the shared canvas context painted
  everything invisible after the first head cell, blanking the whole board on the next render). ALL
  THREE static reviewers AND the worker's own /browse QA claim MISSED it — code-reviewer even flagged
  the exact line as harmless "dead code". It was caught ONLY by the CEO driving the real browser and
  asserting canvas pixels via `getImageData`. RULE: for this project's web/canvas tooling, static
  review + a worker's "I tested it" claim are NOT sufficient for canvas-render/animation behavior —
  the CEO must run the actual UI and assert pixels/behavior (getImageData, real fires), and require a
  headless regression test proven to fail on re-injection. Same family as the standing
  camera-framing / UI-Toolkit ScrollView / audio-lifecycle runtime-defect pattern below.
- 2026-06-14 T-0014 done ($5.61): **level-designer web tool — BACKEND** landed at
  `tools/level-designer/` (zero-dep stdlib Python server: list/load/save/create campaign levels +
  solve + git-status) reusing `tools/level-design/leveltool.py` — that pure-Python codec/solver dir
  was UNTRACKED in git and is now committed. API contract in `tools/level-designer/README.md`.
  **leveltool.emit_asset behavior change:** no longer sorts mirrors (was `sorted(...)`) so emit is
  byte-stable / input-order — any future caller gets mirrors in the order given. **DEFECT-CLASS
  (web tooling here):** a localhost file-writing server passed the structural build but FAILED
  adversarial review (code- AND security-reviewer) on three classes, all worth pre-empting next
  time: (1) **YAML-injection** — any user string (displayName/basename) written into
  `.asset`/`.meta`/`Campaign.asset` MUST reject control chars/newlines + length-cap, else it
  injects arbitrary keys (even repoints `m_Script` GUID → corrupt asset); (2) **DNS-rebinding/CSRF**
  — a `127.0.0.1` bind is NOT sufficient; any web page the user visits can `fetch()`-write and
  corrupt tracked assets unless the server enforces an exact loopback `Host` + `Origin` (403
  otherwise); (3) **byte-stable emit** so the "uncommitted levels revert on next build" git-dirty
  signal doesn't cry wolf. Reinforces the project pattern: structural review is insufficient —
  require adversarial review + live exploit/behavior probes. Unlike the Unity game, a web tool the
  CEO CAN exercise directly (run the server, curl/attack it) — do so before `done`.
- 2026-06-13 T-0013 done ($0.65): authored `docs/level-design-guide.md` — the human-facing, less-ambiguous level-design ruleset (vocabulary, solvability, board/mirror/arrow rules, pre-ship checklist). It restates `memory/campaign-levels-spec.md` in plain rules; **the spec stays the numeric source of truth** but the guide (§4.4) is now authoritative for the relaxed zero-reflection budget. **Design change:** the old "every arrow must reflect ≥1 mirror" rule is relaxed — ≤10% of arrows per level may exit with zero reflections (`campaign-levels-spec.md:17` updated to match). Any future level-design dispatch should hand the worker BOTH docs and require solver-CLI certification. Commit `82062f9` on `main`.
- 2026-06-12 **DEFECT-CLASS / process lesson** (from T-0012): structural review passed RUNTIME-BROKEN fixes more than once on this project — (1) level-select scrollbar hidden via USS `display:none` but Unity ScrollView's inline style overrides USS → bar stayed (real fix: `verticalScrollerVisibility=ScrollerVisibility.Hidden`); (2) onboarding "constant cell size" done by zeroing `minCellsAcrossOverride`, but BoardCamera used it as a FLOOR and row-count still drove zoom → still inconsistent (real fix: pin ortho to a fixed cells-across in the override path). Also the earlier music mute/fade bug. RULE: camera framing, UI-Toolkit ScrollView/USS, and audio lifecycle changes do NOT count as `done` on verifier+code-reviewer alone — require a real Unity→Xcode/device exercise, and tell reviewers to reason about RUNTIME behavior (inline-style precedence, fit-vs-pin semantics, paused-source fades), not just code presence.
- 2026-06-12 T-0006 done ($1.39, 0 retries): app icon shipped. User approved the "Reflection" mark (black arrow + teal mirrored twin on cream); candidates were generated in CEO session via `generate-image` skill, staged at `~/Projects/claudex/icon-candidates/`. Master committed at `Assets/ReflectArrowOut/Art/AppIcon/icon-1024.png` (f4c46de). **iOS icon lesson:** the field Unity's iOS build pipeline reads is `m_BuildTargetPlatformIcons` (populate all ~19 iPhone/iPad/App-Store slots), NOT the legacy `m_BuildTargetIcons` (stays `[]`). Any future icon/build work must wire the former. True render only confirmable via human Unity→Xcode build (deferred to T-0008).
- 2026-06-12 T-0011 done ($4.07, 1 retry): background music added (was none — only SFX before). `BoardMusic.cs` is the music manager (two-AudioSource crossfade bed, BedVolume 0.4 under SFX); music clips load from `Resources/Audio/music-{menu,board,win}.wav` like the SFX; user's source tracks staged in gitignored top-level `musics/`. **Defect class learned:** any AudioSource fade/crossfade state machine here MUST be mute-aware — first cut ran the fade on paused sources and `Stop()`ed one, leaving permanent silence after unmute. The mute gate is `SoundSettings.Muted`/`MutedChanged`; gate Update()/fade-advance on it (early-return while muted) for any future audio-transition work. Verifier passed it on structure but code-reviewer caught the lifecycle bug — keep running BOTH gates on stateful/concurrent code.
- 2026-06-12 T-0010 done ($2.10, 0 retries, clean first try): onboarding condensed 9→5 boards (kept Verb→FreeOrder→Wall→Stakes→Bend) + early-level cell size fixed (all onboarding `minCellsAcrossOverride`→0, so arrows now match campaign default 7). Onboarding boards live in `Data/Onboard_0N_*.asset` + `Data/Onboarding.asset` sequence, regenerated by `Scripts/Editor/OnboardingLevelGenerator.cs` (re-run after editing — assets are committed artifacts). Deferred minor: dead `Body()` helper in that generator — sweep on next edit.
- 2026-06-12 T-0009 done ($3.99, 1 retry): HUD/UI polish — hint→gold, real icon sprites (mute two-state), removed arrow-count/reset/undo chrome, hidden level-select scrollbar. **CHANGELOG.agent.md is HOOK-GUARDED append-only** (the hook writes terse `hash subject` lines; it cannot be hand-edited) — so any directive asking for "rich CHANGELOG prose / per-fix play-test checklist" will land in the COMMIT MESSAGE instead. Write future directives accordingly (don't demand changelog-body prose). The BoardInput occlusion defect class was re-verified CLEAR on this HUD change (removed buttons backfilled with `picking-mode="Ignore"` spacers).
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
