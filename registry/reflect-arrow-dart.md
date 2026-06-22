---
remote: no-remote
default_path: ~/Projects/reflect-arrow-dart
permission_mode: bypassPermissions
model:
---
# reflect-arrow-dart

## Purpose
Minimalist geometry/physics puzzle game for mobile (working title **RICOCHET RANGE**): fire an arrow
that **passes through** smooth frosted-glass (plane) surfaces and **reflects** off etched-chrome (rough)
ones — angle in = angle out — routing it through banks to pop the target balloon(s). A mirror/laser-maze
reimagined as one-thumb archery. The design's spine is a **shrinking trajectory preview**: the dotted
path is drawn in full while a concept is being taught, then withdraws (first-bounce-only → zero) so the
player ends up predicting multi-bounce bank shots in their head — "the wean is the curriculum." Wordless
onboarding, juice-forward feedback (slow-mo, CLANG, POP, rising combo arpeggio), hand-authored levels.

## Structure
**M1 complete (2026-06-22) — playground scene.** M0 engine (pure-C# reflection/trajectory solver, 59
EditMode tests) + M1 game shell: a code-bootstrapped `Game/Playground.unity` with pull-back aim, a live
`TrajectorySolver.Preview` line, fire-along-the-solved-path, bounce/ghost, target pop + minimal juice;
6 PlayMode wiring tests green. Local-only git repo, `main`; HEAD `91f930a`. **Pending:** user play-test
of the *feel* (the one thing not headlessly verifiable). Next: M2 (one level end-to-end + level format).
- `docs/README.md` — index + the six-concept decision summary
- `docs/onboarding-final-design.md` — the selected, fully-specified design (onboarding beats L1–finale,
  play loop, controls, juice, progression worlds, build notes for engineering)
- `docs/onboarding-brainstorm.md` — full 13-agent brainstorm record (6 concepts + judge scorecards)
- `reflective-arrow-dart.png` — original concept sketch
- **Stack — Unity (decided 2026-06-21), like the arrow-games siblings:** Unity 6000.4.7f1, URP-2D, iOS;
  single code-wired rendering-shell scene (`AddComponent`, no scene-wiring — the agent env can't open the
  Editor); ScriptableObject/JSON data-driven levels; manual Unity→Xcode build (`IOSBuild.cs` + Build
  Profiles + native haptics `.mm`); no CI. **Project created 2026-06-22** by the user at
  `ReflectArrowDart/` (Unity 6000.4.7f1, URP-2D) — mirrors reflect-arrow-out's `ReflectArrowOut/` subdir;
  engine/tests at `ReflectArrowDart/Assets/ReflectArrowDart/{Engine,EngineTests}/` — `ReflectArrowDart.Engine`
  (pure C#, `noEngineReferences`) + `ReflectArrowDart.EngineTests` (EditMode NUnit, headless batchmode).
- **Net-new core tech (no sibling reuse):** continuous ray–segment reflection + per-frame multi-bounce
  trajectory raycaster, with ONE exact solver shared by aim-preview AND arrow-flight (design build-note:
  "the preview lied" = trust collapse). No sibling has continuous geometry — built test-first in M0
  (`ReflectArrowDart.Engine`, T-0072); `Board`/`TrajectoryResult` expose `ReadOnlyCollection`-backed views.
  See routing notes + reference siblings.

## Agents
none yet

## Skills
none yet

## Memory links
none

## Routing notes
<!-- newest-first, max 30 lines -->
- 2026-06-22: **M1 SHIPPED** (T-0075) — code-bootstrapped playground (`ReflectArrowDart.Game` asmdef):
  pull-back aim + live preview + fire/bounce/ghost/pop; 6 PlayMode wiring tests green (EditMode still 59).
  Gates verifier VERIFIED / code-reviewer PASS / memory-keeper FRESH (codex skipped — UI glue). Awaiting
  user *feel* play-test of `Game/Playground.unity`. Deferred to next dispatch: commit the uncommitted
  CHANGELOG M1 lines + pool the preview-loop allocations.
- 2026-06-22: **M0 SHIPPED** (T-0072, archived) — pure-C# `ReflectArrowDart.Engine` continuous
  reflection/trajectory solver + 59-test EditMode suite green (Unity 6000.4.7f1 batchmode); `.agent-memory/`
  curated incl. `maintenance/recurring-failures.md` (reflection-direction-cascade defect class). Gates:
  verifier VERIFIED / code-reviewer PASS / codex(gpt-5.5) PASS (drove a `ReadOnlyCollection` immutability
  fix) / memory-keeper FRESH. **Next = M1** playground scene (pull-back aim + live shrinking preview + fire
  + bounce/pass-through feel, no content yet).
- **Dispatch-kill op-lesson (2026-06-22, CORRECTED):** the recurring dispatch "kills" are the harness
  REAPING long-lived background-Bash tasks — M1 (T-0075) ran UNDER the 3600s gtimeout on a warm Library and
  was still killed; no stalled event, external SIGKILL. NOT dispatch.sh's timeout. The work SURVIVES (kill
  hits the wrapper at the end → reconcile from git, or resume). FIX: run long dispatches DETACHED
  (`setsid`/`nohup` + poll the ledger). See [[unity-dispatch-cold-run-timeout]].
- 2026-06-21: Onboarded as pre-code (design docs only). `git init` local-only (user choice), kit
  installed, baseline committed on `main`. permission_mode `bypassPermissions` (matches sibling; engine
  builds will need Bash).
- **Name caveat:** "dart" = the projectile (arrow/dart), NOT the Dart language. README says mobile/iOS;
  no Flutter/Dart implied. Don't assume Flutter — confirm engine before any dispatch.
- 2026-06-21: Engine = **Unity** (user). Build "like reflect-arrow-out", but the better *engineering*
  template is **untangle**: copy its M0 discipline — a pure-C# `*.Engine` asmdef (`noEngineReferences:true`)
  + EditMode NUnit `*.EngineTests` asmdef (untangle shipped 90 green tests, **no scene until M1**), and its
  M0→M6 milestone ladder. From reflect-arrow-out, copy the Unity/iOS *shell* conventions only: URP-2D
  project skeleton, two-asmdef Runtime/Editor split, `IOSBuild.cs` + Build Profiles + native haptics `.mm`,
  UI-Toolkit HUD, code-wired `BoardOrchestrator` state-machine, ScriptableObject level format (as a
  pattern). **Caution:** reflect-arrow-out's reflection is grid-discrete 4-dir marching (no float geometry)
  and it has **zero tests** — do NOT model the dart solver on it. The dart raycaster is float/continuous and
  must be unit-tested headless (untangle-style) because the preview and the arrow share it exactly.
- **Still-open design decisions (at M0/M1, per docs build-notes):** free-aim vs solvable-lattice aiming
  (prototype long-lever + ≤2° magnet first); plane/rough redundant non-color cue (accessibility); level
  format with `previewBounces: ∞|1|0` as the master difficulty dial.
- Sibling concept to **reflect-arrow-out** (registered, Unity, "arrow-out" genre). Distinct game:
  this one is the pass-through/reflect mechanic. Keep them from being confused in routing.
