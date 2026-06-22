---
remote: no-remote
default_path: ~/Projects/untangle
permission_mode: bypassPermissions
model:
---
# untangle

## Purpose
Quantum-themed grid puzzle game for iOS (Unity 6 LTS, portrait, one-thumb). Core verb: tap an arrow → it flips (↑/↓ binary); some arrows are **entangled in pairs**, so flipping one flips its partner anywhere on the board. Match the lock pattern → a "wisdom card" (a real quote + context) is revealed as the reward. Five "galaxies" (Sol/Lyra/Vega/Andromeda/The Lab) each introduce one entanglement variant (correlated → anti-correlated → triple bond → observed/locked → decoherence) and a wisdom theme. Engine is Lights-Out over GF(2): Gaussian-elimination solver, min-weight hint, par computation, parameterized generator. Framing fiction: free wisdom locked by a mad quantum scientist. Sibling-by-pattern of reflect-arrow-out (shares the `arrow-games/` asmdef-split layout) but a separate codebase with a different mechanic — **no shared code**.

## Structure
- Project root holds `DESIGN.md` (~20KB spec), `README.md`, `untangle-design.png`, and the canonical Unity project folder **`Untangle/`** (capital U). *(The old `unity/` project was removed in T-0071 — `Untangle/` supersedes it.)*
- **Unity 6000.4.7f1, 2D/URP project.** Packages now present: URP 17.4.0 (+ 2D Renderer), New Input System 1.19.0, full 2D toolkit, test-framework 1.6.0, Newtonsoft 3.2.1 (engine `LevelData.cs` needs it). `InputSystem_Actions.inputactions` + a default `Untangle/Assets/Scenes/SampleScene.unity` exist (pre-gameplay).
- Engine at `Untangle/Assets/Untangle/Engine/` (10 files: Arrow, Bond, BondGraph, Board, Move, Direction, Solver, Generator, DecoherenceModel, LevelData — pure C#, `Untangle.Engine.asmdef`, noEngineReferences). Tests at `Untangle/Assets/Untangle/EngineTests/` (6 files: Board/Solver/Generator/BondGraph/LevelDataParsing + TestBoards; `Untangle.EngineTests.asmdef`, EditMode NUnit, 90 tests).
- `tools/` (gen-levels.py / validate-levels.py) is referenced in README/DESIGN but **does not exist yet** (M4 work).
- `Untangle/.gitignore` excludes Unity caches (Library/Temp/Logs/UserSettings/generated csproj/sln/slnx). Git-initialized at root; baseline `a3bec76`, consolidation `3d9949f`. **`.git` is 972K — confirm any Unity-touching dispatch keeps it small (never commit `Library/`).**

## Agents
none yet

## Skills
none yet

## Memory links
none

## Project memory — in-repo `.agent-memory/`
Scaffolded by the kit at onboarding (skeleton only — boot index `.agent-memory/MEMORY.md`, routing in `_index/`). The deep project model should accrete in-repo as work lands (follow reflect-arrow-out's pattern), not in this dossier.

## Routing notes
- 2026-06-22 (T-0074, **done**) **M1 playground shipped** — first `Untangle.Runtime` view layer over the engine (commits `7b4df8a`/`be92bf7`/`2e35409`). Code-driven `Bootstrap` (no Inspector wiring/art), tap→flip-both via `board.Tap`, New Input System `Pointer.current`, §3.3 feel, placeholder sprite. User-accepted on play-test. Gates: verifier VERIFIED, code-reviewer PASS (cold compile-trace), memory-keeper FRESH. **Two harness gotchas hit (TAG: durable):** (1) **`--resume` needs the FULL session UUID** from the task `session:` field — the truncated 8-char form (as shown in Log lines/notifications) makes `claude --resume` exit rc=1/0-turns/$0 ("dispatch NEVER RAN"), which masquerades as a `/goal` bail; cost 2 no-op dispatches. (2) When re-scoping `## Goal` for a resume, the Goal field must contain ONLY the unmet condition — "already HELD/done" narration risks a `/goal` 0-turn bail (CTO §4). **Unity workflow that worked:** user creates/inits the Unity project + does the play-test; headless worker writes `.cs` only (no `.meta`/scenes); after the user opens Unity (generating `.meta`), a follow-up `--resume` (Unity CLOSED) commits the generated `.meta` + resolved `packages-lock.json`. Next: M2 (lock + win + WisdomCard + level JSON).
- 2026-06-22 (T-0071, **done**) **Consolidated onto the new `Untangle/` URP-2D project**, dropped old `unity/`. Commits `3d9949f` (engine→`Untangle/Assets/Untangle/`, +Newtonsoft, +`.gitignore`) + `2b13d58` (memory). Gates: verifier VERIFIED(1–7), code-reviewer PASS, memory-keeper FRESH; **user-confirmed 90 EditMode tests green in Unity**. Lesson confirmed: a freshly Unity-Hub-created project is ~2GB with NO `.gitignore` — secure the ignore BEFORE any `git add`; engine asmdef refs are name-based so the move preserved them. Optional future trim: the Hub template pulled heavy deps (visualscripting/timeline/multiplayer.center) M0 doesn't use.
- 2026-06-21 Onboarded (no-remote, bypassPermissions). **Not previously a git repo** — `git init -b main` + baseline commit `a3bec76` (real source only; 60MB `unity/Library` excluded via the existing `unity/.gitignore`). Kit installed; `.agent-memory/` scaffolded.
- 2026-06-21 State: **M0 — engine-only.** Real code (16 C# files, 90 green NUnit tests) but **zero Unity scenes, zero ScriptableObject `.asset`s, no level JSON, no Runtime/UI/Art, no `tools/`.** README "Next: M1 playground scene." Everything past the engine is design-only in DESIGN.md.
- 2026-06-21 Harness reality (Unity, like reflect-arrow-out): EditMode tests CAN be run headless (`-runTests -testPlatform EditMode`) → real verification beyond git log + CHANGELOG.agent.md. `bypassPermissions` chosen so dispatched workers can run the test suite without Bash stalls. iOS device builds are manual Unity→Xcode + human play-test. Watch for **mid-Unity-session** before dispatching `Assets/`-touching work (live editor races `.meta`/GUID generation — see RAO's lockfile check).
